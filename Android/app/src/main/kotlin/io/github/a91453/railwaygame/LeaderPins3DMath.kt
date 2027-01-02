package io.github.a91453.railwaygame

import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

// Decision 1703 (Android port of iOS decision 1657, `YEO-3`): 3D leader-line
// station capsules with distance-stratified fades, deterministic thinning, a
// two-tier vertical stagger, leader-line crossing checks, HUD safe-area
// clipping and frame-to-frame hysteresis. Pure Kotlin values and functions
// (no Android or Compose types), so the JVM tests run them as they are; the
// numbers are `Map3DLeaderLinePinLayout.swift`'s, in dp where iOS has points.

/** What a pin stands for; a higher kind outranks a lower one and stays visible farther away. */
enum class LeaderLinePinKind {
    /** A line badge along a corridor. */
    LINE_BADGE,

    /** A local or suburban station. */
    STATION,

    /** A building, temple or scenic spot. */
    LANDMARK,

    /** An interchange or terminal several lines meet at. */
    MAJOR_HUB,
}

/** How far a pin is from the camera eye. */
enum class LeaderLineDistanceBand { NEAR, MEDIUM, FAR, CULLED }

/** Where a kind starts fading and where it is gone, in metres. */
data class LeaderLineKindFadeRange(
    val fadeStartMeters: Double,
    val maxDistanceMeters: Double,
)

/** A pin's look at one camera distance. */
data class LeaderLinePinAppearance(
    val band: LeaderLineDistanceBand,
    /** In `0.0 .. 1.0`. */
    val opacity: Double,
    /** Base (tier 0) stem height, dp. */
    val leaderHeight: Double,
    val anchorDotRadius: Double,
    val lineWidth: Double,
) {
    companion object {
        val CULLED = LeaderLinePinAppearance(LeaderLineDistanceBand.CULLED, 0.0, 0.0, 0.0, 0.0)
    }
}

/**
 * Near (`< nearTransitionEndMeters`): a short stem, 10 dp growing to 28 dp.
 * Medium: 28–34 dp at full opacity. Far (`fadeStart ..< maxDistance`): a
 * cubic smoothstep fade by kind; at or beyond `maxDistance` the pin is culled.
 */
data class LeaderLineDistanceStyle(
    val nearLeaderHeight: Double = 10.0,
    val mediumLeaderHeight: Double = 28.0,
    val farLeaderHeight: Double = 34.0,
    val nearTransitionStartMeters: Double = 120.0,
    val nearTransitionEndMeters: Double = 340.0,
    val anchorDotRadiusNear: Double = 2.5,
    val anchorDotRadiusMedium: Double = 3.0,
    val anchorDotRadiusFar: Double = 2.0,
    val leaderLineWidth: Double = 1.0,
    val minimumVisibleOpacity: Double = 0.04,
    val majorHubRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(2_600.0, 5_000.0),
    val landmarkRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(2_200.0, 4_200.0),
    val stationRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(1_100.0, 2_200.0),
    val lineBadgeRange: LeaderLineKindFadeRange = LeaderLineKindFadeRange(900.0, 1_800.0),
) {
    fun fadeRange(kind: LeaderLinePinKind): LeaderLineKindFadeRange = when (kind) {
        LeaderLinePinKind.MAJOR_HUB -> majorHubRange
        LeaderLinePinKind.LANDMARK -> landmarkRange
        LeaderLinePinKind.STATION -> stationRange
        LeaderLinePinKind.LINE_BADGE -> lineBadgeRange
    }

    /** Band, opacity and base stem of a pin of [kind] at [distanceMeters]; [LeaderLinePinAppearance.CULLED] when invalid or too far. */
    fun evaluate(distanceMeters: Double, kind: LeaderLinePinKind): LeaderLinePinAppearance {
        if (!distanceMeters.isFinite() || distanceMeters < 0.0) return LeaderLinePinAppearance.CULLED
        val range = fadeRange(kind)
        if (!range.fadeStartMeters.isFinite() || !range.maxDistanceMeters.isFinite() || range.maxDistanceMeters <= 0.0) {
            return LeaderLinePinAppearance.CULLED
        }
        val fadeStart = max(0.0, range.fadeStartMeters)
        val maxDistance = max(fadeStart, range.maxDistanceMeters)
        if (distanceMeters >= maxDistance) return LeaderLinePinAppearance.CULLED

        val nearH = nonNegativeFinite(nearLeaderHeight)
        val medH = nonNegativeFinite(mediumLeaderHeight)
        val farH = nonNegativeFinite(farLeaderHeight)
        val nearR = nonNegativeFinite(anchorDotRadiusNear)
        val medR = nonNegativeFinite(anchorDotRadiusMedium)
        val farR = nonNegativeFinite(anchorDotRadiusFar)
        val stroke = nonNegativeFinite(leaderLineWidth)

        val effectiveNearEnd = min(nonNegativeFinite(nearTransitionEndMeters), fadeStart)
        val effectiveNearStart = min(nonNegativeFinite(nearTransitionStartMeters), effectiveNearEnd)

        val band: LeaderLineDistanceBand
        val opacity: Double
        if (distanceMeters > fadeStart) {
            band = LeaderLineDistanceBand.FAR
            val t = (distanceMeters - fadeStart) / (maxDistance - fadeStart)
            opacity = (1.0 - smoothstep(t)).coerceIn(0.0, 1.0)
        } else if (distanceMeters < effectiveNearEnd) {
            band = LeaderLineDistanceBand.NEAR
            opacity = 1.0
        } else {
            band = LeaderLineDistanceBand.MEDIUM
            opacity = 1.0
        }

        val leaderHeight: Double
        val dotRadius: Double
        if (distanceMeters <= effectiveNearStart) {
            leaderHeight = nearH
            dotRadius = nearR
        } else if (distanceMeters < effectiveNearEnd) {
            val t = smoothstep((distanceMeters - effectiveNearStart) / (effectiveNearEnd - effectiveNearStart))
            leaderHeight = lerp(nearH, medH, t)
            dotRadius = lerp(nearR, medR, t)
        } else if (distanceMeters <= fadeStart) {
            if (fadeStart > effectiveNearEnd) {
                val t = smoothstep((distanceMeters - effectiveNearEnd) / (fadeStart - effectiveNearEnd))
                leaderHeight = lerp(medH, farH, t)
                dotRadius = lerp(medR, farR, t)
            } else {
                leaderHeight = medH
                dotRadius = medR
            }
        } else {
            leaderHeight = farH
            dotRadius = farR
        }
        return LeaderLinePinAppearance(band, opacity, leaderHeight, dotRadius, stroke)
    }

    private fun smoothstep(value: Double): Double {
        val t = value.coerceIn(0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private fun lerp(a: Double, b: Double, t: Double): Double = a + (b - a) * t
}

/** A point on the screen, dp from the top left, y down. */
data class LeaderPinPoint(val x: Double, val y: Double)

data class LeaderPinSize(val width: Double, val height: Double)

data class LeaderPinFrame(val x: Double, val y: Double, val width: Double, val height: Double)

/** Room the HUD takes at each screen edge, dp; `left` and `right` are screen sides, not reading direction. */
data class LeaderPinInsets(
    val top: Double = 0.0,
    val left: Double = 0.0,
    val bottom: Double = 0.0,
    val right: Double = 0.0,
)

/** A pin projected onto the screen, ready for [LeaderLinePinLayout.layout]. */
data class LeaderLinePinCandidate(
    val id: String,
    val kind: LeaderLinePinKind,
    val anchor: LeaderPinPoint,
    val distanceMeters: Double,
    val capsuleSize: LeaderPinSize,
    val priority: Double = 0.0,
    val isSelected: Boolean = false,
    val isPinned: Boolean = false,
) {
    constructor(
        id: String,
        kind: LeaderLinePinKind,
        x: Double,
        y: Double,
        distanceMeters: Double,
        capsuleWidth: Double,
        capsuleHeight: Double,
        priority: Double = 0.0,
        isSelected: Boolean = false,
        isPinned: Boolean = false,
    ) : this(
        id = id,
        kind = kind,
        anchor = LeaderPinPoint(x, y),
        distanceMeters = distanceMeters,
        capsuleSize = LeaderPinSize(capsuleWidth, capsuleHeight),
        priority = priority,
        isSelected = isSelected,
        isPinned = isPinned,
    )

    companion object {
        /**
         * A capsule's size from its title, as iOS's `MapLabelPlacement.textWidth`
         * measures: a full [fontSize] for CJK and other wide characters
         * (U+2E80 on), 0.6 of it for the rest.
         */
        fun estimateCapsuleSize(
            title: String,
            fontSize: Double = 12.0,
            badgeWidth: Double = 0.0,
            horizontalPadding: Double = 16.0,
            minWidth: Double = 44.0,
            height: Double = 24.0,
        ): LeaderPinSize {
            val safeFont = if (fontSize.isFinite() && fontSize > 0.0) fontSize else 12.0
            val safeBadge = if (badgeWidth.isFinite() && badgeWidth > 0.0) badgeWidth else 0.0
            val safePad = if (horizontalPadding.isFinite() && horizontalPadding > 0.0) horizontalPadding else 0.0
            val safeMin = if (minWidth.isFinite() && minWidth > 0.0) minWidth else 1.0
            val safeHeight = if (height.isFinite() && height > 0.0) height else 24.0
            var text = 0.0
            var i = 0
            while (i < title.length) {
                val cp = title.codePointAt(i)
                text += if (cp >= 0x2E80) safeFont else safeFont * 0.6
                i += Character.charCount(cp)
            }
            return LeaderPinSize(max(safeMin, ceil(text + safeBadge + safePad)), safeHeight)
        }
    }
}

/** A pin's place in the 3D scene (scene units are metres), projected by [LeaderLinePinLayout.projectCandidates]. */
data class LeaderLinePinWorldAnchor(
    val id: String,
    val kind: LeaderLinePinKind,
    val x: Double,
    val y: Double,
    val z: Double,
    val capsuleSize: LeaderPinSize,
    val priority: Double = 0.0,
    val isSelected: Boolean = false,
    val isPinned: Boolean = false,
)

/** Tuning of [LeaderLinePinLayout.layout]; the defaults are decision 1657's. */
data class LeaderLinePinLayoutConfig(
    val distanceStyle: LeaderLineDistanceStyle = LeaderLineDistanceStyle(),
    val horizontalGutter: Double = 6.0,
    val verticalGutter: Double = 6.0,
    /** Least stem added per stagger tier; a taller capsule plus gutter is used when larger. */
    val staggerStepHeight: Double = 36.0,
    /** `1` = base tier only, `2` = base plus one raised tier. */
    val maxStaggerTiers: Int = 2,
    val maxLeaderHeight: Double = 84.0,
    /** Half-width clearance round a stem when testing it against capsules. */
    val leaderLineClearance: Double = 2.0,
    val avoidLeaderLineCrossings: Boolean = true,
    /** Distance advantage of a pin shown last frame, against flicker on small camera moves. */
    val hysteresisDistanceMeters: Double = 45.0,
    val hysteresisPriorityBonus: Double = 0.0,
    /** A pin shown last frame stays until its opacity falls under this share of the entry threshold. */
    val hysteresisExitOpacityRatio: Double = 0.5,
    val maxVisibleCount: Int? = null,
)

data class PlacedLeaderLinePin(
    val id: String,
    val kind: LeaderLinePinKind,
    val anchor: LeaderPinPoint,
    /** Top of the stem, the capsule's bottom middle. */
    val leaderTop: LeaderPinPoint,
    val leaderHeight: Double,
    val capsuleFrame: LeaderPinFrame,
    val distanceMeters: Double,
    val distanceBand: LeaderLineDistanceBand,
    val opacity: Double,
    val anchorDotRadius: Double,
    val lineWidth: Double,
    val staggerTier: Int,
    val isSelected: Boolean,
    val isPinned: Boolean,
    /** `0` = highest. */
    val priorityRank: Int,
)

enum class LeaderLinePinCullReason {
    INVALID_GEOMETRY,
    DUPLICATE_ID,
    BEYOND_MAX_DISTANCE,
    OUTSIDE_SAFE_VIEWPORT,
    OVERLAPPED,
    CAPACITY_LIMIT,
}

data class CulledLeaderLinePin(
    val id: String,
    val kind: LeaderLinePinKind,
    val reason: LeaderLinePinCullReason,
)

data class LeaderLinePinLayoutResult(
    /** Highest priority first; paint `placed.asReversed()` back to front. */
    val placed: List<PlacedLeaderLinePin>,
    val culled: List<CulledLeaderLinePin>,
) {
    /** What to hand the next frame as `previouslyVisibleIds`. */
    val visibleIds: Set<String> get() = placed.mapTo(HashSet()) { it.id }

    companion object {
        val EMPTY = LeaderLinePinLayoutResult(emptyList(), emptyList())
    }
}

/**
 * The deterministic layout: candidates ranked by selected > pinned > kind >
 * priority > distance (less [LeaderLinePinLayoutConfig.hysteresisDistanceMeters]
 * for last frame's pins) > id, whatever order they come in; each placed at
 * its base stem or lifted one tier when that clears every placed capsule and
 * stem, inside the HUD-free rectangle; the rest culled with a reason.
 */
object LeaderLinePinLayout {
    private const val EPSILON = 1e-9

    /** Where the orbit camera's eye is, as [projectWorldPointToScreen] places it. */
    fun orbitEye(camera: CameraOrbitalState): Triple<Double, Double, Double> {
        val yawRad = Math.toRadians(camera.yawDeg)
        val pitchRad = Math.toRadians(camera.pitchDeg)
        val horiz = camera.distance * cos(pitchRad)
        return Triple(
            camera.targetX - horiz * sin(yawRad),
            camera.targetY + camera.distance * sin(pitchRad),
            camera.targetZ + horiz * cos(yawRad),
        )
    }

    /**
     * Projects [anchors] through the 3D map's right-handed orbit camera
     * ([projectWorldPointToScreen]) into dp candidates ([density] pixels per
     * dp); anchors behind the camera or not finite are left out.
     */
    fun projectCandidates(
        anchors: List<LeaderLinePinWorldAnchor>,
        camera: CameraOrbitalState,
        density: Double,
    ): List<LeaderLinePinCandidate> {
        if (anchors.isEmpty() || camera.viewportWidth <= 0 || camera.viewportHeight <= 0) return emptyList()
        if (!density.isFinite() || density <= 0.0) return emptyList()
        if (!camera.distance.isFinite() || !camera.yawDeg.isFinite() || !camera.pitchDeg.isFinite()) return emptyList()
        val (eyeX, eyeY, eyeZ) = orbitEye(camera)
        val out = ArrayList<LeaderLinePinCandidate>(anchors.size)
        for (item in anchors) {
            if (!item.x.isFinite() || !item.y.isFinite() || !item.z.isFinite()) continue
            val screen = projectWorldPointToScreen(item.x, item.y, item.z, camera) ?: continue
            if (!screen.x.isFinite() || !screen.y.isFinite()) continue
            val dx = item.x - eyeX
            val dy = item.y - eyeY
            val dz = item.z - eyeZ
            val distance = sqrt(dx * dx + dy * dy + dz * dz)
            if (!distance.isFinite() || distance < 0.0) continue
            out.add(
                LeaderLinePinCandidate(
                    id = item.id,
                    kind = item.kind,
                    anchor = LeaderPinPoint(screen.x / density, screen.y / density),
                    distanceMeters = distance,
                    capsuleSize = item.capsuleSize,
                    priority = item.priority,
                    isSelected = item.isSelected,
                    isPinned = item.isPinned,
                ),
            )
        }
        return out
    }

    /** The HUD-free rectangle, or `null` when nothing drawable is left. */
    fun safeViewportRect(viewport: LeaderPinSize, safeInsets: LeaderPinInsets): LeaderPinFrame? {
        if (!viewport.width.isFinite() || !viewport.height.isFinite()) return null
        if (viewport.width <= 0.0 || viewport.height <= 0.0) return null
        if (!safeInsets.top.isFinite() || !safeInsets.left.isFinite() ||
            !safeInsets.bottom.isFinite() || !safeInsets.right.isFinite()
        ) return null
        val left = max(0.0, safeInsets.left)
        val top = max(0.0, safeInsets.top)
        val right = max(0.0, safeInsets.right)
        val bottom = max(0.0, safeInsets.bottom)
        val width = viewport.width - left - right
        val height = viewport.height - top - bottom
        if (width <= 0.0 || height <= 0.0) return null
        return LeaderPinFrame(left, top, width, height)
    }

    fun capsulesOverlap(a: LeaderPinFrame, b: LeaderPinFrame, horizontalGutter: Double, verticalGutter: Double): Boolean {
        val hGap = nonNegativeFinite(horizontalGutter)
        val vGap = nonNegativeFinite(verticalGutter)
        val separatedHorizontally = (a.x + a.width + hGap <= b.x + EPSILON) || (b.x + b.width + hGap <= a.x + EPSILON)
        val separatedVertically = (a.y + a.height + vGap <= b.y + EPSILON) || (b.y + b.height + vGap <= a.y + EPSILON)
        return !(separatedHorizontally || separatedVertically)
    }

    /** Whether a stem at [anchorX] from [leaderTopY] to [anchorY] passes through [capsule] widened by [clearance]. */
    fun leaderLineCrossesCapsule(
        anchorX: Double,
        leaderTopY: Double,
        anchorY: Double,
        capsule: LeaderPinFrame,
        clearance: Double,
    ): Boolean {
        val pad = nonNegativeFinite(clearance)
        val minX = capsule.x - pad
        val maxX = capsule.x + capsule.width + pad
        if (!(anchorX > minX + EPSILON && anchorX < maxX - EPSILON)) return false
        val topY = min(leaderTopY, anchorY)
        val bottomY = max(leaderTopY, anchorY)
        return bottomY > capsule.y + EPSILON && topY < capsule.y + capsule.height - EPSILON
    }

    private class Ranked(
        val candidate: LeaderLinePinCandidate,
        val wasVisible: Boolean,
        val effectivePriority: Double,
        val effectiveDistance: Double,
    )

    // selected > pinned > kind > effective priority > priority > effective distance > distance > id > x > y > w > h.
    private val RANKING: Comparator<Ranked> = Comparator { l, r ->
        val a = l.candidate
        val b = r.candidate
        when {
            a.isSelected != b.isSelected -> if (a.isSelected) -1 else 1
            a.isPinned != b.isPinned -> if (a.isPinned) -1 else 1
            a.kind != b.kind -> b.kind.compareTo(a.kind)
            l.effectivePriority != r.effectivePriority -> r.effectivePriority.compareTo(l.effectivePriority)
            a.priority != b.priority -> b.priority.compareTo(a.priority)
            l.effectiveDistance != r.effectiveDistance -> l.effectiveDistance.compareTo(r.effectiveDistance)
            a.distanceMeters != b.distanceMeters -> a.distanceMeters.compareTo(b.distanceMeters)
            a.id != b.id -> a.id.compareTo(b.id)
            a.anchor.x != b.anchor.x -> a.anchor.x.compareTo(b.anchor.x)
            a.anchor.y != b.anchor.y -> a.anchor.y.compareTo(b.anchor.y)
            a.capsuleSize.width != b.capsuleSize.width -> a.capsuleSize.width.compareTo(b.capsuleSize.width)
            else -> a.capsuleSize.height.compareTo(b.capsuleSize.height)
        }
    }

    /** One deterministic layout pass. */
    fun layout(
        candidates: List<LeaderLinePinCandidate>,
        viewport: LeaderPinSize,
        safeInsets: LeaderPinInsets = LeaderPinInsets(),
        config: LeaderLinePinLayoutConfig = LeaderLinePinLayoutConfig(),
        previouslyVisibleIds: Set<String> = emptySet(),
    ): LeaderLinePinLayoutResult {
        if (candidates.isEmpty()) return LeaderLinePinLayoutResult.EMPTY

        val hGutter = nonNegativeFinite(config.horizontalGutter)
        val vGutter = nonNegativeFinite(config.verticalGutter)
        val staggerStep = nonNegativeFinite(config.staggerStepHeight)
        val maxTiers = max(1, config.maxStaggerTiers)
        val maxLeaderH = if (config.maxLeaderHeight.isFinite() && config.maxLeaderHeight > 0.0) {
            config.maxLeaderHeight
        } else {
            Double.POSITIVE_INFINITY
        }
        val lineClearance = nonNegativeFinite(config.leaderLineClearance)
        val hysteresisDist = nonNegativeFinite(config.hysteresisDistanceMeters)
        val hysteresisPrio = nonNegativeFinite(config.hysteresisPriorityBonus)
        val minEnterOpacity = clamp01(config.distanceStyle.minimumVisibleOpacity)
        val minExitOpacity = minEnterOpacity * clamp01(config.hysteresisExitOpacityRatio)
        val maxCount = config.maxVisibleCount?.let { max(0, it) }
        val safeRect = safeViewportRect(viewport, safeInsets)

        val invalid = ArrayList<LeaderLinePinCandidate>()
        val ranked = ArrayList<Ranked>(candidates.size)
        for (candidate in candidates) {
            if (!isValidCandidate(candidate)) {
                invalid.add(candidate)
                continue
            }
            val wasVisible = candidate.id in previouslyVisibleIds
            ranked.add(
                Ranked(
                    candidate = candidate,
                    wasVisible = wasVisible,
                    effectivePriority = candidate.priority + (if (wasVisible) hysteresisPrio else 0.0),
                    effectiveDistance = candidate.distanceMeters - (if (wasVisible) hysteresisDist else 0.0),
                ),
            )
        }
        ranked.sortWith(RANKING)

        val placed = ArrayList<PlacedLeaderLinePin>()
        val culled = ArrayList<CulledLeaderLinePin>()
        val seenIds = HashSet<String>(ranked.size * 2)

        for (entry in ranked) {
            val candidate = entry.candidate
            if (!seenIds.add(candidate.id)) {
                culled.add(CulledLeaderLinePin(candidate.id, candidate.kind, LeaderLinePinCullReason.DUPLICATE_ID))
                continue
            }
            val appearance = config.distanceStyle.evaluate(candidate.distanceMeters, candidate.kind)
            val threshold = if (entry.wasVisible) minExitOpacity else minEnterOpacity
            if (appearance.band == LeaderLineDistanceBand.CULLED || appearance.opacity <= 0.0 || appearance.opacity < threshold) {
                culled.add(CulledLeaderLinePin(candidate.id, candidate.kind, LeaderLinePinCullReason.BEYOND_MAX_DISTANCE))
                continue
            }
            if (maxCount != null && placed.size >= maxCount) {
                culled.add(CulledLeaderLinePin(candidate.id, candidate.kind, LeaderLinePinCullReason.CAPACITY_LIMIT))
                continue
            }
            if (safeRect == null || !pointFits(candidate.anchor, safeRect)) {
                culled.add(CulledLeaderLinePin(candidate.id, candidate.kind, LeaderLinePinCullReason.OUTSIDE_SAFE_VIEWPORT))
                continue
            }

            val step = max(staggerStep, candidate.capsuleSize.height + vGutter)
            var didPlace = false
            var sawCollision = false
            for (tier in 0 until maxTiers) {
                val leaderHeight = if (tier == 0) {
                    min(appearance.leaderHeight, maxLeaderH)
                } else {
                    val lifted = appearance.leaderHeight + tier * step
                    if (lifted > maxLeaderH) break
                    lifted
                }
                val leaderTop = LeaderPinPoint(candidate.anchor.x, candidate.anchor.y - leaderHeight)
                val capsuleFrame = LeaderPinFrame(
                    x = candidate.anchor.x - candidate.capsuleSize.width * 0.5,
                    y = leaderTop.y - candidate.capsuleSize.height,
                    width = candidate.capsuleSize.width,
                    height = candidate.capsuleSize.height,
                )
                // Overflow at the sides or the top is not cured by lifting higher.
                if (!frameFits(capsuleFrame, safeRect)) break

                var collides = false
                for (existing in placed) {
                    if (capsulesOverlap(capsuleFrame, existing.capsuleFrame, hGutter, vGutter)) {
                        collides = true
                        break
                    }
                    if (config.avoidLeaderLineCrossings) {
                        if (leaderLineCrossesCapsule(candidate.anchor.x, leaderTop.y, candidate.anchor.y, existing.capsuleFrame, lineClearance) ||
                            leaderLineCrossesCapsule(existing.anchor.x, existing.leaderTop.y, existing.anchor.y, capsuleFrame, lineClearance)
                        ) {
                            collides = true
                            break
                        }
                    }
                }
                if (!collides) {
                    placed.add(
                        PlacedLeaderLinePin(
                            id = candidate.id,
                            kind = candidate.kind,
                            anchor = candidate.anchor,
                            leaderTop = leaderTop,
                            leaderHeight = leaderHeight,
                            capsuleFrame = capsuleFrame,
                            distanceMeters = candidate.distanceMeters,
                            distanceBand = appearance.band,
                            opacity = appearance.opacity,
                            anchorDotRadius = appearance.anchorDotRadius,
                            lineWidth = appearance.lineWidth,
                            staggerTier = tier,
                            isSelected = candidate.isSelected,
                            isPinned = candidate.isPinned,
                            priorityRank = placed.size,
                        ),
                    )
                    didPlace = true
                    break
                }
                sawCollision = true
            }
            if (!didPlace) {
                culled.add(
                    CulledLeaderLinePin(
                        candidate.id,
                        candidate.kind,
                        if (sawCollision) LeaderLinePinCullReason.OVERLAPPED else LeaderLinePinCullReason.OUTSIDE_SAFE_VIEWPORT,
                    ),
                )
            }
        }

        if (invalid.isNotEmpty()) {
            invalid.sortWith(compareBy<LeaderLinePinCandidate> { it.id }.thenBy { it.kind.ordinal })
            for (item in invalid) culled.add(CulledLeaderLinePin(item.id, item.kind, LeaderLinePinCullReason.INVALID_GEOMETRY))
        }
        return LeaderLinePinLayoutResult(placed, culled)
    }

    private fun isValidCandidate(c: LeaderLinePinCandidate): Boolean =
        c.anchor.x.isFinite() && c.anchor.y.isFinite() &&
            c.distanceMeters.isFinite() && c.distanceMeters >= 0.0 &&
            c.capsuleSize.width.isFinite() && c.capsuleSize.height.isFinite() &&
            c.capsuleSize.width > 0.0 && c.capsuleSize.height > 0.0 &&
            c.priority.isFinite()

    private fun pointFits(p: LeaderPinPoint, b: LeaderPinFrame): Boolean =
        p.x >= b.x - EPSILON && p.y >= b.y - EPSILON &&
            p.x <= b.x + b.width + EPSILON && p.y <= b.y + b.height + EPSILON

    private fun frameFits(f: LeaderPinFrame, b: LeaderPinFrame?): Boolean =
        b != null &&
            f.x >= b.x - EPSILON && f.y >= b.y - EPSILON &&
            f.x + f.width <= b.x + b.width + EPSILON && f.y + f.height <= b.y + b.height + EPSILON
}

/**
 * Each station's pin kind, by the same index as [stations]: `null` for a depot
 * or a station with no finite scene position; [LeaderLinePinKind.MAJOR_HUB]
 * where [hubPieceCount] or more track pieces ([trackPieces], scene `x, z`
 * pairs as [MiniMap3DContent.tracks]) come within [hubRadiusMeters], or where
 * another station of the same name stands within [sameNameRadiusMeters] (one
 * interchange listed once per line); [LeaderLinePinKind.STATION] otherwise.
 * [StationPinClass.connectedPieces] is the priority within a kind.
 */
data class StationPinClass(val kind: LeaderLinePinKind, val connectedPieces: Int)

fun classifyStationPins(
    stations: List<StationPlace>,
    trackPieces: List<DoubleArray>,
    hubRadiusMeters: Double = 80.0,
    hubPieceCount: Int = 3,
    sameNameRadiusMeters: Double = 600.0,
): List<StationPinClass?> {
    val cell = if (hubRadiusMeters.isFinite() && hubRadiusMeters > 0.0) hubRadiusMeters else 80.0
    // Which pieces have a vertex in each cell of a `cell`-wide grid.
    val grid = HashMap<Long, MutableSet<Int>>()
    fun key(cx: Long, cz: Long): Long = (cx shl 32) xor (cz and 0xFFFF_FFFFL)
    for ((pieceIndex, piece) in trackPieces.withIndex()) {
        var i = 0
        while (i + 1 < piece.size) {
            val x = piece[i]
            val z = piece[i + 1]
            i += 2
            if (!x.isFinite() || !z.isFinite()) continue
            grid.getOrPut(key(floor(x / cell).toLong(), floor(z / cell).toLong())) { HashSet() }.add(pieceIndex)
        }
    }
    fun piecesNear(x: Double, z: Double): Int {
        val cx = floor(x / cell).toLong()
        val cz = floor(z / cell).toLong()
        val seen = HashSet<Int>()
        for (dx in -1L..1L) for (dz in -1L..1L) {
            val inCell = grid[key(cx + dx, cz + dz)] ?: continue
            for (pieceIndex in inCell) {
                if (pieceIndex in seen) continue
                val piece = trackPieces[pieceIndex]
                var i = 0
                while (i + 1 < piece.size) {
                    val ddx = piece[i] - x
                    val ddz = piece[i + 1] - z
                    i += 2
                    if (ddx * ddx + ddz * ddz <= cell * cell) {
                        seen.add(pieceIndex)
                        break
                    }
                }
            }
        }
        return seen.size
    }
    val usable = stations.map { !it.isDepot && it.sceneX.isFinite() && it.sceneY.isFinite() && it.sceneZ.isFinite() }
    val byName = HashMap<String, MutableList<Int>>()
    for ((i, s) in stations.withIndex()) {
        if (usable[i] && s.name.isNotBlank()) byName.getOrPut(s.name.trim()) { ArrayList() }.add(i)
    }
    val sameNameR2 = if (sameNameRadiusMeters.isFinite() && sameNameRadiusMeters > 0.0) {
        sameNameRadiusMeters * sameNameRadiusMeters
    } else {
        0.0
    }
    return stations.mapIndexed { i, s ->
        if (!usable[i]) return@mapIndexed null
        val pieces = piecesNear(s.sceneX.toDouble(), s.sceneZ.toDouble())
        val twin = byName[s.name.trim()]?.any { j ->
            if (j == i) return@any false
            val o = stations[j]
            val dx = (o.sceneX - s.sceneX).toDouble()
            val dz = (o.sceneZ - s.sceneZ).toDouble()
            dx * dx + dz * dz <= sameNameR2
        } == true
        StationPinClass(
            kind = if (pieces >= hubPieceCount || twin) LeaderLinePinKind.MAJOR_HUB else LeaderLinePinKind.STATION,
            connectedPieces = pieces,
        )
    }
}

/** The id a station's pin goes by (`station.<index>`), and back. */
fun stationPinId(stationIndex: Int): String = "station.$stationIndex"

fun stationIndexOfPinId(id: String): Int? =
    if (id.startsWith("station.")) id.removePrefix("station.").toIntOrNull() else null

/** How high the top HUD reaches, dp, as [resolveMiniMap3DPlacement] reserves it. */
fun topHudReserveDp(
    layoutMode: HudLayoutMode,
    narrowTopLayout: NarrowTopHudLayout,
    maxWidthDp: Float,
    fontScale: Float,
): Float {
    val large = isLargeFontScale(fontScale)
    return when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> when (narrowTopLayout) {
            NarrowTopHudLayout.SINGLE_ROW -> 64f
            NarrowTopHudLayout.TWO_ROW -> 116f
            NarrowTopHudLayout.STACKED -> if (large) 132f else 116f
        }
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> if (large) 76f else 64f
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> if (maxWidthDp >= 900f) 66f else 108f
    }
}

/** Where the 3D map's OpenStreetMap credit goes: the top start corner, under the top HUD, away from the small map's corners. */
data class OsmAttributionPlacement(val startMarginDp: Float, val topMarginDp: Float)

/** The credit's touch box height, dp (the 48 dp least touch target), which the pins keep clear of. */
const val OSM_ATTRIBUTION_HEIGHT_DP: Float = 48f

/** Decision 2564: how much lower an alert at the top starts so that the credit's words, mid-height in their box, stay in sight, dp. */
const val MAP_CREDIT_ROW_DP: Float = 40f

/** Decision 2564: the start edge's column under the credit (the compass, the photo button), which such an alert stays beside, dp. */
const val MAP_TOP_START_COLUMN_DP: Float = 68f

fun resolveOsmAttributionPlacement(
    layoutMode: HudLayoutMode,
    narrowTopLayout: NarrowTopHudLayout,
    hudHidden: Boolean,
    maxWidthDp: Float,
    fontScale: Float,
): OsmAttributionPlacement {
    val start = if (layoutMode == HudLayoutMode.TABLET_FOLDABLE_DOCK) 14f else 12f
    val top = if (hudHidden) 12f else topHudReserveDp(layoutMode, narrowTopLayout, maxWidthDp, fontScale)
    return OsmAttributionPlacement(startMarginDp = start, topMarginDp = top)
}

/**
 * The room the pins leave free at each screen edge, dp, so a capsule never
 * sits under the top HUD, the OpenStreetMap credit, the bottom dock, an open
 * panel, the phone-landscape rail or the followed train's card.
 */
fun resolveLeaderPinSafeInsets(
    layoutMode: HudLayoutMode,
    narrowTopLayout: NarrowTopHudLayout,
    activePanel: HudPanel,
    hudHidden: Boolean,
    isFollowingTrain: Boolean,
    maxWidthDp: Float,
    fontScale: Float,
    sidePanelWidthDp: Float,
    narrowDrawerMaxHeightDp: Float,
    isRtl: Boolean,
): LeaderPinInsets {
    val credit = resolveOsmAttributionPlacement(layoutMode, narrowTopLayout, hudHidden, maxWidthDp, fontScale)
    val top = (credit.topMarginDp + OSM_ATTRIBUTION_HEIGHT_DP + 6f).toDouble()
    if (hudHidden) return LeaderPinInsets(top = top, left = 12.0, bottom = 64.0, right = 12.0)
    val large = isLargeFontScale(fontScale)
    val panelOpen = activePanel != HudPanel.NONE
    val sidePanel = if (sidePanelWidthDp.isFinite()) sidePanelWidthDp.coerceAtLeast(0f) else 0f
    return when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> {
            var bottom = if (large) 100f else 84f
            if (panelOpen) bottom += (if (narrowDrawerMaxHeightDp.isFinite()) narrowDrawerMaxHeightDp.coerceAtLeast(0f) else 0f) + 8f
            if (isFollowingTrain) bottom += 120f
            LeaderPinInsets(top = top, left = 12.0, bottom = bottom.toDouble(), right = 12.0)
        }
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> {
            val trailing = 76f + (if (panelOpen) sidePanel + 12f else 0f)
            val bottom = if (isFollowingTrain) 150f else 16f
            if (isRtl) {
                LeaderPinInsets(top = top, left = trailing.toDouble(), bottom = bottom.toDouble(), right = 12.0)
            } else {
                LeaderPinInsets(top = top, left = 12.0, bottom = bottom.toDouble(), right = trailing.toDouble())
            }
        }
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> {
            val trailing = 14f + (if (panelOpen) sidePanel + 14f else 0f)
            val bottom = if (isFollowingTrain) 170f else 82f
            if (isRtl) {
                LeaderPinInsets(top = top, left = trailing.toDouble(), bottom = bottom.toDouble(), right = 14.0)
            } else {
                LeaderPinInsets(top = top, left = 14.0, bottom = bottom.toDouble(), right = trailing.toDouble())
            }
        }
    }
}

private fun nonNegativeFinite(value: Double): Double = if (value.isFinite()) max(0.0, value) else 0.0

private fun clamp01(value: Double): Double = if (value.isFinite()) value.coerceIn(0.0, 1.0) else 0.0
