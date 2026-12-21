import Foundation
import GameCore
import Map3DTrackLayout

/// Playable 3D (Step 1): screen-space hit-testing for player trains on the
/// 3D map, matching the bus/ferry/cable-car pickers so tapping a train body
/// or its nose follows it directly in 3D without bouncing back to 2D.
public enum Map3DTrainPick {
    /// Maximum screen-space distance from the tap point to a train's projected
    /// head or body segment, in points.
    public static let tapReach: Float = 36

    /// Picks the player train drawn nearest to screen point `(x, y)` among
    /// `heads`, within `reach` points.
    ///
    /// Projects each train's head (`point`, `nose`) and — when multi-car body
    /// metadata (`middle`, `length`) is present — its full centerline segment
    /// `[middle - forward * halfLength, middle + forward * halfLength]` into
    /// screen space. Trains inside tunnels are ignored unless `showsUnderground`
    /// is enabled. When multiple trains fall within `reach`, prefers the closest
    /// screen hit (breaking near-ties by camera distance).
    public static func pick(
        atX x: Float,
        y: Float,
        heads: [Map3DTrains.Head],
        camera: Map3DCamera,
        showsUnderground: Bool = false,
        reach: Float = tapReach
    ) -> TrainID? {
        guard reach > 0, !heads.isEmpty else { return nil }
        let matrix = camera.viewProjection
        let eye = camera.eye
        let reachSquared = reach * reach
        var best: (train: TrainID, screenSquared: Float, eyeSquared: Float)?

        for head in heads {
            var bestScreenSq = Float.greatestFiniteMagnitude
            var hitPoint: Map3DPoint?

            if !head.carSegments.isEmpty {
                // Decision 1355: quad-pose trains share per-car 3D segments
                // directly from QuadVehiclePose, matching drawn cars across
                // crossovers, curves, slopes and tunnel portals.
                for segment in head.carSegments {
                    if segment.inTunnel && !showsUnderground { continue }
                    let pFront = camera.screenPoint(of: segment.front, through: matrix)
                    let pBack = camera.screenPoint(of: segment.back, through: matrix)
                    let segMid = (segment.front + segment.back) * 0.5
                    let pMid = camera.screenPoint(of: segMid, through: matrix)
                    var segSq = Float.greatestFiniteMagnitude
                    if let p = pFront { segSq = min(segSq, pointDistanceSquared(x, y, p.x, p.y)) }
                    if let p = pBack { segSq = min(segSq, pointDistanceSquared(x, y, p.x, p.y)) }
                    if let p = pMid { segSq = min(segSq, pointDistanceSquared(x, y, p.x, p.y)) }
                    if let a = pFront, let b = pBack {
                        segSq = min(segSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                    }
                    if segSq < bestScreenSq {
                        bestScreenSq = segSq
                        hitPoint = segMid
                    }
                }
                if !head.inTunnel || showsUnderground {
                    let pHead = camera.screenPoint(of: head.point, through: matrix)
                    let pNose = camera.screenPoint(of: head.nose, through: matrix)
                    var headSq = Float.greatestFiniteMagnitude
                    if let p = pHead { headSq = min(headSq, pointDistanceSquared(x, y, p.x, p.y)) }
                    if let p = pNose { headSq = min(headSq, pointDistanceSquared(x, y, p.x, p.y)) }
                    if let a = pHead, let b = pNose {
                        headSq = min(headSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                    }
                    if headSq < bestScreenSq {
                        bestScreenSq = headSq
                        hitPoint = head.nose
                    }
                }
            } else {
                if head.inTunnel && !showsUnderground { continue }

                let pHead = camera.screenPoint(of: head.point, through: matrix)
                let pNose = camera.screenPoint(of: head.nose, through: matrix)
                if let p = pHead {
                    bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
                }
                if let p = pNose {
                    bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
                }
                if let a = pHead, let b = pNose {
                    bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                }

                if let middle = head.middle {
                    let half = max(head.length * 0.5, 4)
                    let dir = head.forward.normalized ?? Map3DPoint(0, 0, -1)
                    let front = middle + dir * half
                    let rear = middle - dir * half
                    let pFront = camera.screenPoint(of: front, through: matrix)
                    let pMid = camera.screenPoint(of: middle, through: matrix)
                    let pRear = camera.screenPoint(of: rear, through: matrix)

                    if let p = pMid {
                        bestScreenSq = min(bestScreenSq, pointDistanceSquared(x, y, p.x, p.y))
                    }
                    if let a = pFront, let b = pMid {
                        bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                    }
                    if let a = pMid, let b = pRear {
                        bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                    }
                    if let a = pFront, let b = pRear {
                        bestScreenSq = min(bestScreenSq, segmentDistanceSquared(x, y, a.x, a.y, b.x, b.y))
                    }
                }
            }

            guard bestScreenSq <= reachSquared else { continue }
            let refPoint = hitPoint ?? head.middle ?? head.point
            let d = refPoint - eye
            let eyeSq = d.x * d.x + d.y * d.y + d.z * d.z

            if let current = best {
                // Within a 6-point screen tie band, prefer the train closer to the camera.
                let screenDelta = abs(bestScreenSq.squareRoot() - current.screenSquared.squareRoot())
                if screenDelta <= 6 {
                    if eyeSq < current.eyeSquared {
                        best = (head.train, bestScreenSq, eyeSq)
                    }
                } else if bestScreenSq < current.screenSquared {
                    best = (head.train, bestScreenSq, eyeSq)
                }
            } else {
                best = (head.train, bestScreenSq, eyeSq)
            }
        }
        return best?.train
    }

    private static func pointDistanceSquared(_ px: Float, _ py: Float, _ qx: Float, _ qy: Float) -> Float {
        let dx = px - qx
        let dy = py - qy
        return dx * dx + dy * dy
    }

    private static func segmentDistanceSquared(
        _ px: Float, _ py: Float,
        _ ax: Float, _ ay: Float,
        _ bx: Float, _ by: Float
    ) -> Float {
        let abx = bx - ax
        let aby = by - ay
        let lenSq = abx * abx + aby * aby
        guard lenSq > 1e-6 else { return pointDistanceSquared(px, py, ax, ay) }
        let t = max(0, min(1, ((px - ax) * abx + (py - ay) * aby) / lenSq))
        let cx = ax + abx * t
        let cy = ay + aby * t
        return pointDistanceSquared(px, py, cx, cy)
    }
}

/// Persistent preferences for Playable 3D (Step 1, decision 1231).
public enum Map3DPlayableSettings {
    /// UserDefaults key for whether real-world maps start directly in the
    /// playable 3D view.
    public static let startIn3DKey = "map3D.startIn3D"

    /// Decision 1782: UserDefaults key (UI-only, not stored in saves) for
    /// whether the player has already seen the first-visit 3D gesture hint
    /// capsule while managing a game in 3D.
    public static let hasSeenGestureHintKey = "map3D.hasSeenGestureHint"

    /// Decision 1782: seconds before the first-visit in-3D gesture hint
    /// capsule automatically dismisses if the player has not gestured yet.
    public static let gestureHintAutoDismissSeconds: Double = 8

    /// Decision 1231: real-world maps start directly in 3D by default unless
    /// the player turns the preference off in Settings; tutorials, blank maps,
    /// and brand-new games with no lines yet (decision 1782) stay in 2D.
    public static let defaultStartIn3D = true

    /// Whether `world` is a real-world map (laid over the Earth with a
    /// ``GameWorld/geoAnchor``) rather than a blank or tutorial map.
    public static func isRealWorldMap(_ world: GameWorld) -> Bool {
        world.geoAnchor != nil
    }

    /// Whether a newly entered game should open straight into 3D.
    ///
    /// Tutorials, blank maps, brand-new real-world games without any lines yet
    /// (`hasLines == false`, decision 1782), automated tests/benchmarks, and
    /// devices with 3D disabled (`shows3D == false`) stay in 2D regardless of
    /// `settingEnabled`.
    public static func shouldStartIn3D(
        settingEnabled: Bool,
        shows3D: Bool,
        hasTutorial: Bool,
        isRealWorldMap: Bool = true,
        isAutomatedTest: Bool = false,
        hasLines: Bool = true
    ) -> Bool {
        settingEnabled && shows3D && !hasTutorial && isRealWorldMap && !isAutomatedTest && hasLines
    }

    /// Decision 1782: whether to show the first-visit 3D gesture hint capsule
    /// above the playable 3D management dock (`canManageIn3D == true`).
    ///
    /// Previously the `else if` in `Map3DBottomBarStack` hid the gesture hint
    /// whenever `canManageIn3D == true`. Showing it once on the first in-game
    /// 3D visit teaches drag/pinch/tilt/rotate without cluttering later visits.
    public static func shouldShowIn3DGestureHint(
        canManageIn3D: Bool,
        hasSeenGestureHint: Bool,
        screenshotClean: Bool = false,
        hasTutorial: Bool = false,
        isQuickBuilding: Bool = false,
        isDrivingOrFollowing: Bool = false,
        hasDiscoveryTour: Bool = false
    ) -> Bool {
        canManageIn3D
            && !hasSeenGestureHint
            && !screenshotClean
            && !hasTutorial
            && !isQuickBuilding
            && !isDrivingOrFollowing
            && !hasDiscoveryTour
    }

    /// Initial 3D camera target when opening a game directly into 3D
    /// (decision 1231).
    ///
    /// Uses ``Map3DHandoff/opening(from:in:station:train:)`` when the 2D
    /// `camera` is already laid out; otherwise focuses on the selected station,
    /// selected/followed train, first station, built infrastructure center,
    /// owned map-expansion tiles (the player's chosen starting city on Taiwan
    /// and overseas tile-expansion maps), or geographic anchor center.
    public static func openingPlan(
        for world: GameWorld,
        camera: PlanCamera? = nil,
        station: StationID? = nil,
        train: TrainID? = nil
    ) -> Map3DHandoff.Plan {
        if let camera {
            return Map3DHandoff.opening(from: camera, in: world, station: station, train: train)
        }
        var focus: (x: Double, y: Double)?
        if let id = station, let found = world.station(id: id) {
            focus = (x: Double(found.location.x), y: Double(found.location.y))
        }
        if focus == nil, let id = train,
           let position = world.train(id: id)?.position,
           let location = world.location(of: position) {
            focus = (x: Double(location.position.x), y: Double(location.position.y))
        }
        if focus == nil, let first = world.stations.first {
            focus = (x: Double(first.location.x), y: Double(first.location.y))
        }
        if focus == nil, let built = WorldRegion.built(in: world) {
            focus = (x: (built.minX + built.maxX) / 2, y: (built.minY + built.maxY) / 2)
        }
        if focus == nil, let owned = WorldRegion.owned(in: world) {
            focus = (x: (owned.minX + owned.maxX) / 2, y: (owned.minY + owned.maxY) / 2)
        }
        let target: (x: Double, y: Double)
        if let focus {
            target = focus
        } else {
            let anchorRegion = WorldRegion(bounds: world.geoAnchorBounds ?? world.bounds)
            target = (x: (anchorRegion.minX + anchorRegion.maxX) / 2, y: (anchorRegion.minY + anchorRegion.maxY) / 2)
        }
        let refMetres = Double(MapScale.referenceLength) / Double(WorldCoordinate.unitsPerMetre)
        let referenceSize = 800.0 / Map3DHandoff.groundShownOverTarget * refMetres
        return Map3DHandoff.Plan(x: target.x, y: target.y, referenceSize: referenceSize)
    }
}
