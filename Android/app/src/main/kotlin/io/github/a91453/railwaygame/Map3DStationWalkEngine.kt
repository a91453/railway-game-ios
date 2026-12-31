package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DCameraFollowClippingEngine as Clip
import io.github.a91453.railwaygame.Map3DStationWalkRegistry as Spec

/*
 * Decision 2071: Android 1:1 deterministic counterpart of
 * Sources/GamePresentation/Map3DStationWalkEngine.swift.
 *
 * Every function is pure 64-bit integer arithmetic (`Long`) with zero
 * floating-point types or literals and zero Android/Filament dependencies.
 * Division truncates toward zero, matching Swift `/`. Every rule, polygon
 * clamp, 5-ray anti-clipping pullback, asymmetric damping step, avatar
 * opacity fade, trilingual announcement, 16 worked cases, and FNV-1a 64-bit
 * digest matches Swift byte for byte.
 */

/** Output of clamping a floor coordinate into a walkable zone. */
internal data class Map3DWalkClampResult(
    val point: Map3DWalkPointXZMm,
    val clampedToBoundary: Boolean,
    val blockedByObstacle: Boolean,
)

/** Output of the 5-ray anti-clipping camera solver. */
internal data class Map3DStationWalkCameraResult(
    val anchorMm: Map3DWalkPoint3DMm,
    val eyeMm: Map3DWalkPoint3DMm,
    val headingDecideg: Long,
    val pitchDecideg: Long,
    val desiredBoomMm: Long,
    val nearestRayHitMm: Long?,
    val targetBoomMm: Long,
    val resolvedBoomMm: Long,
    val pullInTriggered: Boolean,
    val groundClearanceOutcome: Map3DCameraGroundOutcome?,
    val avatarOpacityPermille: Long,
)

/** Output of one deterministic frame step of the station walk engine. */
internal data class Map3DStationWalkStepResult(
    val state: Map3DStationWalkState,
    val camera: Map3DStationWalkCameraResult,
    val movedDistanceMm: Long,
    val clampedToBoundary: Boolean,
    val blockedByObstacle: Boolean,
    val usedConnectorID: String?,
    val reachedDestination: Boolean,
    val accessibilityEvent: Map3DStationWalkAnnouncement?,
)

/** Pure-integer measured horizontal and vertical length of a guided route. */
internal data class Map3DWalkRouteMetrics(
    val routeID: String,
    val levelLengthMm: Long,
    val climbLengthMm: Long,
    val isStepFree: Boolean,
)

/** Decision 2071's pure-integer engine. */
internal object Map3DStationWalkEngine {
    // Pure integer math

    /** Exact floor integer square root for any non-negative 64-bit integer. */
    fun isqrt(value: Long): Long {
        if (value <= 0L) return 0L
        var rem = value.toULong()
        var bit = 1uL shl 62
        while (bit > rem) bit = bit shr 2
        var result = 0uL
        while (bit != 0uL) {
            if (rem >= result + bit) {
                rem -= result + bit
                result = (result shr 1) + bit
            } else {
                result = result shr 1
            }
            bit = bit shr 2
        }
        return result.toLong()
    }

    /** Euclidean distance between two XZ points in millimetres (floor integer). */
    fun distanceXZMm(a: Map3DWalkPointXZMm, b: Map3DWalkPointXZMm): Long {
        var dx = abs(a.xMm - b.xMm)
        var dz = abs(a.zMm - b.zMm)
        var shift = 0
        while (max(dx, dz) > 1_000_000_000L) {
            dx = dx shr 1
            dz = dz shr 1
            shift += 1
        }
        return isqrt(dx * dx + dz * dz) shl shift
    }

    /** Integer sine scaled by [Spec.TRIG_SCALE] (10,000) for any angle in decidegrees. */
    fun sinScaled(decideg: Long): Long {
        val angle = Clip.normalizeYaw(decideg)
        val sign: Long
        val q: Long
        when {
            angle <= 900L -> {
                sign = 1L
                q = angle
            }
            angle <= 1_800L -> {
                sign = 1L
                q = 1_800L - angle
            }
            angle <= 2_700L -> {
                sign = -1L
                q = angle - 1_800L
            }
            else -> {
                sign = -1L
                q = 3_600L - angle
            }
        }
        val deg = (q / 10L).toInt()
        val rem = q % 10L
        val low = Spec.SIN_QUARTER_TABLE[deg]
        val high = if (deg < 90) Spec.SIN_QUARTER_TABLE[deg + 1] else low
        val mag = low + (high - low) * rem / 10L
        return sign * mag
    }

    /** Integer cosine scaled by [Spec.TRIG_SCALE] (10,000) for any angle in decidegrees. */
    fun cosScaled(decideg: Long): Long = sinScaled(decideg + 900L)

    /** Heading in 0 until 3600 decidegrees clockwise from north `(0, -1)`. */
    fun atan2Decideg(dxMm: Long, dzMm: Long): Long {
        if (dxMm == 0L && dzMm == 0L) return 0L
        var ax = abs(dxMm)
        var az = abs(dzMm)
        while (max(ax, az) > 100_000_000L) {
            ax = ax shr 1
            az = az shr 1
        }
        var lo = 0L
        var hi = 900L
        while (lo < hi) {
            val mid = (lo + hi + 1L) / 2L
            if (sinScaled(mid) * az <= cosScaled(mid) * ax) {
                lo = mid
            } else {
                hi = mid - 1L
            }
        }
        var q = lo
        if (q < 900L) {
            val errLow = abs(sinScaled(q) * az - cosScaled(q) * ax)
            val errHigh = abs(sinScaled(q + 1L) * az - cosScaled(q + 1L) * ax)
            if (errHigh < errLow) q += 1L
        }
        val raw = when {
            dxMm >= 0L && dzMm <= 0L -> q
            dxMm >= 0L && dzMm > 0L -> 1_800L - q
            dxMm < 0L && dzMm > 0L -> 1_800L + q
            else -> 3_600L - q
        }
        return Clip.normalizeYaw(raw)
    }

    private fun divFloor(a: Long, b: Long): Long {
        val q = a / b
        val r = a % b
        return if (r < 0L) q - 1L else q
    }

    private fun divCeil(a: Long, b: Long): Long {
        val q = a / b
        val r = a % b
        return if (r > 0L) q + 1L else q
    }

    // Outdoor platform generation

    /**
     * Auto-generates an outdoor rectangular walkable zone from platform dimensions,
     * enforcing [Spec.YELLOW_LINE_SETBACK_MM] (800 mm) on every track side and
     * [Spec.WALL_PADDING_MM] (300 mm) on walls and ends. Returns `null` when too narrow.
     */
    fun generateOutdoorPlatformZone(spec: Map3DOutdoorPlatformSpec): Map3DWalkableZone? {
        val leftSetback = if (spec.isIslandPlatform) Spec.YELLOW_LINE_SETBACK_MM else Spec.WALL_PADDING_MM
        val rightSetback = Spec.YELLOW_LINE_SETBACK_MM
        val usableWidth = spec.widthMm - leftSetback - rightSetback
        val usableLength = spec.lengthMm - 2L * Spec.WALL_PADDING_MM
        if (usableWidth < Spec.MIN_OUTDOOR_WALK_WIDTH_MM ||
            usableLength < Spec.MIN_OUTDOOR_WALK_WIDTH_MM ||
            spec.clearanceHeightMm <= Spec.FIRST_PERSON_EYE_HEIGHT_MM
        ) {
            return null
        }

        val minLocalX = -(spec.widthMm / 2L) + leftSetback
        val maxLocalX = (spec.widthMm - spec.widthMm / 2L) - rightSetback
        val minLocalZ = -(spec.lengthMm / 2L) + Spec.WALL_PADDING_MM
        val maxLocalZ = (spec.lengthMm - spec.lengthMm / 2L) - Spec.WALL_PADDING_MM

        val heading = Clip.normalizeYaw(spec.headingDecideg)
        val fwdX = sinScaled(heading)
        val fwdZ = -cosScaled(heading)
        val rightX = cosScaled(heading)
        val rightZ = sinScaled(heading)

        val localCorners = listOf(
            minLocalX to minLocalZ,
            maxLocalX to minLocalZ,
            maxLocalX to maxLocalZ,
            minLocalX to maxLocalZ,
        )
        val polygon = localCorners.map { (lx, lz) ->
            val wx = spec.centerXMm + (lx * rightX - lz * fwdX) / Spec.TRIG_SCALE
            val wz = spec.centerZMm + (lx * rightZ - lz * fwdZ) / Spec.TRIG_SCALE
            Map3DWalkPointXZMm(wx, wz)
        }
        return Map3DWalkableZone(
            id = spec.zoneID,
            storeyCode = "PLAT",
            floorYMm = spec.floorYMm,
            ceilingYMm = spec.floorYMm + spec.clearanceHeightMm,
            polygonMm = polygon,
            obstaclesMm = emptyList(),
            isPlatform = true,
            yellowLineSetbackMm = Spec.YELLOW_LINE_SETBACK_MM,
        )
    }

    /** Wraps a generated outdoor platform zone into a single-storey layout. */
    fun generateOutdoorPlatformLayout(spec: Map3DOutdoorPlatformSpec): Map3DStationWalkLayout? {
        val zone = generateOutdoorPlatformZone(spec) ?: return null
        return Map3DStationWalkLayout(
            stationID = spec.zoneID,
            zones = listOf(zone),
            connectors = emptyList(),
            cameraBlockers = emptyList(),
            guidedRoutes = emptyList(),
        )
    }

    // Polygon containment & Slide-Clamp (zero-physics)

    /** Exact integer point-in-polygon check (inclusive of edges, supports convex and concave). */
    fun isPointInPolygon(point: Map3DWalkPointXZMm, polygon: List<Map3DWalkPointXZMm>): Boolean {
        val count = polygon.size
        if (count < 3) return false

        var minX = polygon[0].xMm
        var maxX = minX
        var minZ = polygon[0].zMm
        var maxZ = minZ
        for (i in 1 until count) {
            val v = polygon[i]
            if (v.xMm < minX) minX = v.xMm
            if (v.xMm > maxX) maxX = v.xMm
            if (v.zMm < minZ) minZ = v.zMm
            if (v.zMm > maxZ) maxZ = v.zMm
        }
        val px = point.xMm
        val pz = point.zMm
        if (px < minX || px > maxX || pz < minZ || pz > maxZ) return false

        var inside = false
        for (i in 0 until count) {
            val a = polygon[i]
            val b = polygon[(i + 1) % count]
            val ax = a.xMm
            val az = a.zMm
            val bx = b.xMm
            val bz = b.zMm

            val cross = (pz - az) * (bx - ax) - (px - ax) * (bz - az)
            if (cross == 0L && px >= min(ax, bx) && px <= max(ax, bx) && pz >= min(az, bz) && pz <= max(az, bz)) {
                return true
            }

            if ((az > pz) != (bz > pz)) {
                val lhs = (px - ax) * (bz - az)
                val rhs = (pz - az) * (bx - ax)
                if ((bz > az && lhs < rhs) || (bz < az && lhs > rhs)) {
                    inside = !inside
                }
            }
        }
        return inside
    }

    /** Whether a floor point lies inside a 2D obstacle box (inclusive). */
    fun isPointInsideObstacle(point: Map3DWalkPointXZMm, box: Map3DWalkBoxXZMm): Boolean =
        point.xMm in box.minXMm..box.maxXMm && point.zMm in box.minZMm..box.maxZMm

    /** Whether a floor point is strictly valid inside a walkable zone and clear of every obstacle. */
    fun isWalkable(point: Map3DWalkPointXZMm, zone: Map3DWalkableZone): Boolean {
        if (!isPointInPolygon(point, zone.polygonMm)) return false
        for (box in zone.obstaclesMm) {
            if (isPointInsideObstacle(point, box)) return false
        }
        return true
    }

    /** Deterministic fallback point guaranteed walkable inside [zone]. */
    fun zoneSafeAnchor(zone: Map3DWalkableZone): Map3DWalkPointXZMm {
        val poly = zone.polygonMm
        val count = poly.size
        if (count < 3) return poly.firstOrNull() ?: Map3DWalkPointXZMm(0L, 0L)
        var sumX = 0L
        var sumZ = 0L
        for (v in poly) {
            sumX += v.xMm
            sumZ += v.zMm
        }
        val centroid = Map3DWalkPointXZMm(sumX / count.toLong(), sumZ / count.toLong())
        if (isWalkable(centroid, zone)) return centroid
        for (i in 0 until count) {
            val a = poly[i]
            val b = poly[(i + 1) % count]
            val c = poly[(i + 2) % count]
            val tri = Map3DWalkPointXZMm((a.xMm + b.xMm + c.xMm) / 3L, (a.zMm + b.zMm + c.zMm) / 3L)
            if (isWalkable(tri, zone)) return tri
        }
        for (v in poly) {
            if (isWalkable(v, zone)) return v
        }
        return poly[0]
    }

    private fun nearestPointOnSegment(
        point: Map3DWalkPointXZMm,
        a: Map3DWalkPointXZMm,
        b: Map3DWalkPointXZMm,
    ): Map3DWalkPointXZMm {
        val vx = b.xMm - a.xMm
        val vz = b.zMm - a.zMm
        if (vx == 0L) {
            return Map3DWalkPointXZMm(a.xMm, min(max(point.zMm, min(a.zMm, b.zMm)), max(a.zMm, b.zMm)))
        }
        if (vz == 0L) {
            return Map3DWalkPointXZMm(min(max(point.xMm, min(a.xMm, b.xMm)), max(a.xMm, b.xMm)), a.zMm)
        }
        var lenSq = vx * vx + vz * vz
        var dot = (point.xMm - a.xMm) * vx + (point.zMm - a.zMm) * vz
        if (dot <= 0L) return a
        if (dot >= lenSq) return b
        while (lenSq > 1_000_000_000L) {
            dot = dot shr 2
            lenSq = lenSq shr 2
        }
        val micro = dot * 1_000_000L / max(lenSq, 1L)
        return Map3DWalkPointXZMm(
            xMm = a.xMm + vx * micro / 1_000_000L,
            zMm = a.zMm + vz * micro / 1_000_000L,
        )
    }

    private fun distSqSafe(a: Map3DWalkPointXZMm, b: Map3DWalkPointXZMm): Long {
        var dx = abs(a.xMm - b.xMm)
        var dz = abs(a.zMm - b.zMm)
        while (max(dx, dz) > 1_000_000_000L) {
            dx = dx shr 1
            dz = dz shr 1
        }
        return dx * dx + dz * dz
    }

    private fun nudgedInsidePolygon(
        projected: Map3DWalkPointXZMm,
        reference: Map3DWalkPointXZMm,
        polygon: List<Map3DWalkPointXZMm>,
    ): Map3DWalkPointXZMm? {
        if (isPointInPolygon(projected, polygon)) return projected
        var best: Map3DWalkPointXZMm? = null
        var bestDist = Long.MAX_VALUE
        for (radius in 1L..2L) {
            for (dz in -radius..radius) {
                for (dx in -radius..radius) {
                    if (abs(dx) != radius && abs(dz) != radius) continue
                    val cand = Map3DWalkPointXZMm(projected.xMm + dx, projected.zMm + dz)
                    if (isPointInPolygon(cand, polygon)) {
                        val d = distSqSafe(cand, reference)
                        if (d < bestDist) {
                            bestDist = d
                            best = cand
                        }
                    }
                }
            }
            if (best != null) return best
        }
        return null
    }

    private fun pushOutOfObstacles(start: Map3DWalkPointXZMm, zone: Map3DWalkableZone): Pair<Map3DWalkPointXZMm, Boolean> {
        var current = start
        var blocked = false
        val limit = zone.obstaclesMm.size + 1
        repeat(limit) {
            var hitBox: Map3DWalkBoxXZMm? = null
            for (box in zone.obstaclesMm) {
                if (isPointInsideObstacle(current, box)) {
                    hitBox = box
                    break
                }
            }
            val box = hitBox ?: return current to blocked
            blocked = true
            val candidates = listOf(
                Map3DWalkPointXZMm(box.minXMm - 1L, current.zMm),
                Map3DWalkPointXZMm(box.maxXMm + 1L, current.zMm),
                Map3DWalkPointXZMm(current.xMm, box.minZMm - 1L),
                Map3DWalkPointXZMm(current.xMm, box.maxZMm + 1L),
                Map3DWalkPointXZMm(box.minXMm - 1L, box.minZMm - 1L),
                Map3DWalkPointXZMm(box.maxXMm + 1L, box.minZMm - 1L),
                Map3DWalkPointXZMm(box.minXMm - 1L, box.maxZMm + 1L),
                Map3DWalkPointXZMm(box.maxXMm + 1L, box.maxZMm + 1L),
            )
            var best: Map3DWalkPointXZMm? = null
            var bestDist = Long.MAX_VALUE
            for (cand in candidates) {
                if (isWalkable(cand, zone)) {
                    val d = distSqSafe(cand, current)
                    if (d < bestDist) {
                        bestDist = d
                        best = cand
                    }
                }
            }
            if (best != null) {
                current = best
            } else {
                return zoneSafeAnchor(zone) to true
            }
        }
        return if (isWalkable(current, zone)) current to blocked else zoneSafeAnchor(zone) to true
    }

    /** Clamps any arbitrary floor coordinate into [zone], guaranteeing `isWalkable(result.point, zone) == true`. */
    fun clampPointToZone(point: Map3DWalkPointXZMm, zone: Map3DWalkableZone): Map3DWalkClampResult {
        if (isWalkable(point, zone)) {
            return Map3DWalkClampResult(point, clampedToBoundary = false, blockedByObstacle = false)
        }
        val poly = zone.polygonMm
        if (poly.size < 3) {
            return Map3DWalkClampResult(zoneSafeAnchor(zone), clampedToBoundary = true, blockedByObstacle = false)
        }

        var minX = poly[0].xMm
        var maxX = minX
        var minZ = poly[0].zMm
        var maxZ = minZ
        for (i in 1 until poly.size) {
            minX = min(minX, poly[i].xMm)
            maxX = max(maxX, poly[i].xMm)
            minZ = min(minZ, poly[i].zMm)
            maxZ = max(maxZ, poly[i].zMm)
        }
        val margin = 10_000_000L
        val bounded = Map3DWalkPointXZMm(
            xMm = min(max(point.xMm, minX - margin), maxX + margin),
            zMm = min(max(point.zMm, minZ - margin), maxZ + margin),
        )

        var clampedBoundary = false
        var insidePoly = bounded
        if (!isPointInPolygon(bounded, poly)) {
            clampedBoundary = true
            var bestPoint: Map3DWalkPointXZMm? = null
            var bestDist = Long.MAX_VALUE
            for (i in poly.indices) {
                val proj = nearestPointOnSegment(bounded, poly[i], poly[(i + 1) % poly.size])
                val valid = nudgedInsidePolygon(proj, bounded, poly) ?: poly[i]
                val d = distSqSafe(valid, bounded)
                if (d < bestDist) {
                    bestDist = d
                    bestPoint = valid
                }
            }
            insidePoly = bestPoint ?: zoneSafeAnchor(zone)
        }

        val (pushedPoint, pushedBlocked) = pushOutOfObstacles(insidePoly, zone)
        val finalPoint = if (isWalkable(pushedPoint, zone)) pushedPoint else zoneSafeAnchor(zone)
        return Map3DWalkClampResult(finalPoint, clampedBoundary, pushedBlocked)
    }

    private fun orientationSign(a: Map3DWalkPointXZMm, b: Map3DWalkPointXZMm, c: Map3DWalkPointXZMm): Long {
        val cross = (b.xMm - a.xMm) * (c.zMm - a.zMm) - (b.zMm - a.zMm) * (c.xMm - a.xMm)
        return when {
            cross > 0L -> 1L
            cross < 0L -> -1L
            else -> 0L
        }
    }

    private fun segmentsProperlyCross(
        a: Map3DWalkPointXZMm,
        b: Map3DWalkPointXZMm,
        c: Map3DWalkPointXZMm,
        d: Map3DWalkPointXZMm,
    ): Boolean {
        val o1 = orientationSign(a, b, c)
        val o2 = orientationSign(a, b, d)
        val o3 = orientationSign(c, d, a)
        val o4 = orientationSign(c, d, b)
        return o1 * o2 < 0L && o3 * o4 < 0L
    }

    private fun segmentIntersectsBox2D(a: Map3DWalkPointXZMm, b: Map3DWalkPointXZMm, box: Map3DWalkBoxXZMm): Boolean {
        if (max(a.xMm, b.xMm) < box.minXMm || min(a.xMm, b.xMm) > box.maxXMm) return false
        if (max(a.zMm, b.zMm) < box.minZMm || min(a.zMm, b.zMm) > box.maxZMm) return false
        val scale = 1_000_000L
        var tEnter = 0L
        var tExit = scale
        val dx = b.xMm - a.xMm
        val dz = b.zMm - a.zMm
        for (axis in 0..1) {
            val origin = if (axis == 0) a.xMm else a.zMm
            val delta = if (axis == 0) dx else dz
            val bMin = if (axis == 0) box.minXMm else box.minZMm
            val bMax = if (axis == 0) box.maxXMm else box.maxZMm
            when {
                delta == 0L -> if (origin < bMin || origin > bMax) return false
                delta > 0L -> {
                    val t0 = divFloor((bMin - origin) * scale, delta)
                    val t1 = divCeil((bMax - origin) * scale, delta)
                    if (t0 > tEnter) tEnter = t0
                    if (t1 < tExit) tExit = t1
                }
                else -> {
                    val neg = -delta
                    val t0 = divFloor((origin - bMax) * scale, neg)
                    val t1 = divCeil((origin - bMin) * scale, neg)
                    if (t0 > tEnter) tEnter = t0
                    if (t1 < tExit) tExit = t1
                }
            }
            if (tEnter > tExit) return false
        }
        return tEnter <= scale && tExit >= 0L
    }

    /** Whether the straight segment [start] -> [end] stays entirely inside [zone]. */
    fun segmentStaysWalkable(start: Map3DWalkPointXZMm, end: Map3DWalkPointXZMm, zone: Map3DWalkableZone): Boolean {
        if (!isWalkable(end, zone)) return false
        for (box in zone.obstaclesMm) {
            if (segmentIntersectsBox2D(start, end, box)) return false
        }
        val poly = zone.polygonMm
        val count = poly.size
        for (i in 0 until count) {
            if (segmentsProperlyCross(start, end, poly[i], poly[(i + 1) % count])) return false
        }
        val mid = Map3DWalkPointXZMm((start.xMm + end.xMm) / 2L, (start.zMm + end.zMm) / 2L)
        if (!isWalkable(mid, zone)) return false
        val q1 = Map3DWalkPointXZMm((start.xMm * 3L + end.xMm) / 4L, (start.zMm * 3L + end.zMm) / 4L)
        val q3 = Map3DWalkPointXZMm((start.xMm + end.xMm * 3L) / 4L, (start.zMm + end.zMm * 3L) / 4L)
        return isWalkable(q1, zone) && isWalkable(q3, zone)
    }

    private fun advanceSafely(
        start: Map3DWalkPointXZMm,
        target: Map3DWalkPointXZMm,
        zone: Map3DWalkableZone,
    ): Map3DWalkPointXZMm {
        if (segmentStaysWalkable(start, target, zone)) return target
        var lo = 0L
        var hi = 1_024L
        var best = start
        while (lo < hi) {
            val mid = (lo + hi + 1L) / 2L
            val cand = Map3DWalkPointXZMm(
                xMm = start.xMm + (target.xMm - start.xMm) * mid / 1_024L,
                zMm = start.zMm + (target.zMm - start.zMm) * mid / 1_024L,
            )
            if (segmentStaysWalkable(start, cand, zone)) {
                lo = mid
                best = cand
            } else {
                hi = mid - 1L
            }
        }
        return best
    }

    /** Moves from [start] toward [desired] with deterministic Slide-Clamp along walls and obstacles. */
    fun resolveSlideMove(start: Map3DWalkPointXZMm, desired: Map3DWalkPointXZMm, zone: Map3DWalkableZone): Map3DWalkClampResult {
        val safeStart = if (isWalkable(start, zone)) start else clampPointToZone(start, zone).point
        if (segmentStaysWalkable(safeStart, desired, zone)) {
            return Map3DWalkClampResult(desired, clampedToBoundary = false, blockedByObstacle = false)
        }

        val hit = advanceSafely(safeStart, desired, zone)
        var hitObstacle = false
        for (box in zone.obstaclesMm) {
            if (isPointInsideObstacle(desired, box) || segmentIntersectsBox2D(safeStart, desired, box)) {
                hitObstacle = true
                break
            }
        }
        val hitBoundary = !isPointInPolygon(desired, zone.polygonMm) || !hitObstacle

        val remX = desired.xMm - hit.xMm
        val remZ = desired.zMm - hit.zMm
        var slid = hit

        if (hitObstacle) {
            val slideX = advanceSafely(hit, Map3DWalkPointXZMm(hit.xMm + remX, hit.zMm), zone)
            val slideZ = advanceSafely(hit, Map3DWalkPointXZMm(hit.xMm, hit.zMm + remZ), zone)
            slid = if (distSqSafe(slideX, hit) >= distSqSafe(slideZ, hit)) slideX else slideZ
        } else if (zone.polygonMm.size >= 3) {
            val poly = zone.polygonMm
            var nearestEdgeIndex = 0
            var bestEdgeDist = Long.MAX_VALUE
            for (i in poly.indices) {
                val proj = nearestPointOnSegment(desired, poly[i], poly[(i + 1) % poly.size])
                val d = distSqSafe(proj, desired)
                if (d < bestEdgeDist) {
                    bestEdgeDist = d
                    nearestEdgeIndex = i
                }
            }
            val ea = poly[nearestEdgeIndex]
            val eb = poly[(nearestEdgeIndex + 1) % poly.size]
            val ex = eb.xMm - ea.xMm
            val ez = eb.zMm - ea.zMm
            var lenSq = ex * ex + ez * ez
            if (lenSq > 0L) {
                var dot = remX * ex + remZ * ez
                while (lenSq > 1_000_000_000L) {
                    dot = dot shr 2
                    lenSq = lenSq shr 2
                }
                val micro = dot * 1_000_000L / max(lenSq, 1L)
                val slideTarget = Map3DWalkPointXZMm(
                    xMm = hit.xMm + ex * micro / 1_000_000L,
                    zMm = hit.zMm + ez * micro / 1_000_000L,
                )
                val directSlide = advanceSafely(hit, slideTarget, zone)
                if (directSlide != hit) {
                    slid = directSlide
                } else {
                    val clampedSlide = clampPointToZone(slideTarget, zone).point
                    if (segmentStaysWalkable(hit, clampedSlide, zone)) {
                        slid = clampedSlide
                    }
                }
            }
        }

        val finalPoint = if (isWalkable(slid, zone)) slid else hit
        return Map3DWalkClampResult(finalPoint, hitBoundary, hitObstacle)
    }

    // 5-ray anti-clipping camera & asymmetric damping

    /** Linear avatar opacity fade between 900 mm (1000 permille) and 550 mm (0 permille). */
    fun avatarOpacityPermille(boomMm: Long, cameraMode: Map3DStationWalkCameraMode): Long {
        if (cameraMode == Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM) return 0L
        if (boomMm >= Spec.AVATAR_FADE_START_MM) return Spec.PERMILLE_SCALE
        if (boomMm <= Spec.AVATAR_FADE_ZERO_MM) return 0L
        return (boomMm - Spec.AVATAR_FADE_ZERO_MM) * Spec.PERMILLE_SCALE / (Spec.AVATAR_FADE_START_MM - Spec.AVATAR_FADE_ZERO_MM)
    }

    /** Desired over-shoulder boom for a preset index (clamped to 0..2), or 0 in first-person mode. */
    fun desiredBoomMm(cameraMode: Map3DStationWalkCameraMode, boomPresetIndex: Long): Long {
        if (cameraMode != Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE) return 0L
        val idx = min(max(boomPresetIndex, 0L), (Spec.OVER_SHOULDER_BOOM_PRESETS_MM.size - 1).toLong()).toInt()
        return Spec.OVER_SHOULDER_BOOM_PRESETS_MM[idx]
    }

    /** Exact integer ray-vs-AABB hit distance in millimetres along a ray of length [maxDistanceMm]. */
    fun rayHitBoxDistanceMm(
        origin: Map3DWalkPoint3DMm,
        delta: Map3DWalkPoint3DMm,
        maxDistanceMm: Long,
        box: Map3DWalkBox3DMm,
    ): Long? {
        if (maxDistanceMm <= 0L) return null
        val bound = 10_000_000L
        if (origin.xMm < box.minXMm - bound || origin.xMm > box.maxXMm + bound) return null
        if (origin.yMm < box.minYMm - bound || origin.yMm > box.maxYMm + bound) return null
        if (origin.zMm < box.minZMm - bound || origin.zMm > box.maxZMm + bound) return null

        val scale = 1_000_000L
        var tEnter = 0L
        var tExit = scale
        for (axis in 0..2) {
            val o = when (axis) {
                0 -> origin.xMm
                1 -> origin.yMm
                else -> origin.zMm
            }
            val d = when (axis) {
                0 -> delta.xMm
                1 -> delta.yMm
                else -> delta.zMm
            }
            val bMin = when (axis) {
                0 -> box.minXMm
                1 -> box.minYMm
                else -> box.minZMm
            }
            val bMax = when (axis) {
                0 -> box.maxXMm
                1 -> box.maxYMm
                else -> box.maxZMm
            }
            when {
                d == 0L -> if (o < bMin || o > bMax) return null
                d > 0L -> {
                    val t0 = divFloor((bMin - o) * scale, d)
                    val t1 = divCeil((bMax - o) * scale, d)
                    if (t0 > tEnter) tEnter = t0
                    if (t1 < tExit) tExit = t1
                }
                else -> {
                    val neg = -d
                    val t0 = divFloor((o - bMax) * scale, neg)
                    val t1 = divCeil((o - bMin) * scale, neg)
                    if (t0 > tEnter) tEnter = t0
                    if (t1 < tExit) tExit = t1
                }
            }
            if (tEnter > tExit) return null
        }
        if (tEnter > scale || tExit < 0L) return null
        val clampedEnter = max(0L, tEnter)
        return (clampedEnter * maxDistanceMm + scale / 2L) / scale
    }

    private fun rayHitSlabDistanceMm(
        originY: Long,
        deltaY: Long,
        maxDistanceMm: Long,
        floorYMm: Long,
        ceilingYMm: Long,
    ): Long? {
        if (maxDistanceMm <= 0L || deltaY == 0L) return null
        return if (deltaY > 0L) {
            when {
                originY >= ceilingYMm -> 0L
                originY + deltaY >= ceilingYMm -> (ceilingYMm - originY) * maxDistanceMm / deltaY
                else -> null
            }
        } else {
            val neg = -deltaY
            when {
                originY <= floorYMm -> 0L
                originY + deltaY <= floorYMm -> (originY - floorYMm) * maxDistanceMm / neg
                else -> null
            }
        }
    }

    /** Asymmetric boom damping: instant 1000 permille pull-in, smooth release via [Clip]. */
    fun stepBoomAsymmetric(currentBoomMm: Long, targetBoomMm: Long, dtMs: Long): Pair<Long, Boolean> {
        if (targetBoomMm < currentBoomMm) {
            val step = Clip.dampedStep(targetBoomMm - currentBoomMm, Spec.BOOM_PULL_IN_ALPHA_PERMILLE)
            return max(targetBoomMm, currentBoomMm + step) to true
        }
        if (targetBoomMm > currentBoomMm) {
            val alpha = Clip.alphaPermille(dtMs, Spec.BOOM_RELEASE_GAIN_PERMILLE)
            val step = Clip.dampedStep(targetBoomMm - currentBoomMm, alpha)
            return min(targetBoomMm, currentBoomMm + step) to false
        }
        return currentBoomMm to false
    }

    /** Solves the 5-ray anti-clipping camera, asymmetric boom damping, avatar fade, and outdoor ground guard. */
    fun resolveCamera(
        state: Map3DStationWalkState,
        zone: Map3DWalkableZone?,
        blockers: List<Map3DWalkBox3DMm>,
        dtMs: Long,
        outdoorGroundHeightMm: Long? = null,
        outdoorOverheadDeckBottomMm: Long? = null,
        outdoorOverheadDeckTopMm: Long? = null,
    ): Map3DStationWalkCameraResult {
        val heading = Clip.normalizeYaw(state.headingDecideg)
        val pitch = min(max(state.pitchDecideg, Spec.PITCH_MIN_DECIDEG), Spec.PITCH_MAX_DECIDEG)
        val clampedDt = Clip.clampDt(dtMs)

        if (state.cameraMode == Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM) {
            val anchor = Map3DWalkPoint3DMm(state.xMm, state.yMm + Spec.FIRST_PERSON_EYE_HEIGHT_MM, state.zMm)
            var eyeY = anchor.yMm
            var groundOutcome: Map3DCameraGroundOutcome? = null
            if (outdoorGroundHeightMm != null) {
                val res = Clip.resolveGround(
                    Map3DCameraGroundInput(
                        mode = Map3DCameraFollowMode.FREE_ORBIT,
                        desiredAltitudeMm = eyeY,
                        terrainHeightMm = outdoorGroundHeightMm,
                        waterSurfaceMm = null,
                        viaductDeckMm = null,
                        overheadDeckBottomMm = outdoorOverheadDeckBottomMm,
                        overheadDeckTopMm = outdoorOverheadDeckTopMm,
                    ),
                )
                eyeY = res.altitudeMm
                groundOutcome = res.outcome
            }
            return Map3DStationWalkCameraResult(
                anchorMm = anchor,
                eyeMm = Map3DWalkPoint3DMm(anchor.xMm, eyeY, anchor.zMm),
                headingDecideg = heading,
                pitchDecideg = pitch,
                desiredBoomMm = 0L,
                nearestRayHitMm = null,
                targetBoomMm = 0L,
                resolvedBoomMm = 0L,
                pullInTriggered = false,
                groundClearanceOutcome = groundOutcome,
                avatarOpacityPermille = 0L,
            )
        }

        val desiredBoom = desiredBoomMm(state.cameraMode, state.boomPresetIndex)
        val fwdX = sinScaled(heading)
        val fwdZ = -cosScaled(heading)
        val rightX = cosScaled(heading)
        val rightZ = sinScaled(heading)
        val sideSign = if (state.shoulderSide == Map3DStationWalkShoulderSide.RIGHT) 1L else -1L

        val anchor = Map3DWalkPoint3DMm(
            xMm = state.xMm + sideSign * Spec.SHOULDER_LATERAL_OFFSET_MM * rightX / Spec.TRIG_SCALE,
            yMm = state.yMm + Spec.SHOULDER_HEIGHT_MM,
            zMm = state.zMm + sideSign * Spec.SHOULDER_LATERAL_OFFSET_MM * rightZ / Spec.TRIG_SCALE,
        )

        val cosPitch = cosScaled(pitch)
        val sinPitch = sinScaled(pitch)
        val backX = -fwdX * cosPitch / Spec.TRIG_SCALE
        val backY = sinPitch
        val backZ = -fwdZ * cosPitch / Spec.TRIG_SCALE
        val rayDelta = Map3DWalkPoint3DMm(
            xMm = backX * desiredBoom / Spec.TRIG_SCALE,
            yMm = backY * desiredBoom / Spec.TRIG_SCALE,
            zMm = backZ * desiredBoom / Spec.TRIG_SCALE,
        )

        val sideOffX = Spec.RAY_SIDE_OFFSET_MM * rightX / Spec.TRIG_SCALE
        val sideOffZ = Spec.RAY_SIDE_OFFSET_MM * rightZ / Spec.TRIG_SCALE
        val rayOrigins = listOf(
            anchor,
            Map3DWalkPoint3DMm(anchor.xMm - sideOffX, anchor.yMm, anchor.zMm - sideOffZ),
            Map3DWalkPoint3DMm(anchor.xMm + sideOffX, anchor.yMm, anchor.zMm + sideOffZ),
            Map3DWalkPoint3DMm(anchor.xMm, anchor.yMm + Spec.RAY_UP_OFFSET_MM, anchor.zMm),
            Map3DWalkPoint3DMm(anchor.xMm, anchor.yMm - Spec.RAY_DOWN_OFFSET_MM, anchor.zMm),
        )

        var nearestHit: Long? = null
        for (rayOrigin in rayOrigins) {
            for (blocker in blockers) {
                val hit = rayHitBoxDistanceMm(rayOrigin, rayDelta, desiredBoom, blocker)
                if (hit != null && (nearestHit == null || hit < nearestHit)) nearestHit = hit
            }
            if (zone != null) {
                val slabHit = rayHitSlabDistanceMm(rayOrigin.yMm, rayDelta.yMm, desiredBoom, zone.floorYMm, zone.ceilingYMm)
                if (slabHit != null && (nearestHit == null || slabHit < nearestHit)) nearestHit = slabHit
            }
        }

        val targetBoom = if (nearestHit != null) {
            min(desiredBoom, max(Spec.MIN_CAMERA_BOOM_MM, nearestHit - Spec.CAMERA_WALL_MARGIN_MM))
        } else {
            desiredBoom
        }

        val (resolvedBoom, pullInTriggered) = stepBoomAsymmetric(state.currentBoomMm, targetBoom, clampedDt)
        val opacity = avatarOpacityPermille(resolvedBoom, state.cameraMode)

        val eyeX = anchor.xMm + backX * resolvedBoom / Spec.TRIG_SCALE
        var eyeY = anchor.yMm + backY * resolvedBoom / Spec.TRIG_SCALE
        val eyeZ = anchor.zMm + backZ * resolvedBoom / Spec.TRIG_SCALE

        var groundOutcome: Map3DCameraGroundOutcome? = null
        if (outdoorGroundHeightMm != null) {
            val res = Clip.resolveGround(
                Map3DCameraGroundInput(
                    mode = Map3DCameraFollowMode.FREE_ORBIT,
                    desiredAltitudeMm = eyeY,
                    terrainHeightMm = outdoorGroundHeightMm,
                    waterSurfaceMm = null,
                    viaductDeckMm = null,
                    overheadDeckBottomMm = outdoorOverheadDeckBottomMm,
                    overheadDeckTopMm = outdoorOverheadDeckTopMm,
                ),
            )
            eyeY = res.altitudeMm
            groundOutcome = res.outcome
        } else if (zone != null) {
            val minY = zone.floorYMm + Spec.CAMERA_WALL_MARGIN_MM
            val maxY = zone.ceilingYMm - Spec.CAMERA_WALL_MARGIN_MM
            if (minY <= maxY) {
                eyeY = min(max(eyeY, minY), maxY)
            }
        }

        return Map3DStationWalkCameraResult(
            anchorMm = anchor,
            eyeMm = Map3DWalkPoint3DMm(eyeX, eyeY, eyeZ),
            headingDecideg = heading,
            pitchDecideg = pitch,
            desiredBoomMm = desiredBoom,
            nearestRayHitMm = nearestHit,
            targetBoomMm = targetBoom,
            resolvedBoomMm = resolvedBoom,
            pullInTriggered = pullInTriggered,
            groundClearanceOutcome = groundOutcome,
            avatarOpacityPermille = opacity,
        )
    }

    // Session lifecycle & mode helpers

    /** Enters a station walk session, locking speed to 1x while saving [currentGameSpeed] for restore. */
    fun enterStation(
        layout: Map3DStationWalkLayout,
        storeyCode: String? = null,
        startXZMm: Map3DWalkPointXZMm? = null,
        headingDecideg: Long = 0L,
        cameraMode: Map3DStationWalkCameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
        boomPresetIndex: Long = 1L,
        currentGameSpeed: Long = 1L,
        reduceMotion: Boolean = false,
    ): Map3DStationWalkState {
        val chosenZone = storeyCode?.let(layout::zoneForStorey) ?: layout.zones.firstOrNull()
        val floorY = chosenZone?.floorYMm ?: 0L
        val code = chosenZone?.storeyCode ?: (storeyCode ?: "PLAT")
        val rawStart = startXZMm ?: (chosenZone?.let(::zoneSafeAnchor) ?: Map3DWalkPointXZMm(0L, 0L))
        val safeStart = if (chosenZone != null) clampPointToZone(rawStart, chosenZone).point else rawStart
        val preset = min(max(boomPresetIndex, 0L), (Spec.OVER_SHOULDER_BOOM_PRESETS_MM.size - 1).toLong())
        val boom = desiredBoomMm(cameraMode, preset)
        val pitch = if (cameraMode == Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM) {
            Spec.DEFAULT_FIRST_PERSON_PITCH_DECIDEG
        } else {
            Spec.DEFAULT_OVER_SHOULDER_PITCH_DECIDEG
        }
        return Map3DStationWalkState(
            storeyCode = code,
            xMm = safeStart.xMm,
            yMm = floorY,
            zMm = safeStart.zMm,
            headingDecideg = Clip.normalizeYaw(headingDecideg),
            pitchDecideg = pitch,
            cameraMode = cameraMode,
            shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
            boomPresetIndex = preset,
            currentBoomMm = boom,
            avatarOpacityPermille = avatarOpacityPermille(boom, cameraMode),
            savedGameSpeedBeforeEntry = currentGameSpeed,
            activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
            tapDestination = null,
            activeRouteID = null,
            activeRouteWaypointIndex = 0L,
            isFastWalking = false,
            reduceMotion = reduceMotion,
        )
    }

    /** Game speed multiplier to restore upon leaving station walk. */
    fun exitStationRestoredGameSpeed(state: Map3DStationWalkState): Long =
        state.savedGameSpeedBeforeEntry ?: Spec.FORCED_WALK_GAME_SPEED_MULTIPLIER

    /** Switches camera mode between over-shoulder miniature and first-person 1,600 mm. */
    fun withCameraMode(mode: Map3DStationWalkCameraMode, state: Map3DStationWalkState): Map3DStationWalkState {
        val boom = desiredBoomMm(mode, state.boomPresetIndex)
        val pitch = if (mode == Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM) {
            Spec.DEFAULT_FIRST_PERSON_PITCH_DECIDEG
        } else {
            Spec.DEFAULT_OVER_SHOULDER_PITCH_DECIDEG
        }
        return state.copy(
            cameraMode = mode,
            currentBoomMm = boom,
            avatarOpacityPermille = avatarOpacityPermille(boom, mode),
            pitchDecideg = pitch,
        )
    }

    /** Cycles the over-shoulder boom preset (`0 -> 1 -> 2 -> 0`: 2,700 / 4,100 / 6,000 mm). */
    fun cyclingBoomPreset(state: Map3DStationWalkState): Map3DStationWalkState {
        val count = Spec.OVER_SHOULDER_BOOM_PRESETS_MM.size.toLong()
        val clamped = min(max(state.boomPresetIndex, 0L), count - 1L)
        return state.copy(boomPresetIndex = (clamped + 1L) % count)
    }

    /** Toggles the over-shoulder camera side between right (+380 mm) and left (-380 mm). */
    fun togglingShoulderSide(state: Map3DStationWalkState): Map3DStationWalkState = state.copy(
        shoulderSide = if (state.shoulderSide == Map3DStationWalkShoulderSide.RIGHT) {
            Map3DStationWalkShoulderSide.LEFT
        } else {
            Map3DStationWalkShoulderSide.RIGHT
        },
    )

    // Vertical connectors & route metrics

    private data class ConnectorLink(
        val connector: Map3DVerticalConnector,
        val targetStorey: String,
        val targetXZ: Map3DWalkPointXZMm,
        val targetY: Long,
    )

    private fun findConnectorInRange(
        id: String?,
        state: Map3DStationWalkState,
        layout: Map3DStationWalkLayout,
    ): ConnectorLink? {
        if (id == null) return null
        val conn = layout.connectors.firstOrNull { it.id == id } ?: return null
        val here = Map3DWalkPointXZMm(state.xMm, state.zMm)
        if (conn.fromStorey == state.storeyCode && distanceXZMm(here, conn.fromXZMm) <= Spec.CONNECTOR_TRIGGER_RADIUS_MM) {
            return ConnectorLink(conn, conn.toStorey, conn.toXZMm, conn.toYMm)
        }
        if (conn.toStorey == state.storeyCode && distanceXZMm(here, conn.toXZMm) <= Spec.CONNECTOR_TRIGGER_RADIUS_MM) {
            return ConnectorLink(conn, conn.fromStorey, conn.fromXZMm, conn.fromYMm)
        }
        return null
    }

    /** Computes horizontal level distance and vertical climb distance of a guided route in millimetres. */
    fun routeMetrics(route: Map3DWalkGuidedRoute): Map3DWalkRouteMetrics {
        var level = 0L
        var climb = 0L
        val wps = route.waypoints
        for (i in 1 until wps.size) {
            val prev = wps[i - 1]
            val curr = wps[i]
            level += distanceXZMm(Map3DWalkPointXZMm(prev.xMm, prev.zMm), Map3DWalkPointXZMm(curr.xMm, curr.zMm))
            climb += abs(curr.yMm - prev.yMm)
        }
        return Map3DWalkRouteMetrics(route.id, level, climb, route.isStepFree)
    }

    /** Indices of Reduce Motion key stops along a guided route. */
    fun guidedKeyStopIndices(route: Map3DWalkGuidedRoute): List<Int> {
        val count = route.waypoints.size
        if (count == 0) return emptyList()
        return buildList {
            for (i in 0 until count) {
                if (i == 0 || i == count - 1 || route.waypoints[i].kind.isKeyStop) add(i)
            }
        }
    }

    // Main deterministic frame step

    /** Advances station walk state by one deterministic integer step. */
    fun step(
        state: Map3DStationWalkState,
        command: Map3DStationWalkCommand,
        layout: Map3DStationWalkLayout,
    ): Map3DStationWalkStepResult {
        val dt = Clip.clampDt(command.dtMs)
        var heading = if (command.lookYawDeltaDecideg != 0L) {
            val maxYaw = Clip.maxYawStep(dt)
            val applied = min(max(command.lookYawDeltaDecideg, -maxYaw), maxYaw)
            Clip.normalizeYaw(state.headingDecideg + applied)
        } else {
            Clip.normalizeYaw(state.headingDecideg)
        }
        val pitch = if (command.lookPitchDeltaDecideg != 0L) {
            val maxPitch = Spec.STICK_PITCH_RATE_DECIDEG_PER_SEC * dt / Spec.MS_PER_SECOND
            val applied = min(max(command.lookPitchDeltaDecideg, -maxPitch), maxPitch)
            min(max(state.pitchDecideg + applied, Spec.PITCH_MIN_DECIDEG), Spec.PITCH_MAX_DECIDEG)
        } else {
            min(max(state.pitchDecideg, Spec.PITCH_MIN_DECIDEG), Spec.PITCH_MAX_DECIDEG)
        }

        var next = state.copy(
            headingDecideg = heading,
            pitchDecideg = pitch,
            activeInputMode = command.inputMode,
            reduceMotion = command.reduceMotion,
        )

        val startZone = layout.zoneForStorey(next.storeyCode) ?: layout.zones.firstOrNull()
        if (startZone == null) {
            val camera = resolveCamera(
                next, null, layout.cameraBlockers, dt,
                command.outdoorGroundHeightMm, command.outdoorOverheadDeckBottomMm, command.outdoorOverheadDeckTopMm,
            )
            return Map3DStationWalkStepResult(next, camera, 0L, false, false, null, false, null)
        }

        val originCheck = clampPointToZone(Map3DWalkPointXZMm(next.xMm, next.zMm), startZone)
        next = next.copy(
            storeyCode = startZone.storeyCode,
            xMm = originCheck.point.xMm,
            yMm = startZone.floorYMm,
            zMm = originCheck.point.zMm,
        )

        var activeZone = startZone
        var movedDistance = 0L
        var clampedBoundary = originCheck.clampedToBoundary
        var blockedObstacle = originCheck.blockedByObstacle
        var usedConnectorID: String? = null
        var reachedDestination = false
        var announcement: Map3DStationWalkAnnouncement? = null

        val link = findConnectorInRange(command.requestedConnectorID, next, layout)
        val linkDestZone = link?.let { layout.zoneForStorey(it.targetStorey) }
        if (link != null && linkDestZone != null) {
            val safeDest = clampPointToZone(link.targetXZ, linkDestZone).point
            val horiz = distanceXZMm(Map3DWalkPointXZMm(next.xMm, next.zMm), safeDest)
            val vert = abs(linkDestZone.floorYMm - next.yMm)
            movedDistance = horiz + vert
            next = next.copy(
                storeyCode = linkDestZone.storeyCode,
                xMm = safeDest.xMm,
                yMm = linkDestZone.floorYMm,
                zMm = safeDest.zMm,
                tapDestination = null,
            )
            activeZone = linkDestZone
            usedConnectorID = link.connector.id
            announcement = Map3DStationWalkAnnouncement(
                kind = Map3DStationWalkAnnouncementKind.CHANGED_STOREY,
                storeyCode = linkDestZone.storeyCode,
                targetLabelKey = link.connector.id,
                distanceM = movedDistance / 1_000L,
                isPlatform = linkDestZone.isPlatform,
                isStepFree = link.connector.isStepFree,
            )
        } else {
            when (command.inputMode) {
                Map3DStationWalkInputMode.TAP_TO_MOVE -> {
                    if (command.tapTargetXZMm != null) {
                        val clampedTap = clampPointToZone(command.tapTargetXZMm, activeZone)
                        next = next.copy(tapDestination = clampedTap.point, isFastWalking = command.tapFastWalk)
                        if (clampedTap.clampedToBoundary) clampedBoundary = true
                        if (clampedTap.blockedByObstacle) blockedObstacle = true
                    }
                    val dest = next.tapDestination
                    if (dest != null) {
                        val here = Map3DWalkPointXZMm(next.xMm, next.zMm)
                        if (command.reduceMotion) {
                            val safeDest = clampPointToZone(dest, activeZone).point
                            val dx = safeDest.xMm - here.xMm
                            val dz = safeDest.zMm - here.zMm
                            movedDistance = distanceXZMm(here, safeDest)
                            if (command.lookYawDeltaDecideg == 0L && (dx != 0L || dz != 0L)) {
                                heading = atan2Decideg(dx, dz)
                            }
                            next = next.copy(
                                xMm = safeDest.xMm,
                                zMm = safeDest.zMm,
                                headingDecideg = heading,
                                tapDestination = null,
                            )
                            reachedDestination = true
                            announcement = Map3DStationWalkAnnouncement(
                                kind = if (clampedBoundary) {
                                    Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY
                                } else {
                                    Map3DStationWalkAnnouncementKind.ARRIVED_DESTINATION
                                },
                                storeyCode = activeZone.storeyCode,
                                targetLabelKey = "",
                                distanceM = movedDistance / 1_000L,
                                isPlatform = activeZone.isPlatform,
                                isStepFree = true,
                            )
                        } else {
                            val dist = distanceXZMm(here, dest)
                            val speed = if (next.isFastWalking) Spec.FAST_WALK_SPEED_MM_PER_SEC else Spec.WALK_SPEED_MM_PER_SEC
                            val maxStep = speed * dt / Spec.MS_PER_SECOND
                            val targetStep = if (dist <= Spec.TAP_ARRIVAL_TOLERANCE_MM || dist <= maxStep) {
                                dest
                            } else {
                                val dx = dest.xMm - here.xMm
                                val dz = dest.zMm - here.zMm
                                Map3DWalkPointXZMm(
                                    xMm = here.xMm + dx * maxStep / dist,
                                    zMm = here.zMm + dz * maxStep / dist,
                                )
                            }
                            val slide = resolveSlideMove(here, targetStep, activeZone)
                            movedDistance = distanceXZMm(here, slide.point)
                            if (slide.clampedToBoundary) clampedBoundary = true
                            if (slide.blockedByObstacle) blockedObstacle = true
                            val moveDx = slide.point.xMm - here.xMm
                            val moveDz = slide.point.zMm - here.zMm
                            if (command.lookYawDeltaDecideg == 0L && (moveDx != 0L || moveDz != 0L)) {
                                val desiredHeading = atan2Decideg(moveDx, moveDz)
                                val deltaYaw = Clip.shortestYawDelta(next.headingDecideg, desiredHeading)
                                val yawLimit = Clip.maxYawStep(dt)
                                val turn = min(max(deltaYaw, -yawLimit), yawLimit)
                                heading = Clip.normalizeYaw(next.headingDecideg + turn)
                            }
                            val remaining = distanceXZMm(slide.point, dest)
                            val nextTapDest: Map3DWalkPointXZMm?
                            if (remaining <= Spec.TAP_ARRIVAL_TOLERANCE_MM) {
                                nextTapDest = null
                                reachedDestination = true
                                announcement = Map3DStationWalkAnnouncement(
                                    kind = if (clampedBoundary) {
                                        Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY
                                    } else {
                                        Map3DStationWalkAnnouncementKind.ARRIVED_DESTINATION
                                    },
                                    storeyCode = activeZone.storeyCode,
                                    targetLabelKey = "",
                                    distanceM = movedDistance / 1_000L,
                                    isPlatform = activeZone.isPlatform,
                                    isStepFree = true,
                                )
                            } else if (movedDistance == 0L) {
                                nextTapDest = null
                                announcement = Map3DStationWalkAnnouncement(
                                    kind = Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY,
                                    storeyCode = activeZone.storeyCode,
                                    targetLabelKey = "",
                                    distanceM = 0L,
                                    isPlatform = activeZone.isPlatform,
                                    isStepFree = true,
                                )
                            } else {
                                nextTapDest = dest
                                if (clampedBoundary) {
                                    announcement = Map3DStationWalkAnnouncement(
                                        kind = Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY,
                                        storeyCode = activeZone.storeyCode,
                                        targetLabelKey = "",
                                        distanceM = movedDistance / 1_000L,
                                        isPlatform = activeZone.isPlatform,
                                        isStepFree = true,
                                    )
                                }
                            }
                            next = next.copy(
                                xMm = slide.point.xMm,
                                zMm = slide.point.zMm,
                                headingDecideg = heading,
                                tapDestination = nextTapDest,
                            )
                        }
                    }
                }

                Map3DStationWalkInputMode.DUAL_STICK -> {
                    next = next.copy(tapDestination = null)
                    val sx = min(max(command.moveStickXPermille, -Spec.STICK_MAX_MAGNITUDE_PERMILLE), Spec.STICK_MAX_MAGNITUDE_PERMILLE)
                    val sy = min(max(command.moveStickYPermille, -Spec.STICK_MAX_MAGNITUDE_PERMILLE), Spec.STICK_MAX_MAGNITUDE_PERMILLE)
                    val mag = isqrt(sx * sx + sy * sy)
                    if (mag <= Spec.STICK_DEADZONE_PERMILLE) {
                        next = next.copy(isFastWalking = false)
                    } else {
                        val speed: Long
                        val fast: Boolean
                        if (mag > Spec.STICK_FAST_WALK_THRESHOLD_PERMILLE) {
                            fast = true
                            speed = Spec.FAST_WALK_SPEED_MM_PER_SEC
                        } else {
                            fast = false
                            val denom = Spec.PERMILLE_SCALE - Spec.STICK_DEADZONE_PERMILLE
                            val ratio = min(Spec.PERMILLE_SCALE, (mag - Spec.STICK_DEADZONE_PERMILLE) * Spec.PERMILLE_SCALE / denom)
                            speed = Spec.WALK_SPEED_MM_PER_SEC * ratio / Spec.PERMILLE_SCALE
                        }
                        next = next.copy(isFastWalking = fast)
                        val stepDist = speed * dt / Spec.MS_PER_SECOND
                        val fwdX = sinScaled(next.headingDecideg)
                        val fwdZ = -cosScaled(next.headingDecideg)
                        val rightX = cosScaled(next.headingDecideg)
                        val rightZ = sinScaled(next.headingDecideg)
                        val worldDx = sy * fwdX + sx * rightX
                        val worldDz = sy * fwdZ + sx * rightZ
                        val norm = isqrt(worldDx * worldDx + worldDz * worldDz)
                        if (norm > 0L && stepDist > 0L) {
                            val here = Map3DWalkPointXZMm(next.xMm, next.zMm)
                            val desired = Map3DWalkPointXZMm(
                                xMm = here.xMm + worldDx * stepDist / norm,
                                zMm = here.zMm + worldDz * stepDist / norm,
                            )
                            val slide = resolveSlideMove(here, desired, activeZone)
                            movedDistance = distanceXZMm(here, slide.point)
                            if (slide.clampedToBoundary) clampedBoundary = true
                            if (slide.blockedByObstacle) blockedObstacle = true
                            next = next.copy(xMm = slide.point.xMm, zMm = slide.point.zMm)
                            if (clampedBoundary) {
                                announcement = Map3DStationWalkAnnouncement(
                                    kind = Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY,
                                    storeyCode = activeZone.storeyCode,
                                    targetLabelKey = "",
                                    distanceM = movedDistance / 1_000L,
                                    isPlatform = activeZone.isPlatform,
                                    isStepFree = true,
                                )
                            }
                        }
                    }
                }

                Map3DStationWalkInputMode.GUIDED_ROUTE -> {
                    next = next.copy(tapDestination = null)
                    val routeID = command.guidedRouteID ?: next.activeRouteID
                    val route = routeID?.let(layout::route)
                    if (route != null && route.waypoints.isNotEmpty()) {
                        val switching = next.activeRouteID != route.id
                        var currentIdx = if (switching) 0 else next.activeRouteWaypointIndex.toInt()
                        currentIdx = min(max(currentIdx, 0), route.waypoints.size - 1)
                        next = next.copy(activeRouteID = route.id, activeRouteWaypointIndex = currentIdx.toLong())

                        if (command.reduceMotion) {
                            val keyStops = guidedKeyStopIndices(route)
                            val targetIdx = if (command.advanceKeyStop) {
                                keyStops.firstOrNull { it > currentIdx } ?: (route.waypoints.size - 1)
                            } else {
                                currentIdx
                            }
                            val wp = route.waypoints[targetIdx]
                            val destZone = layout.zoneForStorey(wp.storeyCode)
                            if (destZone != null) {
                                val safe = clampPointToZone(Map3DWalkPointXZMm(wp.xMm, wp.zMm), destZone).point
                                val horiz = distanceXZMm(Map3DWalkPointXZMm(next.xMm, next.zMm), safe)
                                val vert = abs(destZone.floorYMm - next.yMm)
                                movedDistance = horiz + vert
                                if (destZone.storeyCode != next.storeyCode) {
                                    usedConnectorID = wp.labelKey
                                }
                                if (targetIdx + 1 < route.waypoints.size) {
                                    val lookAhead = route.waypoints[targetIdx + 1]
                                    val ldx = lookAhead.xMm - safe.xMm
                                    val ldz = lookAhead.zMm - safe.zMm
                                    if (command.lookYawDeltaDecideg == 0L && (ldx != 0L || ldz != 0L)) {
                                        heading = atan2Decideg(ldx, ldz)
                                    }
                                }
                                next = next.copy(
                                    storeyCode = destZone.storeyCode,
                                    xMm = safe.xMm,
                                    yMm = destZone.floorYMm,
                                    zMm = safe.zMm,
                                    headingDecideg = heading,
                                    activeRouteWaypointIndex = targetIdx.toLong(),
                                )
                                activeZone = destZone
                                reachedDestination = targetIdx == route.waypoints.size - 1
                                announcement = Map3DStationWalkAnnouncement(
                                    kind = if (reachedDestination) {
                                        Map3DStationWalkAnnouncementKind.ARRIVED_DESTINATION
                                    } else {
                                        Map3DStationWalkAnnouncementKind.GUIDED_STEP
                                    },
                                    storeyCode = destZone.storeyCode,
                                    targetLabelKey = wp.labelKey,
                                    distanceM = movedDistance / 1_000L,
                                    isPlatform = destZone.isPlatform,
                                    isStepFree = route.isStepFree,
                                )
                            }
                        } else if (currentIdx + 1 < route.waypoints.size) {
                            val targetWp = route.waypoints[currentIdx + 1]
                            if (targetWp.storeyCode != next.storeyCode) {
                                val destZone = layout.zoneForStorey(targetWp.storeyCode)
                                if (destZone != null) {
                                    val safe = clampPointToZone(Map3DWalkPointXZMm(targetWp.xMm, targetWp.zMm), destZone).point
                                    val horiz = distanceXZMm(Map3DWalkPointXZMm(next.xMm, next.zMm), safe)
                                    val vert = abs(destZone.floorYMm - next.yMm)
                                    movedDistance = horiz + vert
                                    val nextIdx = currentIdx + 1
                                    next = next.copy(
                                        storeyCode = destZone.storeyCode,
                                        xMm = safe.xMm,
                                        yMm = destZone.floorYMm,
                                        zMm = safe.zMm,
                                        activeRouteWaypointIndex = nextIdx.toLong(),
                                    )
                                    activeZone = destZone
                                    usedConnectorID = targetWp.labelKey
                                    reachedDestination = nextIdx == route.waypoints.size - 1
                                    announcement = Map3DStationWalkAnnouncement(
                                        kind = Map3DStationWalkAnnouncementKind.CHANGED_STOREY,
                                        storeyCode = destZone.storeyCode,
                                        targetLabelKey = targetWp.labelKey,
                                        distanceM = movedDistance / 1_000L,
                                        isPlatform = destZone.isPlatform,
                                        isStepFree = route.isStepFree,
                                    )
                                }
                            } else {
                                val here = Map3DWalkPointXZMm(next.xMm, next.zMm)
                                val dest = clampPointToZone(Map3DWalkPointXZMm(targetWp.xMm, targetWp.zMm), activeZone).point
                                val dist = distanceXZMm(here, dest)
                                val stepDist = Spec.WALK_SPEED_MM_PER_SEC * dt / Spec.MS_PER_SECOND
                                val stepTarget = if (dist <= Spec.TAP_ARRIVAL_TOLERANCE_MM || dist <= stepDist) {
                                    dest
                                } else {
                                    Map3DWalkPointXZMm(
                                        xMm = here.xMm + (dest.xMm - here.xMm) * stepDist / dist,
                                        zMm = here.zMm + (dest.zMm - here.zMm) * stepDist / dist,
                                    )
                                }
                                val slide = resolveSlideMove(here, stepTarget, activeZone)
                                movedDistance = distanceXZMm(here, slide.point)
                                if (slide.clampedToBoundary) clampedBoundary = true
                                if (slide.blockedByObstacle) blockedObstacle = true
                                val mdx = slide.point.xMm - here.xMm
                                val mdz = slide.point.zMm - here.zMm
                                if (command.lookYawDeltaDecideg == 0L && (mdx != 0L || mdz != 0L)) {
                                    val desiredHeading = atan2Decideg(mdx, mdz)
                                    val deltaYaw = Clip.shortestYawDelta(next.headingDecideg, desiredHeading)
                                    val limit = Clip.maxYawStep(dt)
                                    heading = Clip.normalizeYaw(next.headingDecideg + min(max(deltaYaw, -limit), limit))
                                }
                                var nextIdx = currentIdx
                                if (distanceXZMm(slide.point, dest) <= Spec.TAP_ARRIVAL_TOLERANCE_MM) {
                                    nextIdx = currentIdx + 1
                                    reachedDestination = nextIdx == route.waypoints.size - 1
                                    announcement = Map3DStationWalkAnnouncement(
                                        kind = if (reachedDestination) {
                                            Map3DStationWalkAnnouncementKind.ARRIVED_DESTINATION
                                        } else {
                                            Map3DStationWalkAnnouncementKind.GUIDED_STEP
                                        },
                                        storeyCode = activeZone.storeyCode,
                                        targetLabelKey = targetWp.labelKey,
                                        distanceM = movedDistance / 1_000L,
                                        isPlatform = activeZone.isPlatform,
                                        isStepFree = route.isStepFree,
                                    )
                                }
                                next = next.copy(
                                    xMm = slide.point.xMm,
                                    zMm = slide.point.zMm,
                                    headingDecideg = heading,
                                    activeRouteWaypointIndex = nextIdx.toLong(),
                                )
                            }
                        } else {
                            reachedDestination = true
                        }
                    }
                }
            }
        }

        val camera = resolveCamera(
            next, activeZone, layout.cameraBlockers, dt,
            command.outdoorGroundHeightMm, command.outdoorOverheadDeckBottomMm, command.outdoorOverheadDeckTopMm,
        )
        next = next.copy(
            currentBoomMm = camera.resolvedBoomMm,
            avatarOpacityPermille = camera.avatarOpacityPermille,
        )

        return Map3DStationWalkStepResult(
            state = next,
            camera = camera,
            movedDistanceMm = movedDistance,
            clampedToBoundary = clampedBoundary,
            blockedByObstacle = blockedObstacle,
            usedConnectorID = usedConnectorID,
            reachedDestination = reachedDestination,
            accessibilityEvent = announcement,
        )
    }

    // Trilingual VoiceOver / TalkBack prompts

    /** Localized human-readable place label for a guided-route waypoint key. */
    fun placeLabel(key: String, language: Map3DStationWalkLanguage): String = when (key) {
        "exit-1" -> when (language) {
            Map3DStationWalkLanguage.EN -> "Exit 1"
            Map3DStationWalkLanguage.ZH_HANT -> "1 號出口"
            Map3DStationWalkLanguage.JA -> "1番出口"
        }
        "exit-10" -> when (language) {
            Map3DStationWalkLanguage.EN -> "Exit 10"
            Map3DStationWalkLanguage.ZH_HANT -> "10 號出口"
            Map3DStationWalkLanguage.JA -> "10番出口"
        }
        "gate-1f" -> when (language) {
            Map3DStationWalkLanguage.EN -> "1F ticket gates"
            Map3DStationWalkLanguage.ZH_HANT -> "一樓驗票閘門"
            Map3DStationWalkLanguage.JA -> "1階改札口"
        }
        "gate-b2" -> when (language) {
            Map3DStationWalkLanguage.EN -> "B2 ticket gates"
            Map3DStationWalkLanguage.ZH_HANT -> "地下二樓驗票閘門"
            Map3DStationWalkLanguage.JA -> "地下2階改札口"
        }
        "concourse-1f" -> when (language) {
            Map3DStationWalkLanguage.EN -> "1F hall"
            Map3DStationWalkLanguage.ZH_HANT -> "一樓大廳"
            Map3DStationWalkLanguage.JA -> "1階コンコース"
        }
        "concourse-b2" -> when (language) {
            Map3DStationWalkLanguage.EN -> "B2 transfer concourse"
            Map3DStationWalkLanguage.ZH_HANT -> "地下二樓轉乘層"
            Map3DStationWalkLanguage.JA -> "地下2階乗り換えコンコース"
        }
        "stairs-b1-b2" -> when (language) {
            Map3DStationWalkLanguage.EN -> "B1–B2 stairs"
            Map3DStationWalkLanguage.ZH_HANT -> "地下一樓往地下二樓樓梯"
            Map3DStationWalkLanguage.JA -> "地下1階〜2階階段"
        }
        "escalator-1f-b2" -> when (language) {
            Map3DStationWalkLanguage.EN -> "1F–B2 escalator"
            Map3DStationWalkLanguage.ZH_HANT -> "一樓往地下二樓電扶梯"
            Map3DStationWalkLanguage.JA -> "1階〜地下2階エスカレーター"
        }
        "stairs-b2-b3" -> when (language) {
            Map3DStationWalkLanguage.EN -> "B2–B3 stairs"
            Map3DStationWalkLanguage.ZH_HANT -> "地下二樓往地下三樓樓梯"
            Map3DStationWalkLanguage.JA -> "地下2階〜3階階段"
        }
        "lift-gl-b2" -> when (language) {
            Map3DStationWalkLanguage.EN -> "street lift"
            Map3DStationWalkLanguage.ZH_HANT -> "地面無障礙電梯"
            Map3DStationWalkLanguage.JA -> "地上連絡エレベーター"
        }
        "lift-b2-b1" -> when (language) {
            Map3DStationWalkLanguage.EN -> "platform lift"
            Map3DStationWalkLanguage.ZH_HANT -> "月台無障礙電梯"
            Map3DStationWalkLanguage.JA -> "ホーム連絡エレベーター"
        }
        "platform-red" -> when (language) {
            Map3DStationWalkLanguage.EN -> "Red Line platform"
            Map3DStationWalkLanguage.ZH_HANT -> "紅線月台"
            Map3DStationWalkLanguage.JA -> "レッドラインホーム"
        }
        "platform-orange" -> when (language) {
            Map3DStationWalkLanguage.EN -> "Orange Line platform"
            Map3DStationWalkLanguage.ZH_HANT -> "橘線月台"
            Map3DStationWalkLanguage.JA -> "オレンジラインホーム"
        }
        else -> when (language) {
            Map3DStationWalkLanguage.EN -> "station concourse"
            Map3DStationWalkLanguage.ZH_HANT -> "車站通道"
            Map3DStationWalkLanguage.JA -> "駅構内"
        }
    }

    /** Trilingual control hint for an input mode. */
    fun inputModeHint(mode: Map3DStationWalkInputMode, language: Map3DStationWalkLanguage): String = when (mode) {
        Map3DStationWalkInputMode.TAP_TO_MOVE -> when (language) {
            Map3DStationWalkLanguage.EN -> "Tap the floor to walk there, and drag to look around."
            Map3DStationWalkLanguage.ZH_HANT -> "點選地面即可步行前往，拖曳畫面可環視四周。"
            Map3DStationWalkLanguage.JA -> "床をタップして移動し、ドラッグで周囲を見渡せます。"
        }
        Map3DStationWalkInputMode.DUAL_STICK -> when (language) {
            Map3DStationWalkLanguage.EN -> "Use the left stick to walk and the right side to look around."
            Map3DStationWalkLanguage.ZH_HANT -> "以左搖桿移動腳步，右側拖曳調整視線方向。"
            Map3DStationWalkLanguage.JA -> "左スティックで移動し、右側で視点を操作します。"
        }
        Map3DStationWalkInputMode.GUIDED_ROUTE -> when (language) {
            Map3DStationWalkLanguage.EN -> "Follows the station route automatically from stop to stop."
            Map3DStationWalkLanguage.ZH_HANT -> "沿車站導覽動線自動步行，依序經過出口、閘門與月台。"
            Map3DStationWalkLanguage.JA -> "駅の案内ルートに沿って出口・改札・ホームを自動で歩きます。"
        }
    }

    /** Trilingual camera mode hint. */
    fun cameraModeHint(mode: Map3DStationWalkCameraMode, language: Map3DStationWalkLanguage): String = when (mode) {
        Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE -> when (language) {
            Map3DStationWalkLanguage.EN -> "Over-the-shoulder miniature view."
            Map3DStationWalkLanguage.ZH_HANT -> "過肩微縮散步視角。"
            Map3DStationWalkLanguage.JA -> "肩越しミニチュア視点。"
        }
        Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM -> when (language) {
            Map3DStationWalkLanguage.EN -> "First-person eye-level view."
            Map3DStationWalkLanguage.ZH_HANT -> "第一人稱平視視角。"
            Map3DStationWalkLanguage.JA -> "一人称目線視点。"
        }
    }

    /** Trilingual accessibility announcement string for VoiceOver / TalkBack. */
    fun accessibilityText(event: Map3DStationWalkAnnouncement, language: Map3DStationWalkLanguage): String {
        val storey = event.storeyCode
        return when (event.kind) {
            Map3DStationWalkAnnouncementKind.ENTERED_STATION -> when (language) {
                Map3DStationWalkLanguage.EN -> "Entered station walk on level $storey."
                Map3DStationWalkLanguage.ZH_HANT -> "已進入車站散步，目前位於 $storey 層。"
                Map3DStationWalkLanguage.JA -> "${storey}階で駅構内ウォークを開始しました。"
            }
            Map3DStationWalkAnnouncementKind.MOVED_ON_STOREY -> when (language) {
                Map3DStationWalkLanguage.EN -> "Walked ${event.distanceM} m on level $storey."
                Map3DStationWalkLanguage.ZH_HANT -> "於 $storey 層步行 ${event.distanceM} 公尺。"
                Map3DStationWalkLanguage.JA -> "${storey}階を${event.distanceM}メートル歩きました。"
            }
            Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY -> if (event.isPlatform) {
                when (language) {
                    Map3DStationWalkLanguage.EN -> "Stopped safely behind the platform yellow line on level $storey."
                    Map3DStationWalkLanguage.ZH_HANT -> "已於 $storey 層月台黃線內側安全停步。"
                    Map3DStationWalkLanguage.JA -> "${storey}階ホームの黄色い線の内側で安全に停止しました。"
                }
            } else {
                when (language) {
                    Map3DStationWalkLanguage.EN -> "Reached the walkway boundary on level $storey."
                    Map3DStationWalkLanguage.ZH_HANT -> "已達 $storey 層通道邊界。"
                    Map3DStationWalkLanguage.JA -> "${storey}階の通路境界に達しました。"
                }
            }
            Map3DStationWalkAnnouncementKind.CHANGED_STOREY -> if (event.isStepFree) {
                when (language) {
                    Map3DStationWalkLanguage.EN -> "Took the step-free lift to level $storey."
                    Map3DStationWalkLanguage.ZH_HANT -> "已搭乘無障礙電梯抵達 $storey 層。"
                    Map3DStationWalkLanguage.JA -> "エレベーターで${storey}階へ移動しました。"
                }
            } else {
                when (language) {
                    Map3DStationWalkLanguage.EN -> "Moved to level $storey."
                    Map3DStationWalkLanguage.ZH_HANT -> "已抵達 $storey 層。"
                    Map3DStationWalkLanguage.JA -> "${storey}階へ移動しました。"
                }
            }
            Map3DStationWalkAnnouncementKind.GUIDED_STEP -> {
                val place = placeLabel(event.targetLabelKey, language)
                when (language) {
                    Map3DStationWalkLanguage.EN -> "Arrived at $place on level $storey."
                    Map3DStationWalkLanguage.ZH_HANT -> "已到達 $storey 層$place。"
                    Map3DStationWalkLanguage.JA -> "${storey}階の${place}に到着しました。"
                }
            }
            Map3DStationWalkAnnouncementKind.ARRIVED_DESTINATION -> when (language) {
                Map3DStationWalkLanguage.EN -> "Reached destination on level $storey."
                Map3DStationWalkLanguage.ZH_HANT -> "已抵達 $storey 層目的地。"
                Map3DStationWalkLanguage.JA -> "${storey}階の目的地に到着しました。"
            }
            Map3DStationWalkAnnouncementKind.CAMERA_MODE_CHANGED -> {
                val mode = if (event.targetLabelKey == Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM.rawValue) {
                    Map3DStationWalkCameraMode.FIRST_PERSON_1600_MM
                } else {
                    Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE
                }
                cameraModeHint(mode, language)
            }
        }
    }

    // FNV-1a 64-bit & 16 worked cases

    /** Standard 64-bit FNV-1a over UTF-8 bytes (`0xcbf29ce484222325`, prime `0x100000001b3`). */
    fun fnv1a64(text: String): ULong {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor (byte.toInt() and 0xff).toULong()) * 0x0000_0100_0000_01b3uL
        }
        return hash
    }

    /** Fixed-width 16-character lowercase hex formatting. */
    fun hex16(value: ULong): String = value.toString(16).padStart(16, '0')

    private fun layoutFor(station: Map3DStationWalkCaseStation): Map3DStationWalkLayout = when (station) {
        Map3DStationWalkCaseStation.MINQUAN_WEST -> Spec.MINQUAN_WEST_LAYOUT
        Map3DStationWalkCaseStation.OUTDOOR_ISLAND_120X9 ->
            generateOutdoorPlatformLayout(Spec.OUTDOOR_ISLAND_120X9_SPEC) ?: Spec.MINQUAN_WEST_LAYOUT
        Map3DStationWalkCaseStation.OUTDOOR_ELEVATED_120X9 ->
            generateOutdoorPlatformLayout(Spec.OUTDOOR_ELEVATED_120X9_SPEC) ?: Spec.MINQUAN_WEST_LAYOUT
    }

    /** Canonical single-line output for one worked case. */
    fun line(item: Map3DStationWalkCase): String = when (val input = item.input) {
        is Map3DStationWalkCaseInput.OutdoorPlatform -> {
            val zone = generateOutdoorPlatformZone(input.spec)
            if (zone == null) {
                "${item.id} outdoor id=${input.spec.zoneID} valid=false"
            } else {
                val clamped = clampPointToZone(input.tapXZMm, zone)
                val verts = zone.polygonMm.joinToString(";") { "${it.xMm},${it.zMm}" }
                "${item.id} outdoor id=${zone.id} valid=true setback=${zone.yellowLineSetbackMm} " +
                    "verts=$verts tap=${clamped.point.xMm},${clamped.point.zMm} clamped=${clamped.clampedToBoundary}"
            }
        }
        is Map3DStationWalkCaseInput.WalkStep -> {
            val res = step(input.initialState, input.command, layoutFor(input.station))
            val s = res.state
            val c = res.camera
            val hit = c.nearestRayHitMm?.toString() ?: "-"
            val conn = res.usedConnectorID ?: "-"
            val ground = c.groundClearanceOutcome?.rawValue ?: "-"
            "${item.id} step storey=${s.storeyCode} pos=${s.xMm},${s.yMm},${s.zMm} " +
                "hdg=${s.headingDecideg} pitch=${s.pitchDecideg} moved=${res.movedDistanceMm} " +
                "clamped=${res.clampedToBoundary} blocked=${res.blockedByObstacle} conn=$conn " +
                "reached=${res.reachedDestination} fast=${s.isFastWalking} " +
                "hit=$hit boom=${c.resolvedBoomMm} pullIn=${c.pullInTriggered} " +
                "eye=${c.eyeMm.xMm},${c.eyeMm.yMm},${c.eyeMm.zMm} opacity=${c.avatarOpacityPermille} ground=$ground"
        }
        is Map3DStationWalkCaseInput.CameraPullbackAndRelease -> {
            val baseState = Map3DStationWalkState(
                storeyCode = "PLAT",
                xMm = 0L,
                yMm = 0L,
                zMm = 0L,
                headingDecideg = 0L,
                pitchDecideg = 0L,
                cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                shoulderSide = Map3DStationWalkShoulderSide.RIGHT,
                boomPresetIndex = 2L,
                currentBoomMm = input.initialBoomMm,
                avatarOpacityPermille = Spec.PERMILLE_SCALE,
                savedGameSpeedBeforeEntry = 1L,
                activeInputMode = Map3DStationWalkInputMode.TAP_TO_MOVE,
                tapDestination = null,
                activeRouteID = null,
                activeRouteWaypointIndex = 0L,
                isFastWalking = false,
                reduceMotion = false,
            )
            val blockedCam = resolveCamera(baseState, null, listOf(input.blocker), 16L)
            val afterPullIn = baseState.copy(currentBoomMm = blockedCam.resolvedBoomMm)
            val releasedCam = resolveCamera(afterPullIn, null, emptyList(), input.releaseDtMs)
            "${item.id} pullback hit=${blockedCam.nearestRayHitMm ?: -1L} target=${blockedCam.targetBoomMm} " +
                "pullBoom=${blockedCam.resolvedBoomMm} pullIn=${blockedCam.pullInTriggered} " +
                "pullOpacity=${blockedCam.avatarOpacityPermille} " +
                "releaseBoom=${releasedCam.resolvedBoomMm} releasePullIn=${releasedCam.pullInTriggered} " +
                "releaseOpacity=${releasedCam.avatarOpacityPermille}"
        }
        is Map3DStationWalkCaseInput.SessionLifecycleAndRoutes -> {
            val entered = enterStation(
                layout = Spec.MINQUAN_WEST_LAYOUT,
                storeyCode = "B1",
                startXZMm = Map3DWalkPointXZMm(-8_249L, 43_007L),
                headingDecideg = 0L,
                cameraMode = Map3DStationWalkCameraMode.OVER_SHOULDER_MINIATURE,
                boomPresetIndex = 1L,
                currentGameSpeed = input.priorGameSpeed,
                reduceMotion = false,
            )
            val restored = exitStationRestoredGameSpeed(entered)
            val metrics = Spec.MINQUAN_WEST_LAYOUT.guidedRoutes.joinToString(",") { route ->
                val m = routeMetrics(route)
                "${m.routeID}:${m.levelLengthMm}/${m.climbLengthMm}/${m.isStepFree}"
            }
            val prompt = accessibilityText(
                Map3DStationWalkAnnouncement(
                    kind = Map3DStationWalkAnnouncementKind.CLAMPED_AT_BOUNDARY,
                    storeyCode = "B1",
                    targetLabelKey = "",
                    distanceM = 0L,
                    isPlatform = true,
                    isStepFree = true,
                ),
                input.language,
            )
            "${item.id} session forced=${Spec.FORCED_WALK_GAME_SPEED_MULTIPLIER} saved=${entered.savedGameSpeedBeforeEntry ?: -1L} " +
                "restored=$restored routes=$metrics prompt=$prompt"
        }
    }

    /** Canonical lines for all 16 worked cases in order. */
    fun allLines(): List<String> = Spec.CASES.map(::line)

    /** FNV-1a 64-bit digest over all 16 worked-case lines joined by "\n". */
    fun computedCasesDigestFNV1a64(): ULong = fnv1a64(allLines().joinToString("\n"))

    /** Mismatches between expected and computed worked cases plus digest pin; empty when all agree. */
    fun mismatches(
        cases: List<Map3DStationWalkCase> = Spec.CASES,
        expectedDigest: ULong = Spec.STANDARD_CASES_DIGEST_FNV1A64,
    ): List<String> {
        val found = mutableListOf<String>()
        val computedLines = mutableListOf<String>()
        for (item in cases) {
            val computed = line(item)
            computedLines += computed
            if (computed != item.expectedLine) {
                found += "${item.expectedLine} / $computed"
            }
        }
        val digest = fnv1a64(computedLines.joinToString("\n"))
        if (digest != expectedDigest) {
            found += "digest ${hex16(expectedDigest)} / ${hex16(digest)}"
        }
        return found
    }
}
