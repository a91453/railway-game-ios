package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.tan

// Decision 1672 (ANDROID-P14-YEO2-MINIMAP-AND-IAP0B-CORE): the 3D map's corner
// small map with the camera's live field-of-view fan, ported from the iOS
// `Sources/GamePresentation/MiniMap.swift` of decision 1648 (`YEO-2`):
// `MiniMapProjection` (fit, tap to world point), `MiniMapCameraPose`,
// `MiniMapCameraCone` (radius clamp `[14, min(0.42 × long side, 0.65 × short
// side)]`, apex clamped into the map, ray-clipped arc, Sutherland-Hodgman
// polygon clip) and the same NaN / infinity guards. Pure values: no Android
// view, no Compose runtime; the overlay draws what these return.
//
// World units are the 3D scene's metres: x east, y south (the scene's z).

/** A point in world units (x east, y south) or, on the small map, in dp. */
data class MiniMapPoint(val x: Double, val y: Double)

/** A size in small-map dp. */
data class MiniMapSize(val width: Double, val height: Double)

/** The part of the world the small map shows (iOS `WorldRegion`). */
data class MiniMapBounds(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
    val width: Double get() = maxX - minX
    val height: Double get() = maxY - minY

    val isFinite: Boolean
        get() = minX.isFinite() && minY.isFinite() && maxX.isFinite() && maxY.isFinite()

    companion object {
        /** Fraction of the content's span added round it so edge stations are not cut. */
        const val CONTENT_MARGIN_FRACTION = 0.06

        /** Smallest span the small map shows, in metres (one station alone is not a dot filling it). */
        const val MINIMUM_SPAN = 600.0

        /**
         * The bounds of [points] (world units) with [CONTENT_MARGIN_FRACTION]
         * round them and each side at least [MINIMUM_SPAN]; `null` when no
         * point is finite.
         */
        fun enclosing(points: Iterable<MiniMapPoint>): MiniMapBounds? {
            var minX = Double.POSITIVE_INFINITY
            var minY = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var maxY = Double.NEGATIVE_INFINITY
            for (p in points) {
                if (!p.x.isFinite() || !p.y.isFinite()) continue
                minX = min(minX, p.x); minY = min(minY, p.y)
                maxX = max(maxX, p.x); maxY = max(maxY, p.y)
            }
            if (!minX.isFinite() || !maxX.isFinite()) return null
            val spanX = max(maxX - minX, MINIMUM_SPAN)
            val spanY = max(maxY - minY, MINIMUM_SPAN)
            val cx = (minX + maxX) / 2
            val cy = (minY + maxY) / 2
            val halfX = spanX * (0.5 + CONTENT_MARGIN_FRACTION)
            val halfY = spanY * (0.5 + CONTENT_MARGIN_FRACTION)
            return MiniMapBounds(cx - halfX, cy - halfY, cx + halfX, cy + halfY)
        }
    }
}

/** iOS `MiniMap.shortestSide`: the narrowest side of the small map, in dp. */
const val MINI_MAP_SHORTEST_SIDE_DP = 44.0

/**
 * iOS `MiniMap.size(of:longestSide:)`: the longer side [longestSide], the
 * shorter in proportion but at least [MINI_MAP_SHORTEST_SIDE_DP] (a long, thin
 * map such as Taiwan stays wide enough to tap).
 */
fun miniMapSize(region: MiniMapBounds, longestSide: Double): MiniMapSize {
    val width = max(region.width, 1.0)
    val height = max(region.height, 1.0)
    return if (width >= height) {
        MiniMapSize(longestSide, max(MINI_MAP_SHORTEST_SIDE_DP, longestSide * height / width))
    } else {
        MiniMapSize(max(MINI_MAP_SHORTEST_SIDE_DP, longestSide * width / height), longestSide)
    }
}

/** iOS `MiniMapProjection`: the whole [region] fitted into [size], centred along the side it does not fill. */
class MiniMapProjection(val region: MiniMapBounds, val size: MiniMapSize) {
    /** Small-map dp per world unit. */
    val scale: Double
    /** Where the region's top-left corner lies, in dp. */
    val origin: MiniMapPoint

    init {
        val width = max(region.width, 1.0)
        val height = max(region.height, 1.0)
        scale = min(size.width / width, size.height / height)
        origin = MiniMapPoint((size.width - width * scale) / 2, (size.height - height * scale) / 2)
    }

    /** Where world [point] lies on the small map. */
    fun screenPoint(point: MiniMapPoint): MiniMapPoint =
        MiniMapPoint(origin.x + (point.x - region.minX) * scale, origin.y + (point.y - region.minY) * scale)

    /**
     * The world point under small-map [point], kept within the region (a tap
     * beside the map goes to its nearest edge); the region's centre for a
     * non-finite input or a degenerate scale.
     */
    fun worldPoint(point: MiniMapPoint): MiniMapPoint {
        if (!point.x.isFinite() || !point.y.isFinite() || !scale.isFinite() || scale <= 0.0) {
            return MiniMapPoint((region.minX + region.maxX) / 2, (region.minY + region.maxY) / 2)
        }
        val x = region.minX + (point.x - origin.x) / scale
        val y = region.minY + (point.y - origin.y) / scale
        return MiniMapPoint(x.coerceIn(region.minX, region.maxX), y.coerceIn(region.minY, region.maxY))
    }

    /** The camera's dot and fan for [pose]; `null` for non-finite or degenerate input. */
    fun cameraCone(pose: MiniMapCameraPose, arcSegments: Int = MiniMapCameraCone.DEFAULT_ARC_SEGMENTS): MiniMapCameraCone? =
        cameraCone(pose.position, pose.heading, pose.horizontalFieldOfView, pose.viewRadiusWorld, arcSegments)

    /**
     * iOS `cameraCone(at:heading:horizontalFieldOfView:viewRadiusWorld:arcSegments:)`:
     * the 3D camera's position dot and field-of-view fan projected onto this
     * small map and clipped to its bounds. Returns `null` for non-finite or
     * degenerate input.
     */
    fun cameraCone(
        position: MiniMapPoint,
        heading: Double,
        horizontalFieldOfView: Double,
        viewRadiusWorld: Double,
        arcSegments: Int = MiniMapCameraCone.DEFAULT_ARC_SEGMENTS,
    ): MiniMapCameraCone? {
        if (!position.x.isFinite() || !position.y.isFinite() ||
            !heading.isFinite() ||
            !horizontalFieldOfView.isFinite() || horizontalFieldOfView <= 0.0 ||
            !viewRadiusWorld.isFinite() || viewRadiusWorld < 0.0 ||
            !size.width.isFinite() || !size.height.isFinite() ||
            size.width <= 0.0 || size.height <= 0.0 ||
            !scale.isFinite() || scale <= 0.0
        ) return null

        val clampedWorldX = position.x.coerceIn(region.minX, region.maxX)
        val clampedWorldY = position.y.coerceIn(region.minY, region.maxY)
        val isApexClamped = clampedWorldX != position.x || clampedWorldY != position.y
        val rawApex = screenPoint(MiniMapPoint(clampedWorldX, clampedWorldY))
        if (!rawApex.x.isFinite() || !rawApex.y.isFinite()) return null
        val apex = MiniMapPoint(rawApex.x.coerceIn(0.0, size.width), rawApex.y.coerceIn(0.0, size.height))

        val bounds = MiniMapCameraCone.radiusBounds(size)
        val rawRadius = viewRadiusWorld * scale
        if (!rawRadius.isFinite() || bounds.endInclusive <= 0.0) return null
        val radius = rawRadius.coerceIn(bounds.start, bounds.endInclusive)

        val fov = horizontalFieldOfView.coerceIn(MiniMapCameraCone.MINIMUM_FIELD_OF_VIEW, MiniMapCameraCone.MAXIMUM_FIELD_OF_VIEW)
        val normalizedHeading = MiniMapCameraCone.normalizeHeading(heading)
        val segments = max(2, arcSegments)
        val halfFov = fov / 2

        val unclippedArc = ArrayList<MiniMapPoint>(segments + 1)
        val clippedArc = ArrayList<MiniMapPoint>(segments + 1)
        for (index in 0..segments) {
            val fraction = index.toDouble() / segments.toDouble()
            val angle = normalizedHeading - halfFov + fov * fraction
            // +x east (right), +y south (down); heading 0 faces north (0, -1)
            // and grows clockwise (+π/2 = east).
            val dx = sin(angle)
            val dy = -cos(angle)
            unclippedArc.add(MiniMapPoint(apex.x + radius * dx, apex.y + radius * dy))
            val reach = rayDistanceToBounds(apex, dx, dy, radius, size)
            clippedArc.add(
                MiniMapPoint(
                    (apex.x + reach * dx).coerceIn(0.0, size.width),
                    (apex.y + reach * dy).coerceIn(0.0, size.height),
                ),
            )
        }

        val rawPolygon = ArrayList<MiniMapPoint>(unclippedArc.size + 1)
        rawPolygon.add(apex)
        rawPolygon.addAll(unclippedArc)
        val polygon = clipPolygonToRect(rawPolygon, size)

        return MiniMapCameraCone(
            apex = apex,
            arcPoints = clippedArc,
            polygon = polygon,
            heading = normalizedHeading,
            fieldOfView = fov,
            radius = radius,
            isApexClamped = isApexClamped,
        )
    }
}

/**
 * Distance from [apex] (inside `0..width × 0..height`) along unit ray
 * ([dx], [dy]) before it leaves the small map, at most [maxDistance].
 */
internal fun rayDistanceToBounds(apex: MiniMapPoint, dx: Double, dy: Double, maxDistance: Double, size: MiniMapSize): Double {
    var reach = maxDistance
    if (dx > 1e-12) {
        reach = min(reach, (size.width - apex.x) / dx)
    } else if (dx < -1e-12) {
        reach = min(reach, -apex.x / dx)
    }
    if (dy > 1e-12) {
        reach = min(reach, (size.height - apex.y) / dy)
    } else if (dy < -1e-12) {
        reach = min(reach, -apex.y / dy)
    }
    return max(0.0, reach)
}

/** Sutherland-Hodgman clip of [vertices] against `0..size.width × 0..size.height`. */
fun clipPolygonToRect(vertices: List<MiniMapPoint>, size: MiniMapSize): List<MiniMapPoint> {
    fun clip(
        input: List<MiniMapPoint>,
        isInside: (MiniMapPoint) -> Boolean,
        intersect: (MiniMapPoint, MiniMapPoint) -> MiniMapPoint,
    ): List<MiniMapPoint> {
        if (input.isEmpty()) return emptyList()
        var previous = input.last()
        var previousInside = isInside(previous)
        val output = ArrayList<MiniMapPoint>(input.size + 2)
        for (current in input) {
            val currentInside = isInside(current)
            if (currentInside) {
                if (!previousInside) output.add(intersect(previous, current))
                output.add(current)
            } else if (previousInside) {
                output.add(intersect(previous, current))
            }
            previous = current
            previousInside = currentInside
        }
        return output
    }

    fun intersectX(edgeX: Double): (MiniMapPoint, MiniMapPoint) -> MiniMapPoint = { a, b ->
        val denom = b.x - a.x
        if (abs(denom) <= 1e-12) {
            MiniMapPoint(edgeX, a.y)
        } else {
            val t = ((edgeX - a.x) / denom).coerceIn(0.0, 1.0)
            MiniMapPoint(edgeX, a.y + (b.y - a.y) * t)
        }
    }

    fun intersectY(edgeY: Double): (MiniMapPoint, MiniMapPoint) -> MiniMapPoint = { a, b ->
        val denom = b.y - a.y
        if (abs(denom) <= 1e-12) {
            MiniMapPoint(a.x, edgeY)
        } else {
            val t = ((edgeY - a.y) / denom).coerceIn(0.0, 1.0)
            MiniMapPoint(a.x + (b.x - a.x) * t, edgeY)
        }
    }

    var result = vertices
    result = clip(result, { it.x >= 0.0 }, intersectX(0.0))
    result = clip(result, { it.x <= size.width }, intersectX(size.width))
    result = clip(result, { it.y >= 0.0 }, intersectY(0.0))
    result = clip(result, { it.y <= size.height }, intersectY(size.height))
    return result
}

/**
 * iOS `MiniMapCameraPose`: the 3D camera's ground focus, heading (radians
 * clockwise from north), horizontal field of view (radians) and forward sight
 * span on the ground (world units).
 */
data class MiniMapCameraPose(
    val position: MiniMapPoint,
    val heading: Double,
    val horizontalFieldOfView: Double,
    val viewRadiusWorld: Double,
) {
    companion object {
        /**
         * The pose of the Filament orbit camera ([CameraOrbitalState]); `null`
         * when a coordinate, angle or distance is non-finite or degenerate.
         *
         * The orbit's eye sits at `target − horiz·(sin yaw, −cos yaw)`, so it
         * looks along `(sin yaw, −cos yaw)` in (east, south): heading = yaw.
         * Its pitch is the eye's elevation above the horizon, so iOS's tilt
         * (0 = straight down) is `90° − pitch`. The vertical field of view is
         * [computeAdaptiveVerticalFovDegrees], the one the controller projects with.
         */
        fun fromOrbit(orbit: CameraOrbitalState): MiniMapCameraPose? {
            val width = max(orbit.viewportWidth, 1).toDouble()
            val height = max(orbit.viewportHeight, 1).toDouble()
            val aspect = width / height
            val vFov = Math.toRadians(computeAdaptiveVerticalFovDegrees(aspect))
            val tiltFromVertical = Math.toRadians(90.0 - orbit.pitchDeg)
            return fromCamera(
                targetX = orbit.targetX,
                targetZ = orbit.targetZ,
                headingRadians = Math.toRadians(orbit.yawDeg),
                verticalFieldOfView = vFov,
                tiltFromVertical = tiltFromVertical,
                distance = orbit.distance,
                aspect = aspect,
            )
        }

        /** iOS `MiniMapCameraPose.init?(camera:in:)` with world units in metres. */
        fun fromCamera(
            targetX: Double,
            targetZ: Double,
            headingRadians: Double,
            verticalFieldOfView: Double,
            tiltFromVertical: Double,
            distance: Double,
            aspect: Double,
        ): MiniMapCameraPose? {
            if (!targetX.isFinite() || !targetZ.isFinite() ||
                !headingRadians.isFinite() ||
                !distance.isFinite() || distance <= 0.0 ||
                !verticalFieldOfView.isFinite() || verticalFieldOfView <= 0.0 || verticalFieldOfView >= PI
            ) return null
            val safeAspect = if (aspect.isFinite() && aspect > 0.0) aspect else 1.0
            val hFov = 2 * atan(tan(verticalFieldOfView / 2) * safeAspect)
            if (!hFov.isFinite() || hFov <= 0.0) return null

            val rawTilt = if (tiltFromVertical.isFinite()) tiltFromVertical else 0.0
            val effectiveTilt = rawTilt.coerceIn(0.0, Math.toRadians(65.0))
            val halfV = (verticalFieldOfView / 2).coerceIn(0.05, Math.toRadians(60.0))
            val topAngle = min(effectiveTilt + halfV, Math.toRadians(78.0))
            val groundSpan = 2 * distance * sin(topAngle - effectiveTilt) / cos(topAngle)
            if (!groundSpan.isFinite() || groundSpan < 0.0) return null

            return MiniMapCameraPose(
                position = MiniMapPoint(targetX, targetZ),
                heading = MiniMapCameraCone.normalizeHeading(headingRadians),
                horizontalFieldOfView = hFov,
                viewRadiusWorld = groundSpan,
            )
        }
    }
}

/** iOS `MiniMapCameraCone`: the camera dot and clipped fan in small-map dp. */
data class MiniMapCameraCone(
    /** The camera dot, clamped inside the small map. */
    val apex: MiniMapPoint,
    /** The outer arc from the left edge of the view to the right, ray-clipped to the small map. */
    val arcPoints: List<MiniMapPoint>,
    /** The closed fan polygon clipped to the small map. */
    val polygon: List<MiniMapPoint>,
    /** Heading in `(−π, π]`. */
    val heading: Double,
    /** Clamped horizontal field of view, radians. */
    val fieldOfView: Double,
    /** Clamped fan radius, dp. */
    val radius: Double,
    /** The camera lay outside the small map's region and its dot was moved to the nearest edge. */
    val isApexClamped: Boolean,
) {
    companion object {
        const val DEFAULT_ARC_SEGMENTS = 12
        const val MINIMUM_RADIUS = 14.0
        const val MAXIMUM_LONGEST_SIDE_SHARE = 0.42
        const val MAXIMUM_SHORTEST_SIDE_SHARE = 0.65
        const val MINIMUM_FIELD_OF_VIEW = 10.0 * PI / 180.0
        const val MAXIMUM_FIELD_OF_VIEW = 160.0 * PI / 180.0

        /** A finite heading in radians brought into `(−π, π]`. */
        fun normalizeHeading(radians: Double): Double {
            var angle = radians % (2 * PI)
            if (angle > PI) {
                angle -= 2 * PI
            } else if (angle <= -PI) {
                angle += 2 * PI
            }
            return if (angle == 0.0) 0.0 else angle
        }

        /** Smallest and largest fan radius, in dp, for a small map of [size]. */
        fun radiusBounds(size: MiniMapSize): ClosedFloatingPointRange<Double> {
            val longest = max(size.width, size.height)
            val shortest = min(size.width, size.height)
            val upper = max(0.0, min(longest * MAXIMUM_LONGEST_SIDE_SHARE, shortest * MAXIMUM_SHORTEST_SIDE_SHARE))
            val lower = min(MINIMUM_RADIUS, upper)
            return lower..upper
        }
    }
}

/**
 * Straight lines from longitude/latitude to the scene's metres, fitted to the
 * stations, whose GameCore scene positions are known: `x = a·lon + b`,
 * `y(south) = c·lat + d`. The track pieces ([WorldMap.tracks]) come only in
 * longitude and latitude; over one city or island the scene's local
 * projection is near enough to this for a small map.
 */
data class LonLatToScene(val a: Double, val b: Double, val c: Double, val d: Double) {
    fun project(longitude: Double, latitude: Double): MiniMapPoint = MiniMapPoint(a * longitude + b, c * latitude + d)

    companion object {
        /**
         * Least-squares fit over the stations; `null` when fewer than two
         * stations differ in longitude and in latitude, or a slope is not finite
         * or zero (no scene positions were read).
         */
        fun fit(stations: List<StationPlace>): LonLatToScene? {
            val usable = stations.filter {
                it.longitude.isFinite() && it.latitude.isFinite() &&
                    it.sceneX.isFinite() && it.sceneZ.isFinite()
            }
            if (usable.size < 2) return null
            val x = fitLine(usable.map { it.longitude }, usable.map { it.sceneX.toDouble() }) ?: return null
            val y = fitLine(usable.map { it.latitude }, usable.map { it.sceneZ.toDouble() }) ?: return null
            return LonLatToScene(x.first, x.second, y.first, y.second)
        }

        private fun fitLine(u: List<Double>, v: List<Double>): Pair<Double, Double>? {
            val n = u.size.toDouble()
            val meanU = u.sum() / n
            val meanV = v.sum() / n
            var suu = 0.0
            var suv = 0.0
            for (i in u.indices) {
                val du = u[i] - meanU
                suu += du * du
                suv += du * (v[i] - meanV)
            }
            if (suu <= 1e-18) return null
            val slope = suv / suu
            if (!slope.isFinite() || abs(slope) < 1e-9) return null
            return slope to (meanV - slope * meanU)
        }
    }
}

/** What the 3D corner small map draws: track pieces and stations in world units, and the region round them. */
class MiniMap3DContent(
    val region: MiniMapBounds,
    /** Each track piece as x, y pairs. */
    val tracks: List<DoubleArray>,
    val stations: List<MiniMapPoint>,
) {
    val hasContent: Boolean get() = tracks.isNotEmpty() || stations.isNotEmpty()

    companion object {
        /**
         * Reads [WorldMap.tracks] (`count, lon, lat, lon, lat, …` per piece)
         * through [LonLatToScene.fit] of [stations]; depots are left out of the
         * station dots. `null` when nothing finite is left to draw.
         */
        fun from(tracks: DoubleArray, stations: List<StationPlace>): MiniMap3DContent? {
            val dots = stations.filter { !it.isDepot && it.sceneX.isFinite() && it.sceneZ.isFinite() }
                .map { MiniMapPoint(it.sceneX.toDouble(), it.sceneZ.toDouble()) }
            val projection = LonLatToScene.fit(stations)
            val pieces = ArrayList<DoubleArray>()
            if (projection != null) {
                var index = 0
                while (index < tracks.size) {
                    val count = tracks[index].toInt()
                    index += 1
                    if (count < 0 || index + count * 2 > tracks.size) break
                    val piece = DoubleArray(count * 2)
                    var finite = 0
                    repeat(count) {
                        val p = projection.project(tracks[index], tracks[index + 1])
                        index += 2
                        if (p.x.isFinite() && p.y.isFinite()) {
                            piece[finite * 2] = p.x
                            piece[finite * 2 + 1] = p.y
                            finite += 1
                        }
                    }
                    if (finite >= 2) pieces.add(if (finite == count) piece else piece.copyOf(finite * 2))
                }
            }
            val all = ArrayList<MiniMapPoint>(dots.size + pieces.sumOf { it.size / 2 })
            all.addAll(dots)
            for (piece in pieces) {
                var i = 0
                while (i < piece.size) {
                    all.add(MiniMapPoint(piece[i], piece[i + 1])); i += 2
                }
            }
            if (dots.isEmpty() && pieces.isEmpty()) return null
            val region = MiniMapBounds.enclosing(all) ?: return null
            return MiniMap3DContent(region, pieces, dots)
        }
    }
}

/** Which corner of the 3D map the small map takes. */
enum class MiniMap3DCorner { BOTTOM_START, BOTTOM_END, TOP_END }

/**
 * Where the 3D corner small map goes ([resolveMiniMap3DPlacement]); not shown
 * when [visible] is false.
 */
data class MiniMap3DPlacement(
    val visible: Boolean,
    val corner: MiniMap3DCorner = MiniMap3DCorner.BOTTOM_END,
    val horizontalMargin: Dp = 0.dp,
    val verticalMargin: Dp = 0.dp,
    /** The small map's longer side; the collapsed button ignores it. */
    val longestSide: Dp = 0.dp,
)

/** The collapsed small map's round button. */
val MINI_MAP_3D_BUTTON_SIZE_DP: Dp = 44.dp

/** Drag distance after which a touch on the small map pans instead of tapping (iOS: 4 pt). */
val MINI_MAP_3D_DRAG_THRESHOLD_DP: Dp = 4.dp

/** The smallest map side worth drawing (iOS's compact 96 pt); with less room the small map is not shown. */
val MINI_MAP_3D_MIN_LONGEST_SIDE_DP: Dp = 96.dp

/**
 * Decision 1672: where the 3D small map sits so it covers none of the HUD of
 * [AdaptiveHudPolicy]'s layout. Like iOS (decision 1648), it is hidden while a
 * train is followed and while the HUD is hidden. Otherwise:
 * - [HudLayoutMode.TABLET_FOLDABLE_DOCK]: trailing, above the bottom dock
 *   (82 dp); leading while the side card is open on the trailing side. In
 *   tabletop posture it moves to the top half, below the top HUD and above the
 *   hinge.
 * - [HudLayoutMode.PHONE_LANDSCAPE_RAIL]: leading bottom, away from the
 *   trailing rail and its panel.
 * - [HudLayoutMode.NARROW_BOTTOM_SHEET]: trailing, above the bottom dock;
 *   hidden while the bottom drawer is open (it reaches up to the top HUD).
 * In book posture the map stays inside the pane it is in. Start and end are
 * the layout's (they mirror in right-to-left languages, like the side card).
 */
fun resolveMiniMap3DPlacement(
    layoutMode: HudLayoutMode,
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
): MiniMap3DPlacement {
    if (hudHidden || isFollowingTrain) return MiniMap3DPlacement(visible = false)
    val panelOpen = activePanel != HudPanel.NONE
    val large = isLargeFontScale(fontScale)
    return when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> {
            if (panelOpen) return MiniMap3DPlacement(visible = false)
            val topReserve = when (resolveNarrowTopHudLayout(maxWidth, fontScale)) {
                NarrowTopHudLayout.SINGLE_ROW -> 64.dp
                NarrowTopHudLayout.TWO_ROW -> 116.dp
                NarrowTopHudLayout.STACKED -> if (large) 132.dp else 116.dp
            }
            val bottomReserve = if (large) 100.dp else 84.dp
            sized(
                corner = MiniMap3DCorner.BOTTOM_END,
                horizontalMargin = 12.dp,
                verticalMargin = bottomReserve,
                preferred = 132.dp,
                widthRoom = maxWidth - 24.dp,
                heightRoom = maxHeight - topReserve - bottomReserve - 8.dp,
            )
        }
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> sized(
            corner = MiniMap3DCorner.BOTTOM_START,
            horizontalMargin = 12.dp,
            verticalMargin = 12.dp,
            preferred = 120.dp,
            // The trailing rail (48 dp + margins) and, when open, its panel.
            widthRoom = maxWidth - 76.dp - (if (panelOpen) computePhoneLandscapePanelWidth(maxWidth, fontScale) else 0.dp) - 24.dp,
            heightRoom = maxHeight - 56.dp - 12.dp - 8.dp,
        )
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> {
            val singleRowTop = maxWidth >= 900.dp
            val topReserve = if (singleRowTop) 66.dp else 108.dp
            val bottomReserve = 82.dp
            if (foldPosture.isTabletop && foldPosture.hingeBoundsTopDp > 0.dp) {
                // The top half shows the scene; the dock and card sit below the hinge.
                return sized(
                    corner = MiniMap3DCorner.TOP_END,
                    horizontalMargin = 14.dp,
                    verticalMargin = topReserve,
                    preferred = 168.dp,
                    widthRoom = maxWidth - 28.dp,
                    heightRoom = foldPosture.hingeBoundsTopDp - topReserve - 10.dp,
                )
            }
            val sidePanel = if (panelOpen) computeSidePanelWidth(maxWidth, foldPosture, isRtl, fontScale) else 0.dp
            val corner = if (panelOpen) MiniMap3DCorner.BOTTOM_START else MiniMap3DCorner.BOTTOM_END
            val paneRoom = if (foldPosture.isBookMode) {
                // Leading or trailing pane of a separating vertical hinge, whichever the corner is in.
                val leadingPane = if (isRtl) maxWidth - foldPosture.hingeBoundsRightDp else foldPosture.hingeBoundsLeftDp
                val trailingPane = if (isRtl) foldPosture.hingeBoundsLeftDp else maxWidth - foldPosture.hingeBoundsRightDp
                (if (corner == MiniMap3DCorner.BOTTOM_START) leadingPane else trailingPane) - 28.dp
            } else {
                maxWidth - 28.dp - (if (panelOpen) sidePanel + 14.dp else 0.dp)
            }
            sized(
                corner = corner,
                horizontalMargin = 14.dp,
                verticalMargin = bottomReserve,
                preferred = 168.dp,
                widthRoom = paneRoom,
                heightRoom = maxHeight - topReserve - bottomReserve - 16.dp,
            )
        }
    }
}

private fun sized(
    corner: MiniMap3DCorner,
    horizontalMargin: Dp,
    verticalMargin: Dp,
    preferred: Dp,
    widthRoom: Dp,
    heightRoom: Dp,
): MiniMap3DPlacement {
    val side = minOf(preferred, widthRoom, heightRoom)
    if (side < MINI_MAP_3D_MIN_LONGEST_SIDE_DP) return MiniMap3DPlacement(visible = false)
    return MiniMap3DPlacement(
        visible = true,
        corner = corner,
        horizontalMargin = horizontalMargin,
        verticalMargin = verticalMargin,
        longestSide = side,
    )
}
