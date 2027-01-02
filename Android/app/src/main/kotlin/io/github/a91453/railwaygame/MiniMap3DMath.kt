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
         * [CameraOrbitalState.lensDegrees], the one the controller projects with.
         */
        fun fromOrbit(orbit: CameraOrbitalState): MiniMapCameraPose? {
            val width = max(orbit.viewportWidth, 1).toDouble()
            val height = max(orbit.viewportHeight, 1).toDouble()
            val aspect = width / height
            val vFov = Math.toRadians(orbit.lensDegrees(aspect))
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
    /**
     * Decision 1708: the longitude/latitude fit the track was read through;
     * the 2D map's camera is placed with it. `null` when the stations gave
     * none (then the small map is not shown over the 2D map).
     */
    val lonLat: LonLatToScene? = null,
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
            return MiniMap3DContent(region, pieces, dots, projection)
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

/** The collapsed small map's round button, as drawn. */
val MINI_MAP_3D_BUTTON_SIZE_DP: Dp = 44.dp

/** The room that button takes and answers a finger in (decision 1406's 48 dp). */
val MINI_MAP_3D_BUTTON_TOUCH_DP: Dp = touchTargetFor(MINI_MAP_3D_BUTTON_SIZE_DP)

/** Decision 2607: each side of the word on the whole network's button. */
val NETWORK_BUTTON_PADDING_DP: Dp = 12.dp

/** The longest of the three languages' words on it ("Network"), at the default font size, rounded up. */
private const val NETWORK_BUTTON_WORD_DP = 48f

/**
 * Decision 2607: whether the whole network's button says so in a word. It stands beside the collapsed
 * small map's button within the open map's [longestSide], which is kept clear of the HUD; with less
 * room, or large text, it is a round button of that one's size.
 */
fun networkButtonShowsWord(longestSide: Dp, fontScale: Float): Boolean =
    longestSide - MINI_MAP_3D_BUTTON_TOUCH_DP >= (NETWORK_BUTTON_WORD_DP * fontScale).dp + NETWORK_BUTTON_PADDING_DP * 2

/** The followed train's card: its widest in the phone-landscape layout (`PhoneLandscapeRailHudLayout`). */
val FOLLOW_CARD_MAX_WIDTH_DP: Dp = 304.dp

/**
 * How tall the followed train's card may be: its padding, gap and 48 dp button
 * row, and up to three lines of text, which grow with the font scale. Decision
 * 2405: with large text the driving button has a row of its own.
 */
fun followCardReserve(fontScale: Float): Dp =
    74.dp + 46.dp * plannedFontScale(fontScale) + if (isLargeFontScale(fontScale)) 54.dp else 0.dp

/**
 * Decision 1838: whether the small map is open. While a train is
 * followed it starts collapsed each time and [openedWhileFollowing] is the
 * player's choice for that ride alone; otherwise [saved], the choice kept
 * across launches.
 */
fun miniMap3DExpanded(isFollowingTrain: Boolean, saved: Boolean, openedWhileFollowing: Boolean): Boolean =
    if (isFollowingTrain) openedWhileFollowing else saved

/** Drag distance after which a touch on the small map pans instead of tapping (iOS: 4 pt). */
val MINI_MAP_3D_DRAG_THRESHOLD_DP: Dp = 4.dp

/**
 * Decision 1708: the base map's logo and attribution button in the 2D map's
 * leading bottom corner (4 dp margin, 23 dp tall, rounded up).
 */
val MINI_MAP_2D_BOTTOM_START_RESERVE_DP: Dp = 28.dp

/** The smallest map side worth drawing (iOS's compact 96 pt); with less room the small map is not shown. */
val MINI_MAP_3D_MIN_LONGEST_SIDE_DP: Dp = 96.dp

/**
 * Decision 1672: where the 3D small map sits so it covers none of the HUD of
 * [AdaptiveHudPolicy]'s layout. Hidden while the HUD is hidden. Otherwise:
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
 *
 * Decision 1708: over the 2D map ([map2D]) the leading bottom corner also
 * holds the base map's logo and its attribution button, so a small map there
 * sits [MINI_MAP_2D_BOTTOM_START_RESERVE_DP] higher; the other corners are
 * already above the dock.
 *
 * Decision 1838: while a train is followed it stays, collapsed at first
 * ([miniMap3DExpanded]), and keeps off the train's card as well: above the card
 * where both are at the same edge (the narrow layout; the tablet with a side
 * card open), beside it in the phone-landscape layout (above it when an open
 * panel leaves no room beside).
 *
 * Decision 1842: hidden while the network overview, the same map opened
 * out, is open.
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
    map2D: Boolean = false,
): MiniMap3DPlacement {
    if (hudHidden || activePanel == HudPanel.NETWORK) return MiniMap3DPlacement(visible = false)
    val panelOpen = activePanel != HudPanel.NONE
    val large = isLargeFontScale(fontScale)
    val followCard = if (isFollowingTrain) followCardReserve(fontScale) + 8.dp else 0.dp
    return when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> {
            if (panelOpen) return MiniMap3DPlacement(visible = false)
            val topReserve = when (resolveNarrowTopHudLayout(maxWidth, fontScale)) {
                NarrowTopHudLayout.SINGLE_ROW -> 64.dp
                NarrowTopHudLayout.TWO_ROW -> 116.dp
                NarrowTopHudLayout.STACKED -> if (large) 132.dp else 116.dp
            }
            val bottomReserve = (if (large) 100.dp else 84.dp) + followCard
            sized(
                corner = MiniMap3DCorner.BOTTOM_END,
                horizontalMargin = 12.dp,
                verticalMargin = bottomReserve,
                preferred = 132.dp,
                widthRoom = maxWidth - 24.dp,
                heightRoom = maxHeight - topReserve - bottomReserve - 8.dp,
            )
        }
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> {
            val bottom = if (map2D) 12.dp + MINI_MAP_2D_BOTTOM_START_RESERVE_DP else 12.dp
            // The trailing rail (48 dp + margins) and, when open, its panel.
            val widthRoom = maxWidth - 76.dp - (if (panelOpen) computePhoneLandscapePanelWidth(maxWidth, fontScale) else 0.dp) - 24.dp
            val besideCard = if (isFollowingTrain) FOLLOW_CARD_MAX_WIDTH_DP + 8.dp else 0.dp
            val beside = sized(
                corner = MiniMap3DCorner.BOTTOM_START,
                horizontalMargin = 12.dp + besideCard,
                verticalMargin = bottom,
                preferred = 120.dp,
                widthRoom = widthRoom - besideCard,
                heightRoom = maxHeight - 56.dp - bottom - 8.dp,
            )
            if (beside.visible || !isFollowingTrain) return beside
            sized(
                corner = MiniMap3DCorner.BOTTOM_START,
                horizontalMargin = 12.dp,
                verticalMargin = bottom + followCard,
                preferred = 120.dp,
                widthRoom = widthRoom,
                heightRoom = maxHeight - 56.dp - bottom - followCard - 8.dp,
            )
        }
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
            // The followed train's card is in the leading bottom corner, 12 dp up; the dock is trailing.
            val bottomMargin = if (corner == MiniMap3DCorner.BOTTOM_START) maxOf(bottomReserve, 12.dp + followCard) else bottomReserve
            sized(
                corner = corner,
                horizontalMargin = 14.dp,
                verticalMargin = bottomMargin,
                preferred = 168.dp,
                widthRoom = paneRoom,
                heightRoom = maxHeight - topReserve - bottomMargin - 16.dp,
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

// Decision 1708 (ANDROID-P17-MINIMAP-2D-AND-LINE-COLORS): the corner small map
// over the 2D map too, and each operated line drawn in its own colour.
//
// Line colours: GameCore gives every line's colour ([LineSummary.colorRgb])
// each second, but a line's stops only for the line whose card is open
// ([LineDetail]). The small map keeps the stops of every line it has seen
// ([withMiniMapLineStops]) and draws a coloured route through their stations;
// a line not yet seen stays the plain track underneath.
//
// 2D: the base map's camera (centre and visible half-spans in degrees) is put
// on the small map through the same [LonLatToScene] fit the track was read
// through, and a tap or drag goes back through its inverse
// ([LonLatToScene.unproject]); nothing else is kept.

/** The stops of a line as last read from its card: station indices in stop order. */
data class MiniMapLineStops(val lineId: Long, val lineName: String, val stationIndices: List<Int>)

/**
 * [known] with [detail]'s stops put in, by line id; the same map instance when
 * nothing changed, so a 1 Hz refresh of an open card redraws nothing.
 */
fun withMiniMapLineStops(known: Map<Long, MiniMapLineStops>, detail: LineDetail): Map<Long, MiniMapLineStops> {
    val entry = MiniMapLineStops(
        lineId = detail.summary.id,
        lineName = detail.summary.name,
        stationIndices = detail.stops.sortedBy { it.stopOrder }.map { it.stationIndex },
    )
    if (known[entry.lineId] == entry) return known
    return known + (entry.lineId to entry)
}

/** One line's route on the small map: its stations' scene points in stop order (world units). */
data class MiniMapLinePath(
    val lineIndex: Int,
    val lineId: Long,
    /** `0xRRGGBB`, `null` for a line with no colour of its own. */
    val colorRgb: Int?,
    val isRing: Boolean,
    val points: List<MiniMapPoint>,
)

/**
 * The coloured routes of [lines] whose stops are in [knownStops], in line
 * order (then id), so the same input always draws the same way. A line is
 * left out when its stops are unknown, were read for another line of the same
 * id (another name or stop count: another world), or fewer than two of its
 * stations have a finite scene point. Stations missing from [stations] or
 * with a non-finite point are skipped; a stop repeating the previous point is
 * dropped; a ring is closed back to its first station.
 */
fun buildMiniMapLinePaths(
    lines: List<LineSummary>,
    knownStops: Map<Long, MiniMapLineStops>,
    stations: List<StationPlace>,
): List<MiniMapLinePath> {
    if (lines.isEmpty() || knownStops.isEmpty()) return emptyList()
    val byIndex = HashMap<Int, StationPlace>(stations.size * 2)
    for (station in stations) byIndex.putIfAbsent(station.index, station)
    val paths = ArrayList<MiniMapLinePath>()
    for (line in lines.sortedWith(compareBy<LineSummary>({ it.index }, { it.id }))) {
        val stops = knownStops[line.id] ?: continue
        if (stops.lineName != line.name || stops.stationIndices.size != line.stopCount) continue
        val points = ArrayList<MiniMapPoint>(stops.stationIndices.size + 1)
        for (stationIndex in stops.stationIndices) {
            val station = byIndex[stationIndex] ?: continue
            val x = station.sceneX.toDouble()
            val y = station.sceneZ.toDouble()
            if (!x.isFinite() || !y.isFinite()) continue
            val point = MiniMapPoint(x, y)
            if (points.lastOrNull() != point) points.add(point)
        }
        if (points.size < 2) continue
        if (line.isRing && points.size >= 3 && points.first() != points.last()) points.add(points.first())
        paths.add(
            MiniMapLinePath(
                lineIndex = line.index,
                lineId = line.id,
                colorRgb = line.colorRgb.takeIf { it >= 0 }?.and(0xFFFFFF),
                isRing = line.isRing,
                points = points,
            ),
        )
    }
    return paths
}

/** WCAG relative luminance of `0xRRGGBB`. */
internal fun relativeLuminance(rgb: Int): Double {
    fun channel(shift: Int): Double {
        val v = ((rgb shr shift) and 0xFF) / 255.0
        return if (v <= 0.03928) v / 12.92 else Math.pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
}

/** Least contrast a line colour keeps against the small map's ground. */
const val MINI_MAP_LINE_MIN_CONTRAST = 2.0

/**
 * [colorRgb] as drawn on the small map: kept when it stands out from the
 * ground ([MINI_MAP_LINE_MIN_CONTRAST] against near-black in the dark theme or
 * near-white in the light one), otherwise mixed toward white (dark) or black
 * (light) in tenths until it does, so a navy line still shows at night and a
 * pale yellow one by day.
 */
fun miniMapLineDisplayRgb(colorRgb: Int, darkBackground: Boolean): Int {
    val base = colorRgb and 0xFFFFFF
    val ground = if (darkBackground) 0.015 else 0.9
    fun contrast(rgb: Int): Double {
        val l = relativeLuminance(rgb)
        return (max(l, ground) + 0.05) / (min(l, ground) + 0.05)
    }
    if (contrast(base) >= MINI_MAP_LINE_MIN_CONTRAST) return base
    val target = if (darkBackground) 0xFF else 0x00
    for (step in 1..10) {
        val t = step / 10.0
        fun mix(shift: Int): Int {
            val v = (base shr shift) and 0xFF
            return (v + (target - v) * t).let { Math.round(it).toInt() }.coerceIn(0, 255)
        }
        val mixed = (mix(16) shl 16) or (mix(8) shl 8) or mix(0)
        if (contrast(mixed) >= MINI_MAP_LINE_MIN_CONTRAST) return mixed
    }
    return if (darkBackground) 0xFFFFFF else 0x000000
}

/** A place on the 2D map, in degrees. */
data class MiniMapLatLon(val latitude: Double, val longitude: Double)

/**
 * What the 2D map shows: its centre and the half-spans of its visible area,
 * in degrees (the visible region's bounding box when the map is turned).
 */
data class MiniMap2DViewport(
    val centerLatitude: Double,
    val centerLongitude: Double,
    val halfSpanLatitude: Double,
    val halfSpanLongitude: Double,
) {
    val isUsable: Boolean
        get() = centerLatitude.isFinite() && centerLongitude.isFinite() &&
            halfSpanLatitude.isFinite() && halfSpanLongitude.isFinite() &&
            halfSpanLatitude >= 0.0 && halfSpanLongitude >= 0.0

    companion object {
        /**
         * From the visible bounds; an east edge west of the west edge crosses
         * the date line and is read 360° further on. `null` for a non-finite
         * edge or a south edge north of the north one.
         */
        fun fromBounds(south: Double, west: Double, north: Double, east: Double): MiniMap2DViewport? {
            if (!south.isFinite() || !west.isFinite() || !north.isFinite() || !east.isFinite()) return null
            if (north < south) return null
            val eastUnwrapped = if (east < west) east + 360.0 else east
            val viewport = MiniMap2DViewport(
                centerLatitude = (south + north) / 2,
                centerLongitude = (west + eastUnwrapped) / 2,
                halfSpanLatitude = (north - south) / 2,
                halfSpanLongitude = (eastUnwrapped - west) / 2,
            )
            return viewport.takeIf { it.isUsable }
        }
    }
}

/** Where the 2D map's camera goes after a touch on the small map: flown there for a tap, moved at once while dragging. */
data class MiniMap2DCameraRequest(val target: MiniMapLatLon, val animated: Boolean)

/** The 2D map's visible area on the small map, in dp, clipped to it. */
data class MiniMapViewportBox(
    val left: Double,
    val top: Double,
    val right: Double,
    val bottom: Double,
    /** The 2D map's centre, kept inside the small map. */
    val center: MiniMapPoint,
    /** Part of the visible area lay outside the small map (or it was widened to [MINIMUM_SIDE_DP]). */
    val isClamped: Boolean,
) {
    val width: Double get() = right - left
    val height: Double get() = bottom - top

    companion object {
        /** A box zoomed in this far is still drawn this big so it can be seen (iOS decision 116: 4 pt). */
        const val MINIMUM_SIDE_DP = 4.0
    }
}

/**
 * The longitude and latitude at scene [point]; `null` when the fit cannot be
 * turned back (a zero or non-finite slope) or the point is not finite.
 */
fun LonLatToScene.unproject(point: MiniMapPoint): MiniMapLatLon? {
    if (!point.x.isFinite() || !point.y.isFinite()) return null
    if (!a.isFinite() || !b.isFinite() || !c.isFinite() || !d.isFinite()) return null
    if (abs(a) < 1e-12 || abs(c) < 1e-12) return null
    val longitude = (point.x - b) / a
    val latitude = (point.y - d) / c
    if (!longitude.isFinite() || !latitude.isFinite()) return null
    return MiniMapLatLon(latitude, longitude)
}

/**
 * The place on the 2D map under small-map [point] (dp), kept within the small
 * map's region like [MiniMapProjection.worldPoint]; `null` when [toScene]
 * cannot be turned back.
 */
fun MiniMapProjection.latLonAt(point: MiniMapPoint, toScene: LonLatToScene): MiniMapLatLon? =
    toScene.unproject(worldPoint(point))

/**
 * The 2D map's [viewport] on this small map through [toScene]: its visible
 * area as a box clipped to the small map and at least [minimumSide] dp each
 * way, and its centre dot kept inside. `null` for a viewport, fit or scale
 * that is not finite.
 */
fun MiniMapProjection.viewportBox(
    viewport: MiniMap2DViewport,
    toScene: LonLatToScene,
    minimumSide: Double = MiniMapViewportBox.MINIMUM_SIDE_DP,
): MiniMapViewportBox? {
    if (!viewport.isUsable) return null
    if (!scale.isFinite() || scale <= 0.0) return null
    if (!size.width.isFinite() || !size.height.isFinite() || size.width <= 0.0 || size.height <= 0.0) return null
    val corner1 = screenPoint(
        toScene.project(viewport.centerLongitude - viewport.halfSpanLongitude, viewport.centerLatitude - viewport.halfSpanLatitude),
    )
    val corner2 = screenPoint(
        toScene.project(viewport.centerLongitude + viewport.halfSpanLongitude, viewport.centerLatitude + viewport.halfSpanLatitude),
    )
    val centre = screenPoint(toScene.project(viewport.centerLongitude, viewport.centerLatitude))
    for (v in doubleArrayOf(corner1.x, corner1.y, corner2.x, corner2.y, centre.x, centre.y)) {
        if (!v.isFinite()) return null
    }
    val rawLeft = min(corner1.x, corner2.x)
    val rawRight = max(corner1.x, corner2.x)
    val rawTop = min(corner1.y, corner2.y)
    val rawBottom = max(corner1.y, corner2.y)
    var left = rawLeft.coerceIn(0.0, size.width)
    var right = rawRight.coerceIn(0.0, size.width)
    var top = rawTop.coerceIn(0.0, size.height)
    var bottom = rawBottom.coerceIn(0.0, size.height)
    var clamped = left != rawLeft || right != rawRight || top != rawTop || bottom != rawBottom

    val side = if (minimumSide.isFinite()) max(0.0, minimumSide) else 0.0
    fun widen(lo: Double, hi: Double, extent: Double): Pair<Double, Double> {
        val want = min(side, extent)
        if (hi - lo >= want) return lo to hi
        clamped = true
        var start = (lo + hi) / 2 - want / 2
        if (start < 0.0) start = 0.0
        if (start + want > extent) start = extent - want
        return start to start + want
    }
    widen(left, right, size.width).let { left = it.first; right = it.second }
    widen(top, bottom, size.height).let { top = it.first; bottom = it.second }
    return MiniMapViewportBox(
        left = left,
        top = top,
        right = right,
        bottom = bottom,
        center = MiniMapPoint(centre.x.coerceIn(0.0, size.width), centre.y.coerceIn(0.0, size.height)),
        isClamped = clamped,
    )
}
