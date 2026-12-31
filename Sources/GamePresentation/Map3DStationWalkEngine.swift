import Foundation

// Decision 2071: pure-integer platform and multi-storey station walk
// engine (`Map3DStationWalkEngine`).
//
// All core rules — integer trigonometry, polygon containment and
// Slide-Clamp, pillar avoidance, outdoor rectangular platform generation,
// vertical connectors, guided routes, Reduce Motion jumps, 5-ray
// anti-clipping camera with asymmetric damping (reusing
// `Map3DCameraFollowClippingEngine`), near-camera avatar fade, trilingual
// accessibility prompts, and FNV-1a 64-bit case digests — run in pure
// 64-bit integer arithmetic with zero floating-point non-determinism.
//
// Only the isolated Swift-only `toFollowRig` adapter at the bottom
// converts integer millimetres and decidegrees to `Map3DFollow.Pose.Rig`
// (metres and radians) for rendering on the follow-camera channel.

/// Output of clamping a floor coordinate into a walkable zone.
public struct Map3DWalkClampResult: Hashable, Sendable, Codable {
    public let point: Map3DWalkPointXZMm
    public let clampedToBoundary: Bool
    public let blockedByObstacle: Bool

    public init(point: Map3DWalkPointXZMm, clampedToBoundary: Bool, blockedByObstacle: Bool) {
        self.point = point
        self.clampedToBoundary = clampedToBoundary
        self.blockedByObstacle = blockedByObstacle
    }
}

/// Output of the 5-ray anti-clipping camera solver.
public struct Map3DStationWalkCameraResult: Hashable, Sendable, Codable {
    public let anchorMm: Map3DWalkPoint3DMm
    public let eyeMm: Map3DWalkPoint3DMm
    public let headingDecideg: Int
    public let pitchDecideg: Int
    public let desiredBoomMm: Int
    public let nearestRayHitMm: Int?
    public let targetBoomMm: Int
    public let resolvedBoomMm: Int
    public let pullInTriggered: Bool
    public let groundClearanceOutcome: Map3DCameraGroundOutcome?
    public let avatarOpacityPermille: Int

    public init(
        anchorMm: Map3DWalkPoint3DMm,
        eyeMm: Map3DWalkPoint3DMm,
        headingDecideg: Int,
        pitchDecideg: Int,
        desiredBoomMm: Int,
        nearestRayHitMm: Int?,
        targetBoomMm: Int,
        resolvedBoomMm: Int,
        pullInTriggered: Bool,
        groundClearanceOutcome: Map3DCameraGroundOutcome?,
        avatarOpacityPermille: Int
    ) {
        self.anchorMm = anchorMm
        self.eyeMm = eyeMm
        self.headingDecideg = headingDecideg
        self.pitchDecideg = pitchDecideg
        self.desiredBoomMm = desiredBoomMm
        self.nearestRayHitMm = nearestRayHitMm
        self.targetBoomMm = targetBoomMm
        self.resolvedBoomMm = resolvedBoomMm
        self.pullInTriggered = pullInTriggered
        self.groundClearanceOutcome = groundClearanceOutcome
        self.avatarOpacityPermille = avatarOpacityPermille
    }
}

/// Output of one deterministic frame step of the station walk engine.
public struct Map3DStationWalkStepResult: Hashable, Sendable, Codable {
    public let state: Map3DStationWalkState
    public let camera: Map3DStationWalkCameraResult
    public let movedDistanceMm: Int
    public let clampedToBoundary: Bool
    public let blockedByObstacle: Bool
    public let usedConnectorID: String?
    public let reachedDestination: Bool
    public let accessibilityEvent: Map3DStationWalkAnnouncement?

    public init(
        state: Map3DStationWalkState,
        camera: Map3DStationWalkCameraResult,
        movedDistanceMm: Int,
        clampedToBoundary: Bool,
        blockedByObstacle: Bool,
        usedConnectorID: String?,
        reachedDestination: Bool,
        accessibilityEvent: Map3DStationWalkAnnouncement?
    ) {
        self.state = state
        self.camera = camera
        self.movedDistanceMm = movedDistanceMm
        self.clampedToBoundary = clampedToBoundary
        self.blockedByObstacle = blockedByObstacle
        self.usedConnectorID = usedConnectorID
        self.reachedDestination = reachedDestination
        self.accessibilityEvent = accessibilityEvent
    }
}

/// Pure-integer measured horizontal and vertical length of a guided route.
public struct Map3DWalkRouteMetrics: Hashable, Sendable, Codable {
    public let routeID: String
    public let levelLengthMm: Int
    public let climbLengthMm: Int
    public let isStepFree: Bool

    public init(routeID: String, levelLengthMm: Int, climbLengthMm: Int, isStepFree: Bool) {
        self.routeID = routeID
        self.levelLengthMm = levelLengthMm
        self.climbLengthMm = climbLengthMm
        self.isStepFree = isStepFree
    }
}

/// Decision 2071's engine.
public enum Map3DStationWalkEngine {
    private typealias Spec = Map3DStationWalkRegistry
    private typealias Clip = Map3DCameraFollowClippingEngine

    // MARK: - Pure integer math

    /// Exact floor integer square root for any non-negative 64-bit integer.
    public static func isqrt(_ value: Int) -> Int {
        guard value > 0 else { return 0 }
        var rem = UInt64(value)
        var bit: UInt64 = 1 << 62
        while bit > rem { bit >>= 2 }
        var result: UInt64 = 0
        while bit != 0 {
            if rem >= result + bit {
                rem -= result + bit
                result = (result >> 1) + bit
            } else {
                result >>= 1
            }
            bit >>= 2
        }
        return Int(result)
    }

    /// Euclidean distance between two XZ points in millimetres (floor integer).
    public static func distanceXZMm(_ a: Map3DWalkPointXZMm, _ b: Map3DWalkPointXZMm) -> Int {
        var dx = abs(a.xMm - b.xMm)
        var dz = abs(a.zMm - b.zMm)
        var shift = 0
        while max(dx, dz) > 1_000_000_000 {
            dx >>= 1
            dz >>= 1
            shift += 1
        }
        return isqrt(dx * dx + dz * dz) << shift
    }

    /// Integer sine scaled by `trigScale` (10,000) for any angle in decidegrees.
    public static func sinScaled(_ decideg: Int) -> Int {
        let angle = Clip.normalizeYaw(decideg)
        let sign: Int
        let q: Int
        if angle <= 900 {
            sign = 1
            q = angle
        } else if angle <= 1_800 {
            sign = 1
            q = 1_800 - angle
        } else if angle <= 2_700 {
            sign = -1
            q = angle - 1_800
        } else {
            sign = -1
            q = 3_600 - angle
        }
        let deg = q / 10
        let rem = q % 10
        let low = Spec.sinQuarterTable[deg]
        let high = deg < 90 ? Spec.sinQuarterTable[deg + 1] : low
        let mag = low + (high - low) * rem / 10
        return sign * mag
    }

    /// Integer cosine scaled by `trigScale` (10,000) for any angle in decidegrees.
    public static func cosScaled(_ decideg: Int) -> Int {
        sinScaled(decideg + 900)
    }

    /// Heading in `0 ..< 3_600` decidegrees clockwise from north `(0, -1)`.
    public static func atan2Decideg(dxMm: Int, dzMm: Int) -> Int {
        if dxMm == 0 && dzMm == 0 { return 0 }
        var ax = abs(dxMm)
        var az = abs(dzMm)
        while max(ax, az) > 100_000_000 {
            ax >>= 1
            az >>= 1
        }
        var lo = 0
        var hi = 900
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if sinScaled(mid) * az <= cosScaled(mid) * ax {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        var q = lo
        if q < 900 {
            let errLow = abs(sinScaled(q) * az - cosScaled(q) * ax)
            let errHigh = abs(sinScaled(q + 1) * az - cosScaled(q + 1) * ax)
            if errHigh < errLow { q += 1 }
        }
        let raw: Int
        if dxMm >= 0 && dzMm <= 0 {
            raw = q
        } else if dxMm >= 0 && dzMm > 0 {
            raw = 1_800 - q
        } else if dxMm < 0 && dzMm > 0 {
            raw = 1_800 + q
        } else {
            raw = 3_600 - q
        }
        return Clip.normalizeYaw(raw)
    }

    private static func divFloor(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        let r = a % b
        return r < 0 ? q - 1 : q
    }

    private static func divCeil(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        let r = a % b
        return r > 0 ? q + 1 : q
    }

    // MARK: - Outdoor platform generation

    /// Auto-generates an outdoor rectangular walkable zone from platform
    /// dimensions, enforcing `yellowLineSetbackMm = 800` on every track side
    /// and `wallPaddingMm = 300` on walls and ends. Returns `nil` when the
    /// platform is too narrow or too short to hold the mandatory setbacks.
    public static func generateOutdoorPlatformZone(_ spec: Map3DOutdoorPlatformSpec) -> Map3DWalkableZone? {
        let leftSetback = spec.isIslandPlatform ? Spec.yellowLineSetbackMm : Spec.wallPaddingMm
        let rightSetback = Spec.yellowLineSetbackMm
        let usableWidth = spec.widthMm - leftSetback - rightSetback
        let usableLength = spec.lengthMm - 2 * Spec.wallPaddingMm
        guard usableWidth >= Spec.minOutdoorWalkWidthMm,
              usableLength >= Spec.minOutdoorWalkWidthMm,
              spec.clearanceHeightMm > Spec.firstPersonEyeHeightMm else {
            return nil
        }

        let minLocalX = -(spec.widthMm / 2) + leftSetback
        let maxLocalX = (spec.widthMm - spec.widthMm / 2) - rightSetback
        let minLocalZ = -(spec.lengthMm / 2) + Spec.wallPaddingMm
        let maxLocalZ = (spec.lengthMm - spec.lengthMm / 2) - Spec.wallPaddingMm

        let heading = Clip.normalizeYaw(spec.headingDecideg)
        let fwdX = sinScaled(heading)
        let fwdZ = -cosScaled(heading)
        let rightX = cosScaled(heading)
        let rightZ = sinScaled(heading)

        let localCorners: [(Int, Int)] = [
            (minLocalX, minLocalZ),
            (maxLocalX, minLocalZ),
            (maxLocalX, maxLocalZ),
            (minLocalX, maxLocalZ),
        ]
        // Local +X follows camera right; local +Z follows -forward (south when heading == 0).
        let polygon = localCorners.map { (lx, lz) -> Map3DWalkPointXZMm in
            let wx = spec.centerXMm + (lx * rightX - lz * fwdX) / Spec.trigScale
            let wz = spec.centerZMm + (lx * rightZ - lz * fwdZ) / Spec.trigScale
            return Map3DWalkPointXZMm(xMm: wx, zMm: wz)
        }
        return Map3DWalkableZone(
            id: spec.zoneID,
            storeyCode: "PLAT",
            floorYMm: spec.floorYMm,
            ceilingYMm: spec.floorYMm + spec.clearanceHeightMm,
            polygonMm: polygon,
            obstaclesMm: [],
            isPlatform: true,
            yellowLineSetbackMm: Spec.yellowLineSetbackMm
        )
    }

    /// Wraps a generated outdoor platform zone into a single-storey layout.
    public static func generateOutdoorPlatformLayout(_ spec: Map3DOutdoorPlatformSpec) -> Map3DStationWalkLayout? {
        guard let zone = generateOutdoorPlatformZone(spec) else { return nil }
        return Map3DStationWalkLayout(
            stationID: spec.zoneID,
            zones: [zone],
            connectors: [],
            cameraBlockers: [],
            guidedRoutes: []
        )
    }

    // MARK: - Polygon containment & Slide-Clamp (zero-physics)

    /// Exact integer point-in-polygon check (inclusive of edges, supports convex and concave).
    public static func isPointInPolygon(_ point: Map3DWalkPointXZMm, polygon: [Map3DWalkPointXZMm]) -> Bool {
        let count = polygon.count
        guard count >= 3 else { return false }

        var minX = polygon[0].xMm
        var maxX = minX
        var minZ = polygon[0].zMm
        var maxZ = minZ
        for i in 1 ..< count {
            let v = polygon[i]
            if v.xMm < minX { minX = v.xMm }
            if v.xMm > maxX { maxX = v.xMm }
            if v.zMm < minZ { minZ = v.zMm }
            if v.zMm > maxZ { maxZ = v.zMm }
        }
        let px = point.xMm
        let pz = point.zMm
        if px < minX || px > maxX || pz < minZ || pz > maxZ { return false }

        var inside = false
        for i in 0 ..< count {
            let a = polygon[i]
            let b = polygon[(i + 1) % count]
            let ax = a.xMm
            let az = a.zMm
            let bx = b.xMm
            let bz = b.zMm

            // Exact collinear on-segment check.
            let cross = (pz - az) * (bx - ax) - (px - ax) * (bz - az)
            if cross == 0 && px >= min(ax, bx) && px <= max(ax, bx) && pz >= min(az, bz) && pz <= max(az, bz) {
                return true
            }

            // Half-open horizontal ray cast toward +X without division.
            if (az > pz) != (bz > pz) {
                let lhs = (px - ax) * (bz - az)
                let rhs = (pz - az) * (bx - ax)
                if (bz > az && lhs < rhs) || (bz < az && lhs > rhs) {
                    inside = !inside
                }
            }
        }
        return inside
    }

    /// Whether a floor point lies inside a 2D obstacle box (inclusive).
    public static func isPointInsideObstacle(_ point: Map3DWalkPointXZMm, box: Map3DWalkBoxXZMm) -> Bool {
        point.xMm >= box.minXMm && point.xMm <= box.maxXMm && point.zMm >= box.minZMm && point.zMm <= box.maxZMm
    }

    /// Whether a floor point is strictly valid inside a walkable zone and clear of every obstacle.
    public static func isWalkable(_ point: Map3DWalkPointXZMm, in zone: Map3DWalkableZone) -> Bool {
        guard isPointInPolygon(point, polygon: zone.polygonMm) else { return false }
        for box in zone.obstaclesMm {
            if isPointInsideObstacle(point, box: box) { return false }
        }
        return true
    }

    /// Deterministic fallback point guaranteed walkable inside `zone`.
    public static func zoneSafeAnchor(_ zone: Map3DWalkableZone) -> Map3DWalkPointXZMm {
        let poly = zone.polygonMm
        let count = poly.count
        guard count >= 3 else { return poly.first ?? Map3DWalkPointXZMm(xMm: 0, zMm: 0) }
        var sumX = 0
        var sumZ = 0
        for v in poly {
            sumX += v.xMm
            sumZ += v.zMm
        }
        let centroid = Map3DWalkPointXZMm(xMm: sumX / count, zMm: sumZ / count)
        if isWalkable(centroid, in: zone) { return centroid }
        for i in 0 ..< count {
            let a = poly[i]
            let b = poly[(i + 1) % count]
            let c = poly[(i + 2) % count]
            let tri = Map3DWalkPointXZMm(xMm: (a.xMm + b.xMm + c.xMm) / 3, zMm: (a.zMm + b.zMm + c.zMm) / 3)
            if isWalkable(tri, in: zone) { return tri }
        }
        for v in poly {
            if isWalkable(v, in: zone) { return v }
        }
        return poly[0]
    }

    private static func nearestPointOnSegment(
        point: Map3DWalkPointXZMm,
        a: Map3DWalkPointXZMm,
        b: Map3DWalkPointXZMm
    ) -> Map3DWalkPointXZMm {
        let vx = b.xMm - a.xMm
        let vz = b.zMm - a.zMm
        if vx == 0 {
            return Map3DWalkPointXZMm(xMm: a.xMm, zMm: min(max(point.zMm, min(a.zMm, b.zMm)), max(a.zMm, b.zMm)))
        }
        if vz == 0 {
            return Map3DWalkPointXZMm(xMm: min(max(point.xMm, min(a.xMm, b.xMm)), max(a.xMm, b.xMm)), zMm: a.zMm)
        }
        var lenSq = vx * vx + vz * vz
        var dot = (point.xMm - a.xMm) * vx + (point.zMm - a.zMm) * vz
        if dot <= 0 { return a }
        if dot >= lenSq { return b }
        while lenSq > 1_000_000_000 {
            dot >>= 2
            lenSq >>= 2
        }
        let micro = dot * 1_000_000 / max(lenSq, 1)
        return Map3DWalkPointXZMm(
            xMm: a.xMm + vx * micro / 1_000_000,
            zMm: a.zMm + vz * micro / 1_000_000
        )
    }

    private static func distSqSafe(_ a: Map3DWalkPointXZMm, _ b: Map3DWalkPointXZMm) -> Int {
        var dx = abs(a.xMm - b.xMm)
        var dz = abs(a.zMm - b.zMm)
        while max(dx, dz) > 1_000_000_000 {
            dx >>= 1
            dz >>= 1
        }
        return dx * dx + dz * dz
    }

    private static func nudgedInsidePolygon(
        near projected: Map3DWalkPointXZMm,
        reference: Map3DWalkPointXZMm,
        polygon: [Map3DWalkPointXZMm]
    ) -> Map3DWalkPointXZMm? {
        if isPointInPolygon(projected, polygon: polygon) { return projected }
        var best: Map3DWalkPointXZMm? = nil
        var bestDist = Int.max
        for radius in 1 ... 2 {
            for dz in -radius ... radius {
                for dx in -radius ... radius {
                    if abs(dx) != radius && abs(dz) != radius { continue }
                    let cand = Map3DWalkPointXZMm(xMm: projected.xMm + dx, zMm: projected.zMm + dz)
                    if isPointInPolygon(cand, polygon: polygon) {
                        let d = distSqSafe(cand, reference)
                        if d < bestDist {
                            bestDist = d
                            best = cand
                        }
                    }
                }
            }
            if best != nil { return best }
        }
        return nil
    }

    private static func pushOutOfObstacles(
        _ start: Map3DWalkPointXZMm,
        in zone: Map3DWalkableZone
    ) -> (point: Map3DWalkPointXZMm, blocked: Bool) {
        var current = start
        var blocked = false
        let limit = zone.obstaclesMm.count + 1
        for _ in 0 ..< limit {
            var hitBox: Map3DWalkBoxXZMm? = nil
            for box in zone.obstaclesMm {
                if isPointInsideObstacle(current, box: box) {
                    hitBox = box
                    break
                }
            }
            guard let box = hitBox else { return (current, blocked) }
            blocked = true
            let candidates = [
                Map3DWalkPointXZMm(xMm: box.minXMm - 1, zMm: current.zMm),
                Map3DWalkPointXZMm(xMm: box.maxXMm + 1, zMm: current.zMm),
                Map3DWalkPointXZMm(xMm: current.xMm, zMm: box.minZMm - 1),
                Map3DWalkPointXZMm(xMm: current.xMm, zMm: box.maxZMm + 1),
                Map3DWalkPointXZMm(xMm: box.minXMm - 1, zMm: box.minZMm - 1),
                Map3DWalkPointXZMm(xMm: box.maxXMm + 1, zMm: box.minZMm - 1),
                Map3DWalkPointXZMm(xMm: box.minXMm - 1, zMm: box.maxZMm + 1),
                Map3DWalkPointXZMm(xMm: box.maxXMm + 1, zMm: box.maxZMm + 1),
            ]
            var best: Map3DWalkPointXZMm? = nil
            var bestDist = Int.max
            for cand in candidates {
                if isWalkable(cand, in: zone) {
                    let d = distSqSafe(cand, current)
                    if d < bestDist {
                        bestDist = d
                        best = cand
                    }
                }
            }
            if let chosen = best {
                current = chosen
            } else {
                return (zoneSafeAnchor(zone), true)
            }
        }
        return isWalkable(current, in: zone) ? (current, blocked) : (zoneSafeAnchor(zone), true)
    }

    /// Clamps any arbitrary floor coordinate into `zone`, guaranteeing
    /// `isWalkable(result.point, in: zone) == true`.
    public static func clampPointToZone(_ point: Map3DWalkPointXZMm, in zone: Map3DWalkableZone) -> Map3DWalkClampResult {
        if isWalkable(point, in: zone) {
            return Map3DWalkClampResult(point: point, clampedToBoundary: false, blockedByObstacle: false)
        }
        let poly = zone.polygonMm
        guard poly.count >= 3 else {
            return Map3DWalkClampResult(point: zoneSafeAnchor(zone), clampedToBoundary: true, blockedByObstacle: false)
        }

        // Clamp far-away coordinates to an expanded zone box so dot products never overflow.
        var minX = poly[0].xMm
        var maxX = minX
        var minZ = poly[0].zMm
        var maxZ = minZ
        for i in 1 ..< poly.count {
            minX = min(minX, poly[i].xMm)
            maxX = max(maxX, poly[i].xMm)
            minZ = min(minZ, poly[i].zMm)
            maxZ = max(maxZ, poly[i].zMm)
        }
        let margin = 10_000_000
        let bounded = Map3DWalkPointXZMm(
            xMm: min(max(point.xMm, minX - margin), maxX + margin),
            zMm: min(max(point.zMm, minZ - margin), maxZ + margin)
        )

        var clampedBoundary = false
        var insidePoly = bounded
        if !isPointInPolygon(bounded, polygon: poly) {
            clampedBoundary = true
            var bestPoint: Map3DWalkPointXZMm? = nil
            var bestDist = Int.max
            for i in 0 ..< poly.count {
                let proj = nearestPointOnSegment(point: bounded, a: poly[i], b: poly[(i + 1) % poly.count])
                let valid = nudgedInsidePolygon(near: proj, reference: bounded, polygon: poly) ?? poly[i]
                let d = distSqSafe(valid, bounded)
                if d < bestDist {
                    bestDist = d
                    bestPoint = valid
                }
            }
            insidePoly = bestPoint ?? zoneSafeAnchor(zone)
        }

        let pushed = pushOutOfObstacles(insidePoly, in: zone)
        let finalPoint = isWalkable(pushed.point, in: zone) ? pushed.point : zoneSafeAnchor(zone)
        return Map3DWalkClampResult(
            point: finalPoint,
            clampedToBoundary: clampedBoundary,
            blockedByObstacle: pushed.blocked
        )
    }

    private static func orientationSign(_ a: Map3DWalkPointXZMm, _ b: Map3DWalkPointXZMm, _ c: Map3DWalkPointXZMm) -> Int {
        let cross = (b.xMm - a.xMm) * (c.zMm - a.zMm) - (b.zMm - a.zMm) * (c.xMm - a.xMm)
        if cross > 0 { return 1 }
        if cross < 0 { return -1 }
        return 0
    }

    private static func segmentsProperlyCross(
        _ a: Map3DWalkPointXZMm,
        _ b: Map3DWalkPointXZMm,
        _ c: Map3DWalkPointXZMm,
        _ d: Map3DWalkPointXZMm
    ) -> Bool {
        let o1 = orientationSign(a, b, c)
        let o2 = orientationSign(a, b, d)
        let o3 = orientationSign(c, d, a)
        let o4 = orientationSign(c, d, b)
        return o1 * o2 < 0 && o3 * o4 < 0
    }

    private static func segmentIntersectsBox2D(
        _ a: Map3DWalkPointXZMm,
        _ b: Map3DWalkPointXZMm,
        box: Map3DWalkBoxXZMm
    ) -> Bool {
        if max(a.xMm, b.xMm) < box.minXMm || min(a.xMm, b.xMm) > box.maxXMm { return false }
        if max(a.zMm, b.zMm) < box.minZMm || min(a.zMm, b.zMm) > box.maxZMm { return false }
        let scale = 1_000_000
        var tEnter = 0
        var tExit = scale
        let axes: [(Int, Int, Int, Int)] = [
            (a.xMm, b.xMm - a.xMm, box.minXMm, box.maxXMm),
            (a.zMm, b.zMm - a.zMm, box.minZMm, box.maxZMm),
        ]
        for (origin, delta, bMin, bMax) in axes {
            if delta == 0 {
                if origin < bMin || origin > bMax { return false }
            } else if delta > 0 {
                let t0 = divFloor((bMin - origin) * scale, delta)
                let t1 = divCeil((bMax - origin) * scale, delta)
                if t0 > tEnter { tEnter = t0 }
                if t1 < tExit { tExit = t1 }
            } else {
                let neg = -delta
                let t0 = divFloor((origin - bMax) * scale, neg)
                let t1 = divCeil((origin - bMin) * scale, neg)
                if t0 > tEnter { tEnter = t0 }
                if t1 < tExit { tExit = t1 }
            }
            if tEnter > tExit { return false }
        }
        return tEnter <= scale && tExit >= 0
    }

    /// Whether the straight segment `from -> to` stays entirely inside `zone` without crossing edges or obstacles.
    public static func segmentStaysWalkable(
        from start: Map3DWalkPointXZMm,
        to end: Map3DWalkPointXZMm,
        in zone: Map3DWalkableZone
    ) -> Bool {
        guard isWalkable(end, in: zone) else { return false }
        for box in zone.obstaclesMm {
            if segmentIntersectsBox2D(start, end, box: box) { return false }
        }
        let poly = zone.polygonMm
        let count = poly.count
        for i in 0 ..< count {
            if segmentsProperlyCross(start, end, poly[i], poly[(i + 1) % count]) {
                return false
            }
        }
        let mid = Map3DWalkPointXZMm(xMm: (start.xMm + end.xMm) / 2, zMm: (start.zMm + end.zMm) / 2)
        if !isWalkable(mid, in: zone) { return false }
        let q1 = Map3DWalkPointXZMm(xMm: (start.xMm * 3 + end.xMm) / 4, zMm: (start.zMm * 3 + end.zMm) / 4)
        let q3 = Map3DWalkPointXZMm(xMm: (start.xMm + end.xMm * 3) / 4, zMm: (start.zMm + end.zMm * 3) / 4)
        return isWalkable(q1, in: zone) && isWalkable(q3, in: zone)
    }

    private static func advanceSafely(
        from start: Map3DWalkPointXZMm,
        toward target: Map3DWalkPointXZMm,
        in zone: Map3DWalkableZone
    ) -> Map3DWalkPointXZMm {
        if segmentStaysWalkable(from: start, to: target, in: zone) { return target }
        var lo = 0
        var hi = 1_024
        var best = start
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            let cand = Map3DWalkPointXZMm(
                xMm: start.xMm + (target.xMm - start.xMm) * mid / 1_024,
                zMm: start.zMm + (target.zMm - start.zMm) * mid / 1_024
            )
            if segmentStaysWalkable(from: start, to: cand, in: zone) {
                lo = mid
                best = cand
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    /// Moves from `start` toward `desired` with deterministic Slide-Clamp along walls and obstacles.
    public static func resolveSlideMove(
        from start: Map3DWalkPointXZMm,
        to desired: Map3DWalkPointXZMm,
        in zone: Map3DWalkableZone
    ) -> Map3DWalkClampResult {
        let safeStart = isWalkable(start, in: zone) ? start : clampPointToZone(start, in: zone).point
        if segmentStaysWalkable(from: safeStart, to: desired, in: zone) {
            return Map3DWalkClampResult(point: desired, clampedToBoundary: false, blockedByObstacle: false)
        }

        let hit = advanceSafely(from: safeStart, toward: desired, in: zone)
        var hitObstacle = false
        for box in zone.obstaclesMm {
            if isPointInsideObstacle(desired, box: box) || segmentIntersectsBox2D(safeStart, desired, box: box) {
                hitObstacle = true
                break
            }
        }
        let hitBoundary = !isPointInPolygon(desired, polygon: zone.polygonMm) || !hitObstacle

        let remX = desired.xMm - hit.xMm
        let remZ = desired.zMm - hit.zMm
        var slid = hit

        if hitObstacle {
            let slideX = advanceSafely(from: hit, toward: Map3DWalkPointXZMm(xMm: hit.xMm + remX, zMm: hit.zMm), in: zone)
            let slideZ = advanceSafely(from: hit, toward: Map3DWalkPointXZMm(xMm: hit.xMm, zMm: hit.zMm + remZ), in: zone)
            slid = distSqSafe(slideX, hit) >= distSqSafe(slideZ, hit) ? slideX : slideZ
        } else if zone.polygonMm.count >= 3 {
            let poly = zone.polygonMm
            var nearestEdgeIndex = 0
            var bestEdgeDist = Int.max
            for i in 0 ..< poly.count {
                let proj = nearestPointOnSegment(point: desired, a: poly[i], b: poly[(i + 1) % poly.count])
                let d = distSqSafe(proj, desired)
                if d < bestEdgeDist {
                    bestEdgeDist = d
                    nearestEdgeIndex = i
                }
            }
            let ea = poly[nearestEdgeIndex]
            let eb = poly[(nearestEdgeIndex + 1) % poly.count]
            let ex = eb.xMm - ea.xMm
            let ez = eb.zMm - ea.zMm
            var lenSq = ex * ex + ez * ez
            if lenSq > 0 {
                var dot = remX * ex + remZ * ez
                while lenSq > 1_000_000_000 {
                    dot >>= 2
                    lenSq >>= 2
                }
                let micro = dot * 1_000_000 / max(lenSq, 1)
                let slideTarget = Map3DWalkPointXZMm(
                    xMm: hit.xMm + ex * micro / 1_000_000,
                    zMm: hit.zMm + ez * micro / 1_000_000
                )
                let directSlide = advanceSafely(from: hit, toward: slideTarget, in: zone)
                if directSlide != hit {
                    slid = directSlide
                } else {
                    let clampedSlide = clampPointToZone(slideTarget, in: zone).point
                    if segmentStaysWalkable(from: hit, to: clampedSlide, in: zone) {
                        slid = clampedSlide
                    }
                }
            }
        }

        let finalPoint = isWalkable(slid, in: zone) ? slid : hit
        return Map3DWalkClampResult(
            point: finalPoint,
            clampedToBoundary: hitBoundary,
            blockedByObstacle: hitObstacle
        )
    }

    // MARK: - 5-ray anti-clipping camera & asymmetric damping

    /// Linear avatar opacity fade between 900 mm (1000 permille) and 550 mm (0 permille).
    public static func avatarOpacityPermille(boomMm: Int, cameraMode: Map3DStationWalkCameraMode) -> Int {
        if cameraMode == .firstPerson1600Mm { return 0 }
        if boomMm >= Spec.avatarFadeStartMm { return Spec.permilleScale }
        if boomMm <= Spec.avatarFadeZeroMm { return 0 }
        return (boomMm - Spec.avatarFadeZeroMm) * Spec.permilleScale / (Spec.avatarFadeStartMm - Spec.avatarFadeZeroMm)
    }

    /// Desired over-shoulder boom for a preset index (clamped to `0...2`), or 0 in first-person mode.
    public static func desiredBoomMm(cameraMode: Map3DStationWalkCameraMode, boomPresetIndex: Int) -> Int {
        guard cameraMode == .overShoulderMiniature else { return 0 }
        let idx = min(max(boomPresetIndex, 0), Spec.overShoulderBoomPresetsMm.count - 1)
        return Spec.overShoulderBoomPresetsMm[idx]
    }

    /// Exact integer ray-vs-AABB hit distance in millimetres along a ray of length `maxDistanceMm`.
    public static func rayHitBoxDistanceMm(
        origin: Map3DWalkPoint3DMm,
        delta: Map3DWalkPoint3DMm,
        maxDistanceMm: Int,
        box: Map3DWalkBox3DMm
    ) -> Int? {
        guard maxDistanceMm > 0 else { return nil }
        let bound = 10_000_000
        if origin.xMm < box.minXMm - bound || origin.xMm > box.maxXMm + bound { return nil }
        if origin.yMm < box.minYMm - bound || origin.yMm > box.maxYMm + bound { return nil }
        if origin.zMm < box.minZMm - bound || origin.zMm > box.maxZMm + bound { return nil }

        let scale = 1_000_000
        var tEnter = 0
        var tExit = scale
        let axes: [(Int, Int, Int, Int)] = [
            (origin.xMm, delta.xMm, box.minXMm, box.maxXMm),
            (origin.yMm, delta.yMm, box.minYMm, box.maxYMm),
            (origin.zMm, delta.zMm, box.minZMm, box.maxZMm),
        ]
        for (o, d, bMin, bMax) in axes {
            if d == 0 {
                if o < bMin || o > bMax { return nil }
            } else if d > 0 {
                let t0 = divFloor((bMin - o) * scale, d)
                let t1 = divCeil((bMax - o) * scale, d)
                if t0 > tEnter { tEnter = t0 }
                if t1 < tExit { tExit = t1 }
            } else {
                let neg = -d
                let t0 = divFloor((o - bMax) * scale, neg)
                let t1 = divCeil((o - bMin) * scale, neg)
                if t0 > tEnter { tEnter = t0 }
                if t1 < tExit { tExit = t1 }
            }
            if tEnter > tExit { return nil }
        }
        guard tEnter <= scale && tExit >= 0 else { return nil }
        let clampedEnter = max(0, tEnter)
        return (clampedEnter * maxDistanceMm + scale / 2) / scale
    }

    private static func rayHitSlabDistanceMm(
        originY: Int,
        deltaY: Int,
        maxDistanceMm: Int,
        floorYMm: Int,
        ceilingYMm: Int
    ) -> Int? {
        guard maxDistanceMm > 0, deltaY != 0 else { return nil }
        var nearest: Int? = nil
        if deltaY > 0 {
            if originY >= ceilingYMm {
                nearest = 0
            } else if originY + deltaY >= ceilingYMm {
                nearest = (ceilingYMm - originY) * maxDistanceMm / deltaY
            }
        } else {
            let neg = -deltaY
            if originY <= floorYMm {
                nearest = 0
            } else if originY + deltaY <= floorYMm {
                nearest = (originY - floorYMm) * maxDistanceMm / neg
            }
        }
        return nearest
    }

    /// Asymmetric boom damping: instant 1000 permille pull-in, smooth release via
    /// `Map3DCameraFollowClippingEngine.alphaPermille` and `dampedStep`.
    public static func stepBoomAsymmetric(
        currentBoomMm: Int,
        targetBoomMm: Int,
        dtMs: Int
    ) -> (resolvedBoomMm: Int, pullInTriggered: Bool) {
        if targetBoomMm < currentBoomMm {
            // Immediate pull-in (`boomPullInAlphaPermille = 1_000`) prevents wall clipping.
            let step = Clip.dampedStep(targetBoomMm - currentBoomMm, alphaPermille: Spec.boomPullInAlphaPermille)
            return (max(targetBoomMm, currentBoomMm + step), true)
        }
        if targetBoomMm > currentBoomMm {
            let alpha = Clip.alphaPermille(dtMs: dtMs, gainPermille: Spec.boomReleaseGainPermille)
            let step = Clip.dampedStep(targetBoomMm - currentBoomMm, alphaPermille: alpha)
            return (min(targetBoomMm, currentBoomMm + step), false)
        }
        return (currentBoomMm, false)
    }

    /// Solves the 5-ray anti-clipping camera, asymmetric boom damping, near-camera
    /// avatar fade, and optional outdoor overhead/ground clearance guard.
    public static func resolveCamera(
        state: Map3DStationWalkState,
        zone: Map3DWalkableZone?,
        blockers: [Map3DWalkBox3DMm],
        dtMs: Int,
        outdoorGroundHeightMm: Int? = nil,
        outdoorOverheadDeckBottomMm: Int? = nil,
        outdoorOverheadDeckTopMm: Int? = nil
    ) -> Map3DStationWalkCameraResult {
        let heading = Clip.normalizeYaw(state.headingDecideg)
        let pitch = min(max(state.pitchDecideg, Spec.pitchMinDecideg), Spec.pitchMaxDecideg)
        let clampedDt = Clip.clampDt(dtMs)

        if state.cameraMode == .firstPerson1600Mm {
            let anchor = Map3DWalkPoint3DMm(xMm: state.xMm, yMm: state.yMm + Spec.firstPersonEyeHeightMm, zMm: state.zMm)
            var eyeY = anchor.yMm
            var groundOutcome: Map3DCameraGroundOutcome? = nil
            if let ground = outdoorGroundHeightMm {
                let res = Clip.resolveGround(
                    Map3DCameraGroundInput(
                        mode: .freeOrbit,
                        desiredAltitudeMm: eyeY,
                        terrainHeightMm: ground,
                        waterSurfaceMm: nil,
                        viaductDeckMm: nil,
                        overheadDeckBottomMm: outdoorOverheadDeckBottomMm,
                        overheadDeckTopMm: outdoorOverheadDeckTopMm
                    )
                )
                eyeY = res.altitudeMm
                groundOutcome = res.outcome
            }
            return Map3DStationWalkCameraResult(
                anchorMm: anchor,
                eyeMm: Map3DWalkPoint3DMm(xMm: anchor.xMm, yMm: eyeY, zMm: anchor.zMm),
                headingDecideg: heading,
                pitchDecideg: pitch,
                desiredBoomMm: 0,
                nearestRayHitMm: nil,
                targetBoomMm: 0,
                resolvedBoomMm: 0,
                pullInTriggered: false,
                groundClearanceOutcome: groundOutcome,
                avatarOpacityPermille: 0
            )
        }

        let desiredBoom = desiredBoomMm(cameraMode: state.cameraMode, boomPresetIndex: state.boomPresetIndex)
        let fwdX = sinScaled(heading)
        let fwdZ = -cosScaled(heading)
        let rightX = cosScaled(heading)
        let rightZ = sinScaled(heading)
        let sideSign = state.shoulderSide == .right ? 1 : -1

        let anchor = Map3DWalkPoint3DMm(
            xMm: state.xMm + sideSign * Spec.shoulderLateralOffsetMm * rightX / Spec.trigScale,
            yMm: state.yMm + Spec.shoulderHeightMm,
            zMm: state.zMm + sideSign * Spec.shoulderLateralOffsetMm * rightZ / Spec.trigScale
        )

        let cosPitch = cosScaled(pitch)
        let sinPitch = sinScaled(pitch)
        let backX = -fwdX * cosPitch / Spec.trigScale
        let backY = sinPitch
        let backZ = -fwdZ * cosPitch / Spec.trigScale
        let rayDelta = Map3DWalkPoint3DMm(
            xMm: backX * desiredBoom / Spec.trigScale,
            yMm: backY * desiredBoom / Spec.trigScale,
            zMm: backZ * desiredBoom / Spec.trigScale
        )

        let sideOffX = Spec.raySideOffsetMm * rightX / Spec.trigScale
        let sideOffZ = Spec.raySideOffsetMm * rightZ / Spec.trigScale
        let rayOrigins: [Map3DWalkPoint3DMm] = [
            anchor,
            Map3DWalkPoint3DMm(xMm: anchor.xMm - sideOffX, yMm: anchor.yMm, zMm: anchor.zMm - sideOffZ),
            Map3DWalkPoint3DMm(xMm: anchor.xMm + sideOffX, yMm: anchor.yMm, zMm: anchor.zMm + sideOffZ),
            Map3DWalkPoint3DMm(xMm: anchor.xMm, yMm: anchor.yMm + Spec.rayUpOffsetMm, zMm: anchor.zMm),
            Map3DWalkPoint3DMm(xMm: anchor.xMm, yMm: anchor.yMm - Spec.rayDownOffsetMm, zMm: anchor.zMm),
        ]

        var nearestHit: Int? = nil
        for rayOrigin in rayOrigins {
            for blocker in blockers {
                if let hit = rayHitBoxDistanceMm(origin: rayOrigin, delta: rayDelta, maxDistanceMm: desiredBoom, box: blocker) {
                    if nearestHit == nil || hit < nearestHit! { nearestHit = hit }
                }
            }
            if let zone {
                if let slabHit = rayHitSlabDistanceMm(
                    originY: rayOrigin.yMm,
                    deltaY: rayDelta.yMm,
                    maxDistanceMm: desiredBoom,
                    floorYMm: zone.floorYMm,
                    ceilingYMm: zone.ceilingYMm
                ) {
                    if nearestHit == nil || slabHit < nearestHit! { nearestHit = slabHit }
                }
            }
        }

        let targetBoom: Int
        if let hit = nearestHit {
            targetBoom = min(desiredBoom, max(Spec.minCameraBoomMm, hit - Spec.cameraWallMarginMm))
        } else {
            targetBoom = desiredBoom
        }

        let damped = stepBoomAsymmetric(currentBoomMm: state.currentBoomMm, targetBoomMm: targetBoom, dtMs: clampedDt)
        let resolvedBoom = damped.resolvedBoomMm
        let opacity = avatarOpacityPermille(boomMm: resolvedBoom, cameraMode: state.cameraMode)

        let eyeX = anchor.xMm + backX * resolvedBoom / Spec.trigScale
        var eyeY = anchor.yMm + backY * resolvedBoom / Spec.trigScale
        let eyeZ = anchor.zMm + backZ * resolvedBoom / Spec.trigScale

        var groundOutcome: Map3DCameraGroundOutcome? = nil
        if let ground = outdoorGroundHeightMm {
            let res = Clip.resolveGround(
                Map3DCameraGroundInput(
                    mode: .freeOrbit,
                    desiredAltitudeMm: eyeY,
                    terrainHeightMm: ground,
                    waterSurfaceMm: nil,
                    viaductDeckMm: nil,
                    overheadDeckBottomMm: outdoorOverheadDeckBottomMm,
                    overheadDeckTopMm: outdoorOverheadDeckTopMm
                )
            )
            eyeY = res.altitudeMm
            groundOutcome = res.outcome
        } else if let zone {
            let minY = zone.floorYMm + Spec.cameraWallMarginMm
            let maxY = zone.ceilingYMm - Spec.cameraWallMarginMm
            if minY <= maxY {
                eyeY = min(max(eyeY, minY), maxY)
            }
        }

        return Map3DStationWalkCameraResult(
            anchorMm: anchor,
            eyeMm: Map3DWalkPoint3DMm(xMm: eyeX, yMm: eyeY, zMm: eyeZ),
            headingDecideg: heading,
            pitchDecideg: pitch,
            desiredBoomMm: desiredBoom,
            nearestRayHitMm: nearestHit,
            targetBoomMm: targetBoom,
            resolvedBoomMm: resolvedBoom,
            pullInTriggered: damped.pullInTriggered,
            groundClearanceOutcome: groundOutcome,
            avatarOpacityPermille: opacity
        )
    }

    // MARK: - Session lifecycle & mode helpers

    /// Enters a station walk session, clamping the start point, locking game
    /// speed to 1x while remembering `currentGameSpeed` for restore on exit.
    public static func enterStation(
        layout: Map3DStationWalkLayout,
        storeyCode: String? = nil,
        startXZMm: Map3DWalkPointXZMm? = nil,
        headingDecideg: Int = 0,
        cameraMode: Map3DStationWalkCameraMode = .overShoulderMiniature,
        boomPresetIndex: Int = 1,
        currentGameSpeed: Int = 1,
        reduceMotion: Bool = false
    ) -> Map3DStationWalkState {
        let chosenZone = storeyCode.flatMap { layout.zone(forStorey: $0) } ?? layout.zones.first
        let floorY = chosenZone?.floorYMm ?? 0
        let code = chosenZone?.storeyCode ?? (storeyCode ?? "PLAT")
        let rawStart = startXZMm ?? (chosenZone.map(zoneSafeAnchor) ?? Map3DWalkPointXZMm(xMm: 0, zMm: 0))
        let safeStart = chosenZone.map { clampPointToZone(rawStart, in: $0).point } ?? rawStart
        let preset = min(max(boomPresetIndex, 0), Spec.overShoulderBoomPresetsMm.count - 1)
        let boom = desiredBoomMm(cameraMode: cameraMode, boomPresetIndex: preset)
        let pitch = cameraMode == .firstPerson1600Mm ? Spec.defaultFirstPersonPitchDecideg : Spec.defaultOverShoulderPitchDecideg
        return Map3DStationWalkState(
            storeyCode: code,
            xMm: safeStart.xMm,
            yMm: floorY,
            zMm: safeStart.zMm,
            headingDecideg: Clip.normalizeYaw(headingDecideg),
            pitchDecideg: pitch,
            cameraMode: cameraMode,
            shoulderSide: .right,
            boomPresetIndex: preset,
            currentBoomMm: boom,
            avatarOpacityPermille: avatarOpacityPermille(boomMm: boom, cameraMode: cameraMode),
            savedGameSpeedBeforeEntry: currentGameSpeed,
            activeInputMode: .tapToMove,
            tapDestination: nil,
            activeRouteID: nil,
            activeRouteWaypointIndex: 0,
            isFastWalking: false,
            reduceMotion: reduceMotion
        )
    }

    /// Game speed multiplier to restore upon leaving station walk.
    public static func exitStationRestoredGameSpeed(_ state: Map3DStationWalkState) -> Int {
        state.savedGameSpeedBeforeEntry ?? Spec.forcedWalkGameSpeedMultiplier
    }

    /// Switches camera mode between over-shoulder miniature and first-person 1,600 mm.
    public static func withCameraMode(
        _ mode: Map3DStationWalkCameraMode,
        state: Map3DStationWalkState
    ) -> Map3DStationWalkState {
        var next = state
        next.cameraMode = mode
        let boom = desiredBoomMm(cameraMode: mode, boomPresetIndex: next.boomPresetIndex)
        next.currentBoomMm = boom
        next.avatarOpacityPermille = avatarOpacityPermille(boomMm: boom, cameraMode: mode)
        next.pitchDecideg = mode == .firstPerson1600Mm ? Spec.defaultFirstPersonPitchDecideg : Spec.defaultOverShoulderPitchDecideg
        return next
    }

    /// Cycles the over-shoulder boom preset (`0 -> 1 -> 2 -> 0`: 2,700 / 4,100 / 6,000 mm).
    public static func cyclingBoomPreset(_ state: Map3DStationWalkState) -> Map3DStationWalkState {
        var next = state
        next.boomPresetIndex = (min(max(state.boomPresetIndex, 0), Spec.overShoulderBoomPresetsMm.count - 1) + 1)
            % Spec.overShoulderBoomPresetsMm.count
        return next
    }

    /// Toggles the over-shoulder camera side between right (+380 mm) and left (-380 mm).
    public static func togglingShoulderSide(_ state: Map3DStationWalkState) -> Map3DStationWalkState {
        var next = state
        next.shoulderSide = state.shoulderSide == .right ? .left : .right
        return next
    }

    // MARK: - Vertical connectors & route metrics

    private static func findConnectorInRange(
        id: String?,
        state: Map3DStationWalkState,
        layout: Map3DStationWalkLayout
    ) -> (connector: Map3DVerticalConnector, targetStorey: String, targetXZ: Map3DWalkPointXZMm, targetY: Int)? {
        guard let id else { return nil }
        guard let conn = layout.connectors.first(where: { $0.id == id }) else { return nil }
        let here = Map3DWalkPointXZMm(xMm: state.xMm, zMm: state.zMm)
        if conn.fromStorey == state.storeyCode && distanceXZMm(here, conn.fromXZMm) <= Spec.connectorTriggerRadiusMm {
            return (conn, conn.toStorey, conn.toXZMm, conn.toYMm)
        }
        if conn.toStorey == state.storeyCode && distanceXZMm(here, conn.toXZMm) <= Spec.connectorTriggerRadiusMm {
            return (conn, conn.fromStorey, conn.fromXZMm, conn.fromYMm)
        }
        return nil
    }

    /// Computes horizontal level distance and vertical climb distance of a guided route in millimetres.
    public static func routeMetrics(for route: Map3DWalkGuidedRoute) -> Map3DWalkRouteMetrics {
        var level = 0
        var climb = 0
        let wps = route.waypoints
        if wps.count >= 2 {
            for i in 1 ..< wps.count {
                let prev = wps[i - 1]
                let curr = wps[i]
                level += distanceXZMm(
                    Map3DWalkPointXZMm(xMm: prev.xMm, zMm: prev.zMm),
                    Map3DWalkPointXZMm(xMm: curr.xMm, zMm: curr.zMm)
                )
                climb += abs(curr.yMm - prev.yMm)
            }
        }
        return Map3DWalkRouteMetrics(
            routeID: route.id,
            levelLengthMm: level,
            climbLengthMm: climb,
            isStepFree: route.isStepFree
        )
    }

    /// Indices of Reduce Motion key stops along a guided route (start, exits, gates, connectors, platforms, end).
    public static func guidedKeyStopIndices(for route: Map3DWalkGuidedRoute) -> [Int] {
        let count = route.waypoints.count
        guard count > 0 else { return [] }
        var indices: [Int] = []
        for i in 0 ..< count {
            if i == 0 || i == count - 1 || route.waypoints[i].kind.isKeyStop {
                indices.append(i)
            }
        }
        return indices
    }

    // MARK: - Main deterministic frame step

    /// Advances station walk state by one deterministic integer step.
    public static func step(
        state: Map3DStationWalkState,
        command: Map3DStationWalkCommand,
        layout: Map3DStationWalkLayout
    ) -> Map3DStationWalkStepResult {
        let dt = Clip.clampDt(command.dtMs)
        var next = state
        next.activeInputMode = command.inputMode
        next.reduceMotion = command.reduceMotion

        // Apply manual look deltas with Map3DCameraFollowClippingEngine yaw rate limit (90 deg/s).
        if command.lookYawDeltaDecideg != 0 {
            let maxYaw = Clip.maxYawStep(dtMs: dt)
            let appliedYaw = min(max(command.lookYawDeltaDecideg, -maxYaw), maxYaw)
            next.headingDecideg = Clip.normalizeYaw(next.headingDecideg + appliedYaw)
        } else {
            next.headingDecideg = Clip.normalizeYaw(next.headingDecideg)
        }
        if command.lookPitchDeltaDecideg != 0 {
            let maxPitch = Spec.stickPitchRateDecidegPerSec * dt / Spec.msPerSecond
            let appliedPitch = min(max(command.lookPitchDeltaDecideg, -maxPitch), maxPitch)
            next.pitchDecideg = min(max(next.pitchDecideg + appliedPitch, Spec.pitchMinDecideg), Spec.pitchMaxDecideg)
        } else {
            next.pitchDecideg = min(max(next.pitchDecideg, Spec.pitchMinDecideg), Spec.pitchMaxDecideg)
        }

        guard let startZone = layout.zone(forStorey: next.storeyCode) ?? layout.zones.first else {
            let camera = resolveCamera(
                state: next,
                zone: nil,
                blockers: layout.cameraBlockers,
                dtMs: dt,
                outdoorGroundHeightMm: command.outdoorGroundHeightMm,
                outdoorOverheadDeckBottomMm: command.outdoorOverheadDeckBottomMm,
                outdoorOverheadDeckTopMm: command.outdoorOverheadDeckTopMm
            )
            return Map3DStationWalkStepResult(
                state: next,
                camera: camera,
                movedDistanceMm: 0,
                clampedToBoundary: false,
                blockedByObstacle: false,
                usedConnectorID: nil,
                reachedDestination: false,
                accessibilityEvent: nil
            )
        }

        // Ensure current coordinates lie inside the active zone.
        let originCheck = clampPointToZone(Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm), in: startZone)
        next.storeyCode = startZone.storeyCode
        next.xMm = originCheck.point.xMm
        next.yMm = startZone.floorYMm
        next.zMm = originCheck.point.zMm

        var activeZone = startZone
        var movedDistance = 0
        var clampedBoundary = originCheck.clampedToBoundary
        var blockedObstacle = originCheck.blockedByObstacle
        var usedConnectorID: String? = nil
        var reachedDestination = false
        var announcement: Map3DStationWalkAnnouncement? = nil

        // 1. Explicit vertical connector transition (stairs / escalator / lift).
        if let link = findConnectorInRange(id: command.requestedConnectorID, state: next, layout: layout),
           let destZone = layout.zone(forStorey: link.targetStorey) {
            let safeDest = clampPointToZone(link.targetXZ, in: destZone).point
            let horiz = distanceXZMm(Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm), safeDest)
            let vert = abs(destZone.floorYMm - next.yMm)
            movedDistance = horiz + vert
            next.storeyCode = destZone.storeyCode
            next.xMm = safeDest.xMm
            next.yMm = destZone.floorYMm
            next.zMm = safeDest.zMm
            next.tapDestination = nil
            activeZone = destZone
            usedConnectorID = link.connector.id
            announcement = Map3DStationWalkAnnouncement(
                kind: .changedStorey,
                storeyCode: destZone.storeyCode,
                targetLabelKey: link.connector.id,
                distanceM: movedDistance / 1_000,
                isPlatform: destZone.isPlatform,
                isStepFree: link.connector.isStepFree
            )
        } else {
            switch command.inputMode {
            case .tapToMove:
                if let rawTap = command.tapTargetXZMm {
                    let clampedTap = clampPointToZone(rawTap, in: activeZone)
                    next.tapDestination = clampedTap.point
                    next.isFastWalking = command.tapFastWalk
                    if clampedTap.clampedToBoundary { clampedBoundary = true }
                    if clampedTap.blockedByObstacle { blockedObstacle = true }
                }
                if let dest = next.tapDestination {
                    let here = Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm)
                    if command.reduceMotion {
                        // Reduce Motion: instant fade-jump to the safe destination without sliding.
                        let safeDest = clampPointToZone(dest, in: activeZone).point
                        let dx = safeDest.xMm - here.xMm
                        let dz = safeDest.zMm - here.zMm
                        movedDistance = distanceXZMm(here, safeDest)
                        if command.lookYawDeltaDecideg == 0 && (dx != 0 || dz != 0) {
                            next.headingDecideg = atan2Decideg(dxMm: dx, dzMm: dz)
                        }
                        next.xMm = safeDest.xMm
                        next.zMm = safeDest.zMm
                        next.tapDestination = nil
                        reachedDestination = true
                        announcement = Map3DStationWalkAnnouncement(
                            kind: clampedBoundary ? .clampedAtBoundary : .arrivedDestination,
                            storeyCode: activeZone.storeyCode,
                            targetLabelKey: "",
                            distanceM: movedDistance / 1_000,
                            isPlatform: activeZone.isPlatform,
                            isStepFree: true
                        )
                    } else {
                        let dist = distanceXZMm(here, dest)
                        let speed = next.isFastWalking ? Spec.fastWalkSpeedMmPerSec : Spec.walkSpeedMmPerSec
                        let maxStep = speed * dt / Spec.msPerSecond
                        let targetStep: Map3DWalkPointXZMm
                        if dist <= Spec.tapArrivalToleranceMm || dist <= maxStep {
                            targetStep = dest
                        } else {
                            let dx = dest.xMm - here.xMm
                            let dz = dest.zMm - here.zMm
                            targetStep = Map3DWalkPointXZMm(
                                xMm: here.xMm + dx * maxStep / dist,
                                zMm: here.zMm + dz * maxStep / dist
                            )
                        }
                        let slide = resolveSlideMove(from: here, to: targetStep, in: activeZone)
                        movedDistance = distanceXZMm(here, slide.point)
                        if slide.clampedToBoundary { clampedBoundary = true }
                        if slide.blockedByObstacle { blockedObstacle = true }
                        let moveDx = slide.point.xMm - here.xMm
                        let moveDz = slide.point.zMm - here.zMm
                        if command.lookYawDeltaDecideg == 0 && (moveDx != 0 || moveDz != 0) {
                            let desiredHeading = atan2Decideg(dxMm: moveDx, dzMm: moveDz)
                            let deltaYaw = Clip.shortestYawDelta(from: next.headingDecideg, to: desiredHeading)
                            let yawLimit = Clip.maxYawStep(dtMs: dt)
                            let turn = min(max(deltaYaw, -yawLimit), yawLimit)
                            next.headingDecideg = Clip.normalizeYaw(next.headingDecideg + turn)
                        }
                        next.xMm = slide.point.xMm
                        next.zMm = slide.point.zMm
                        let remaining = distanceXZMm(slide.point, dest)
                        if remaining <= Spec.tapArrivalToleranceMm {
                            next.tapDestination = nil
                            reachedDestination = true
                            announcement = Map3DStationWalkAnnouncement(
                                kind: clampedBoundary ? .clampedAtBoundary : .arrivedDestination,
                                storeyCode: activeZone.storeyCode,
                                targetLabelKey: "",
                                distanceM: movedDistance / 1_000,
                                isPlatform: activeZone.isPlatform,
                                isStepFree: true
                            )
                        } else if movedDistance == 0 {
                            next.tapDestination = nil
                            announcement = Map3DStationWalkAnnouncement(
                                kind: .clampedAtBoundary,
                                storeyCode: activeZone.storeyCode,
                                targetLabelKey: "",
                                distanceM: 0,
                                isPlatform: activeZone.isPlatform,
                                isStepFree: true
                            )
                        } else if clampedBoundary {
                            announcement = Map3DStationWalkAnnouncement(
                                kind: .clampedAtBoundary,
                                storeyCode: activeZone.storeyCode,
                                targetLabelKey: "",
                                distanceM: movedDistance / 1_000,
                                isPlatform: activeZone.isPlatform,
                                isStepFree: true
                            )
                        }
                    }
                }

            case .dualStick:
                next.tapDestination = nil
                let sx = min(max(command.moveStickXPermille, -Spec.stickMaxMagnitudePermille), Spec.stickMaxMagnitudePermille)
                let sy = min(max(command.moveStickYPermille, -Spec.stickMaxMagnitudePermille), Spec.stickMaxMagnitudePermille)
                let mag = isqrt(sx * sx + sy * sy)
                if mag <= Spec.stickDeadzonePermille {
                    next.isFastWalking = false
                } else {
                    let speed: Int
                    if mag > Spec.stickFastWalkThresholdPermille {
                        next.isFastWalking = true
                        speed = Spec.fastWalkSpeedMmPerSec
                    } else {
                        next.isFastWalking = false
                        let denom = Spec.permilleScale - Spec.stickDeadzonePermille
                        let ratio = min(Spec.permilleScale, (mag - Spec.stickDeadzonePermille) * Spec.permilleScale / denom)
                        speed = Spec.walkSpeedMmPerSec * ratio / Spec.permilleScale
                    }
                    let stepDist = speed * dt / Spec.msPerSecond
                    let fwdX = sinScaled(next.headingDecideg)
                    let fwdZ = -cosScaled(next.headingDecideg)
                    let rightX = cosScaled(next.headingDecideg)
                    let rightZ = sinScaled(next.headingDecideg)
                    let worldDx = sy * fwdX + sx * rightX
                    let worldDz = sy * fwdZ + sx * rightZ
                    let norm = isqrt(worldDx * worldDx + worldDz * worldDz)
                    if norm > 0 && stepDist > 0 {
                        let here = Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm)
                        let desired = Map3DWalkPointXZMm(
                            xMm: here.xMm + worldDx * stepDist / norm,
                            zMm: here.zMm + worldDz * stepDist / norm
                        )
                        let slide = resolveSlideMove(from: here, to: desired, in: activeZone)
                        movedDistance = distanceXZMm(here, slide.point)
                        if slide.clampedToBoundary { clampedBoundary = true }
                        if slide.blockedByObstacle { blockedObstacle = true }
                        next.xMm = slide.point.xMm
                        next.zMm = slide.point.zMm
                        if clampedBoundary {
                            announcement = Map3DStationWalkAnnouncement(
                                kind: .clampedAtBoundary,
                                storeyCode: activeZone.storeyCode,
                                targetLabelKey: "",
                                distanceM: movedDistance / 1_000,
                                isPlatform: activeZone.isPlatform,
                                isStepFree: true
                            )
                        }
                    }
                }

            case .guidedRoute:
                next.tapDestination = nil
                let routeID = command.guidedRouteID ?? next.activeRouteID
                if let routeID, let route = layout.route(id: routeID), !route.waypoints.isEmpty {
                    let switching = next.activeRouteID != route.id
                    next.activeRouteID = route.id
                    if switching {
                        next.activeRouteWaypointIndex = 0
                    }
                    let currentIdx = min(max(next.activeRouteWaypointIndex, 0), route.waypoints.count - 1)
                    if command.reduceMotion {
                        // Reduce Motion: jump directly to next key stop (exit / gate / connector / platform).
                        let keyStops = guidedKeyStopIndices(for: route)
                        let targetIdx: Int
                        if command.advanceKeyStop {
                            targetIdx = keyStops.first(where: { $0 > currentIdx }) ?? (route.waypoints.count - 1)
                        } else {
                            targetIdx = currentIdx
                        }
                        let wp = route.waypoints[targetIdx]
                        if let destZone = layout.zone(forStorey: wp.storeyCode) {
                            let safe = clampPointToZone(Map3DWalkPointXZMm(xMm: wp.xMm, zMm: wp.zMm), in: destZone).point
                            let horiz = distanceXZMm(Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm), safe)
                            let vert = abs(destZone.floorYMm - next.yMm)
                            movedDistance = horiz + vert
                            if destZone.storeyCode != next.storeyCode {
                                usedConnectorID = wp.labelKey
                            }
                            next.storeyCode = destZone.storeyCode
                            next.xMm = safe.xMm
                            next.yMm = destZone.floorYMm
                            next.zMm = safe.zMm
                            activeZone = destZone
                            next.activeRouteWaypointIndex = targetIdx
                            if targetIdx + 1 < route.waypoints.count {
                                let lookAhead = route.waypoints[targetIdx + 1]
                                let ldx = lookAhead.xMm - safe.xMm
                                let ldz = lookAhead.zMm - safe.zMm
                                if command.lookYawDeltaDecideg == 0 && (ldx != 0 || ldz != 0) {
                                    next.headingDecideg = atan2Decideg(dxMm: ldx, dzMm: ldz)
                                }
                            }
                            reachedDestination = targetIdx == route.waypoints.count - 1
                            announcement = Map3DStationWalkAnnouncement(
                                kind: reachedDestination ? .arrivedDestination : .guidedStep,
                                storeyCode: destZone.storeyCode,
                                targetLabelKey: wp.labelKey,
                                distanceM: movedDistance / 1_000,
                                isPlatform: destZone.isPlatform,
                                isStepFree: route.isStepFree
                            )
                        }
                    } else if currentIdx + 1 < route.waypoints.count {
                        let targetWp = route.waypoints[currentIdx + 1]
                        if targetWp.storeyCode != next.storeyCode {
                            if let destZone = layout.zone(forStorey: targetWp.storeyCode) {
                                let safe = clampPointToZone(Map3DWalkPointXZMm(xMm: targetWp.xMm, zMm: targetWp.zMm), in: destZone).point
                                let horiz = distanceXZMm(Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm), safe)
                                let vert = abs(destZone.floorYMm - next.yMm)
                                movedDistance = horiz + vert
                                next.storeyCode = destZone.storeyCode
                                next.xMm = safe.xMm
                                next.yMm = destZone.floorYMm
                                next.zMm = safe.zMm
                                activeZone = destZone
                                next.activeRouteWaypointIndex = currentIdx + 1
                                usedConnectorID = targetWp.labelKey
                                reachedDestination = next.activeRouteWaypointIndex == route.waypoints.count - 1
                                announcement = Map3DStationWalkAnnouncement(
                                    kind: .changedStorey,
                                    storeyCode: destZone.storeyCode,
                                    targetLabelKey: targetWp.labelKey,
                                    distanceM: movedDistance / 1_000,
                                    isPlatform: destZone.isPlatform,
                                    isStepFree: route.isStepFree
                                )
                            }
                        } else {
                            let here = Map3DWalkPointXZMm(xMm: next.xMm, zMm: next.zMm)
                            let dest = clampPointToZone(Map3DWalkPointXZMm(xMm: targetWp.xMm, zMm: targetWp.zMm), in: activeZone).point
                            let dist = distanceXZMm(here, dest)
                            let stepDist = Spec.walkSpeedMmPerSec * dt / Spec.msPerSecond
                            let stepTarget: Map3DWalkPointXZMm
                            if dist <= Spec.tapArrivalToleranceMm || dist <= stepDist {
                                stepTarget = dest
                            } else {
                                stepTarget = Map3DWalkPointXZMm(
                                    xMm: here.xMm + (dest.xMm - here.xMm) * stepDist / dist,
                                    zMm: here.zMm + (dest.zMm - here.zMm) * stepDist / dist
                                )
                            }
                            let slide = resolveSlideMove(from: here, to: stepTarget, in: activeZone)
                            movedDistance = distanceXZMm(here, slide.point)
                            if slide.clampedToBoundary { clampedBoundary = true }
                            if slide.blockedByObstacle { blockedObstacle = true }
                            let mdx = slide.point.xMm - here.xMm
                            let mdz = slide.point.zMm - here.zMm
                            if command.lookYawDeltaDecideg == 0 && (mdx != 0 || mdz != 0) {
                                let desiredHeading = atan2Decideg(dxMm: mdx, dzMm: mdz)
                                let deltaYaw = Clip.shortestYawDelta(from: next.headingDecideg, to: desiredHeading)
                                let limit = Clip.maxYawStep(dtMs: dt)
                                next.headingDecideg = Clip.normalizeYaw(next.headingDecideg + min(max(deltaYaw, -limit), limit))
                            }
                            next.xMm = slide.point.xMm
                            next.zMm = slide.point.zMm
                            if distanceXZMm(slide.point, dest) <= Spec.tapArrivalToleranceMm {
                                next.activeRouteWaypointIndex = currentIdx + 1
                                reachedDestination = next.activeRouteWaypointIndex == route.waypoints.count - 1
                                announcement = Map3DStationWalkAnnouncement(
                                    kind: reachedDestination ? .arrivedDestination : .guidedStep,
                                    storeyCode: activeZone.storeyCode,
                                    targetLabelKey: targetWp.labelKey,
                                    distanceM: movedDistance / 1_000,
                                    isPlatform: activeZone.isPlatform,
                                    isStepFree: route.isStepFree
                                )
                            }
                        }
                    } else {
                        reachedDestination = true
                    }
                }
            }
        }

        let camera = resolveCamera(
            state: next,
            zone: activeZone,
            blockers: layout.cameraBlockers,
            dtMs: dt,
            outdoorGroundHeightMm: command.outdoorGroundHeightMm,
            outdoorOverheadDeckBottomMm: command.outdoorOverheadDeckBottomMm,
            outdoorOverheadDeckTopMm: command.outdoorOverheadDeckTopMm
        )
        next.currentBoomMm = camera.resolvedBoomMm
        next.avatarOpacityPermille = camera.avatarOpacityPermille

        return Map3DStationWalkStepResult(
            state: next,
            camera: camera,
            movedDistanceMm: movedDistance,
            clampedToBoundary: clampedBoundary,
            blockedByObstacle: blockedObstacle,
            usedConnectorID: usedConnectorID,
            reachedDestination: reachedDestination,
            accessibilityEvent: announcement
        )
    }

    // MARK: - Trilingual VoiceOver / TalkBack prompts

    /// Localized human-readable place label for a guided-route waypoint key.
    public static func placeLabel(forKey key: String, language: Map3DStationWalkLanguage) -> String {
        switch (key, language) {
        case ("exit-1", .en): "Exit 1"
        case ("exit-1", .zhHant): "1 號出口"
        case ("exit-1", .ja): "1番出口"
        case ("exit-10", .en): "Exit 10"
        case ("exit-10", .zhHant): "10 號出口"
        case ("exit-10", .ja): "10番出口"
        case ("gate-1f", .en): "1F ticket gates"
        case ("gate-1f", .zhHant): "一樓驗票閘門"
        case ("gate-1f", .ja): "1階改札口"
        case ("gate-b2", .en): "B2 ticket gates"
        case ("gate-b2", .zhHant): "地下二樓驗票閘門"
        case ("gate-b2", .ja): "地下2階改札口"
        case ("concourse-1f", .en): "1F hall"
        case ("concourse-1f", .zhHant): "一樓大廳"
        case ("concourse-1f", .ja): "1階コンコース"
        case ("concourse-b2", .en): "B2 transfer concourse"
        case ("concourse-b2", .zhHant): "地下二樓轉乘層"
        case ("concourse-b2", .ja): "地下2階乗り換えコンコース"
        case ("stairs-b1-b2", .en): "B1–B2 stairs"
        case ("stairs-b1-b2", .zhHant): "地下一樓往地下二樓樓梯"
        case ("stairs-b1-b2", .ja): "地下1階〜2階階段"
        case ("escalator-1f-b2", .en): "1F–B2 escalator"
        case ("escalator-1f-b2", .zhHant): "一樓往地下二樓電扶梯"
        case ("escalator-1f-b2", .ja): "1階〜地下2階エスカレーター"
        case ("stairs-b2-b3", .en): "B2–B3 stairs"
        case ("stairs-b2-b3", .zhHant): "地下二樓往地下三樓樓梯"
        case ("stairs-b2-b3", .ja): "地下2階〜3階階段"
        case ("lift-gl-b2", .en): "street lift"
        case ("lift-gl-b2", .zhHant): "地面無障礙電梯"
        case ("lift-gl-b2", .ja): "地上連絡エレベーター"
        case ("lift-b2-b1", .en): "platform lift"
        case ("lift-b2-b1", .zhHant): "月台無障礙電梯"
        case ("lift-b2-b1", .ja): "ホーム連絡エレベーター"
        case ("platform-red", .en): "Red Line platform"
        case ("platform-red", .zhHant): "紅線月台"
        case ("platform-red", .ja): "レッドラインホーム"
        case ("platform-orange", .en): "Orange Line platform"
        case ("platform-orange", .zhHant): "橘線月台"
        case ("platform-orange", .ja): "オレンジラインホーム"
        default:
            switch language {
            case .en: "station concourse"
            case .zhHant: "車站通道"
            case .ja: "駅構内"
            }
        }
    }

    /// Trilingual control hint for an input mode.
    public static func inputModeHint(_ mode: Map3DStationWalkInputMode, language: Map3DStationWalkLanguage) -> String {
        switch (mode, language) {
        case (.tapToMove, .en): "Tap the floor to walk there, and drag to look around."
        case (.tapToMove, .zhHant): "點選地面即可步行前往，拖曳畫面可環視四周。"
        case (.tapToMove, .ja): "床をタップして移動し、ドラッグで周囲を見渡せます。"
        case (.dualStick, .en): "Use the left stick to walk and the right side to look around."
        case (.dualStick, .zhHant): "以左搖桿移動腳步，右側拖曳調整視線方向。"
        case (.dualStick, .ja): "左スティックで移動し、右側で視点を操作します。"
        case (.guidedRoute, .en): "Follows the station route automatically from stop to stop."
        case (.guidedRoute, .zhHant): "沿車站導覽動線自動步行，依序經過出口、閘門與月台。"
        case (.guidedRoute, .ja): "駅の案内ルートに沿って出口・改札・ホームを自動で歩きます。"
        }
    }

    /// Trilingual camera mode hint.
    public static func cameraModeHint(_ mode: Map3DStationWalkCameraMode, language: Map3DStationWalkLanguage) -> String {
        switch (mode, language) {
        case (.overShoulderMiniature, .en): "Over-the-shoulder miniature view."
        case (.overShoulderMiniature, .zhHant): "過肩微縮散步視角。"
        case (.overShoulderMiniature, .ja): "肩越しミニチュア視点。"
        case (.firstPerson1600Mm, .en): "First-person eye-level view."
        case (.firstPerson1600Mm, .zhHant): "第一人稱平視視角。"
        case (.firstPerson1600Mm, .ja): "一人称目線視点。"
        }
    }

    /// Trilingual accessibility announcement string for VoiceOver / TalkBack.
    public static func accessibilityText(
        _ event: Map3DStationWalkAnnouncement,
        language: Map3DStationWalkLanguage
    ) -> String {
        let storey = event.storeyCode
        switch event.kind {
        case .enteredStation:
            switch language {
            case .en: return "Entered station walk on level \(storey)."
            case .zhHant: return "已進入車站散步，目前位於 \(storey) 層。"
            case .ja: return "\(storey)階で駅構内ウォークを開始しました。"
            }
        case .movedOnStorey:
            switch language {
            case .en: return "Walked \(event.distanceM) m on level \(storey)."
            case .zhHant: return "於 \(storey) 層步行 \(event.distanceM) 公尺。"
            case .ja: return "\(storey)階を\(event.distanceM)メートル歩きました。"
            }
        case .clampedAtBoundary:
            if event.isPlatform {
                switch language {
                case .en: return "Stopped safely behind the platform yellow line on level \(storey)."
                case .zhHant: return "已於 \(storey) 層月台黃線內側安全停步。"
                case .ja: return "\(storey)階ホームの黄色い線の内側で安全に停止しました。"
                }
            }
            switch language {
            case .en: return "Reached the walkway boundary on level \(storey)."
            case .zhHant: return "已達 \(storey) 層通道邊界。"
            case .ja: return "\(storey)階の通路境界に達しました。"
            }
        case .changedStorey:
            if event.isStepFree {
                switch language {
                case .en: return "Took the step-free lift to level \(storey)."
                case .zhHant: return "已搭乘無障礙電梯抵達 \(storey) 層。"
                case .ja: return "エレベーターで\(storey)階へ移動しました。"
                }
            }
            switch language {
            case .en: return "Moved to level \(storey)."
            case .zhHant: return "已抵達 \(storey) 層。"
            case .ja: return "\(storey)階へ移動しました。"
            }
        case .guidedStep:
            let place = placeLabel(forKey: event.targetLabelKey, language: language)
            switch language {
            case .en: return "Arrived at \(place) on level \(storey)."
            case .zhHant: return "已到達 \(storey) 層\(place)。"
            case .ja: return "\(storey)階の\(place)に到着しました。"
            }
        case .arrivedDestination:
            switch language {
            case .en: return "Reached destination on level \(storey)."
            case .zhHant: return "已抵達 \(storey) 層目的地。"
            case .ja: return "\(storey)階の目的地に到着しました。"
            }
        case .cameraModeChanged:
            let mode: Map3DStationWalkCameraMode = event.targetLabelKey == Map3DStationWalkCameraMode.firstPerson1600Mm.rawValue
                ? .firstPerson1600Mm : .overShoulderMiniature
            return cameraModeHint(mode, language: language)
        }
    }

    // MARK: - FNV-1a 64-bit & 16 worked cases

    /// Standard 64-bit FNV-1a over UTF-8 bytes (`0xcbf29ce484222325`, prime `0x100000001b3`).
    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// Fixed-width 16-character lowercase hex formatting without Foundation formatting.
    public static func hex16(_ value: UInt64) -> String {
        let raw = String(value, radix: 16)
        if raw.count >= 16 { return raw }
        return String(repeating: "0", count: 16 - raw.count) + raw
    }

    private static func layout(for station: Map3DStationWalkCaseStation) -> Map3DStationWalkLayout {
        switch station {
        case .minquanWest:
            return Spec.minquanWestLayout
        case .outdoorIsland120x9:
            return generateOutdoorPlatformLayout(Spec.outdoorIsland120x9Spec) ?? Spec.minquanWestLayout
        case .outdoorElevated120x9:
            return generateOutdoorPlatformLayout(Spec.outdoorElevated120x9Spec) ?? Spec.minquanWestLayout
        }
    }

    /// Canonical single-line output for one worked case.
    public static func line(for item: Map3DStationWalkCase) -> String {
        switch item.input {
        case .outdoorPlatform(let spec, let tapXZMm):
            guard let zone = generateOutdoorPlatformZone(spec) else {
                return "\(item.id) outdoor id=\(spec.zoneID) valid=false"
            }
            let clamped = clampPointToZone(tapXZMm, in: zone)
            let verts = zone.polygonMm.map { "\($0.xMm),\($0.zMm)" }.joined(separator: ";")
            return "\(item.id) outdoor id=\(zone.id) valid=true setback=\(zone.yellowLineSetbackMm) "
                + "verts=\(verts) tap=\(clamped.point.xMm),\(clamped.point.zMm) clamped=\(clamped.clampedToBoundary)"

        case .walkStep(let station, let initialState, let command):
            let res = step(state: initialState, command: command, layout: layout(for: station))
            let s = res.state
            let c = res.camera
            let hit = c.nearestRayHitMm.map(String.init) ?? "-"
            let conn = res.usedConnectorID ?? "-"
            let ground = c.groundClearanceOutcome?.rawValue ?? "-"
            return "\(item.id) step storey=\(s.storeyCode) pos=\(s.xMm),\(s.yMm),\(s.zMm) "
                + "hdg=\(s.headingDecideg) pitch=\(s.pitchDecideg) moved=\(res.movedDistanceMm) "
                + "clamped=\(res.clampedToBoundary) blocked=\(res.blockedByObstacle) conn=\(conn) "
                + "reached=\(res.reachedDestination) fast=\(s.isFastWalking) "
                + "hit=\(hit) boom=\(c.resolvedBoomMm) pullIn=\(c.pullInTriggered) "
                + "eye=\(c.eyeMm.xMm),\(c.eyeMm.yMm),\(c.eyeMm.zMm) opacity=\(c.avatarOpacityPermille) ground=\(ground)"

        case .cameraPullbackAndRelease(let initialBoomMm, let blocker, let releaseDtMs):
            let baseState = Map3DStationWalkState(
                storeyCode: "PLAT",
                xMm: 0,
                yMm: 0,
                zMm: 0,
                headingDecideg: 0,
                pitchDecideg: 0,
                cameraMode: .overShoulderMiniature,
                shoulderSide: .right,
                boomPresetIndex: 2,
                currentBoomMm: initialBoomMm,
                avatarOpacityPermille: Spec.permilleScale,
                savedGameSpeedBeforeEntry: 1,
                activeInputMode: .tapToMove,
                tapDestination: nil,
                activeRouteID: nil,
                activeRouteWaypointIndex: 0,
                isFastWalking: false,
                reduceMotion: false
            )
            let blockedCam = resolveCamera(state: baseState, zone: nil, blockers: [blocker], dtMs: 16)
            var afterPullIn = baseState
            afterPullIn.currentBoomMm = blockedCam.resolvedBoomMm
            let releasedCam = resolveCamera(state: afterPullIn, zone: nil, blockers: [], dtMs: releaseDtMs)
            return "\(item.id) pullback hit=\(blockedCam.nearestRayHitMm ?? -1) target=\(blockedCam.targetBoomMm) "
                + "pullBoom=\(blockedCam.resolvedBoomMm) pullIn=\(blockedCam.pullInTriggered) "
                + "pullOpacity=\(blockedCam.avatarOpacityPermille) "
                + "releaseBoom=\(releasedCam.resolvedBoomMm) releasePullIn=\(releasedCam.pullInTriggered) "
                + "releaseOpacity=\(releasedCam.avatarOpacityPermille)"

        case .sessionLifecycleAndRoutes(let priorGameSpeed, let language):
            let entered = enterStation(
                layout: Spec.minquanWestLayout,
                storeyCode: "B1",
                startXZMm: Map3DWalkPointXZMm(xMm: -8_249, zMm: 43_007),
                headingDecideg: 0,
                cameraMode: .overShoulderMiniature,
                boomPresetIndex: 1,
                currentGameSpeed: priorGameSpeed,
                reduceMotion: false
            )
            let restored = exitStationRestoredGameSpeed(entered)
            let metrics = Spec.minquanWestLayout.guidedRoutes.map { route -> String in
                let m = routeMetrics(for: route)
                return "\(m.routeID):\(m.levelLengthMm)/\(m.climbLengthMm)/\(m.isStepFree)"
            }.joined(separator: ",")
            let prompt = accessibilityText(
                Map3DStationWalkAnnouncement(
                    kind: .clampedAtBoundary,
                    storeyCode: "B1",
                    targetLabelKey: "",
                    distanceM: 0,
                    isPlatform: true,
                    isStepFree: true
                ),
                language: language
            )
            return "\(item.id) session forced=\(Spec.forcedWalkGameSpeedMultiplier) saved=\(entered.savedGameSpeedBeforeEntry ?? -1) "
                + "restored=\(restored) routes=\(metrics) prompt=\(prompt)"
        }
    }

    /// Canonical lines for all 16 worked cases in order.
    public static func allLines() -> [String] {
        Spec.cases.map(line(for:))
    }

    /// FNV-1a 64-bit digest over all 16 worked-case lines joined by "\n".
    public static func computedCasesDigestFNV1a64() -> UInt64 {
        fnv1a64(allLines().joined(separator: "\n"))
    }

    /// Mismatches between expected and computed worked cases plus digest pin; empty when all agree.
    public static func mismatches() -> [String] {
        var found: [String] = []
        for item in Spec.cases {
            let computed = line(for: item)
            if computed != item.expectedLine {
                found.append("\(item.expectedLine) / \(computed)")
            }
        }
        let digest = computedCasesDigestFNV1a64()
        if digest != Spec.standardCasesDigestFNV1a64 {
            found.append("digest \(hex16(Spec.standardCasesDigestFNV1a64)) / \(hex16(digest))")
        }
        return found
    }

    // MARK: - Swift-only DisplayLanguage & Map3DFollow.Pose.Rig adapters

    /// Maps `DisplayLanguage` to `Map3DStationWalkLanguage`.
    public static func language(from displayLanguage: DisplayLanguage) -> Map3DStationWalkLanguage {
        switch displayLanguage {
        case .english: .en
        case .traditionalChinese: .zhHant
        case .japanese: .ja
        }
    }

    /// Converts a pure-integer camera result to `Map3DFollow.Pose.Rig` in scene
    /// metres and radians, allowing outdoor platform walks to plug directly into
    /// `Map3DFollow` without changing `GameCore`, saves, or Metal shaders.
    public static func toFollowRig(
        camera: Map3DStationWalkCameraResult,
        origin: Map3DPoint = .zero
    ) -> Map3DFollow.Pose.Rig {
        let metre: Float = 1_000
        let decidegToRad: Float = .pi / 1_800
        let anchor = origin + Map3DPoint(
            Float(camera.anchorMm.xMm) / metre,
            Float(camera.anchorMm.yMm) / metre,
            Float(camera.anchorMm.zMm) / metre
        )
        let offset = Map3DPoint(
            Float(camera.eyeMm.xMm - camera.anchorMm.xMm) / metre,
            Float(camera.eyeMm.yMm - camera.anchorMm.yMm) / metre,
            Float(camera.eyeMm.zMm - camera.anchorMm.zMm) / metre
        )
        return Map3DFollow.Pose.Rig(
            anchor: anchor,
            offset: offset,
            heading: Float(camera.headingDecideg) * decidegToRad,
            lookDown: Float(camera.pitchDecideg) * decidegToRad,
            lens: Float(Spec.cameraLensDecideg) * decidegToRad,
            zooms: false
        )
    }
}
