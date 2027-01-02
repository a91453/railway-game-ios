package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.abs

// Decision 2006: the 3D map's compass, as iOS's decision 1997. Pure values: no
// Android view, no Compose runtime.
//
// Which way is north. The scene is x east, y up, z south, so north is −z. The
// orbit's eye stands at `target + horiz · (−sin yaw, +cos yaw)` in (x, z), so
// the camera looks along
//     f = (sin yaw, −cos yaw)
// and the right of the screen is f × up:
//     r = (cos yaw, sin yaw).
// North n = (0, −1) is then `n·r = −sin yaw` to the right and `n·f = cos yaw`
// up the screen, that is
//     atan2(−sin yaw, cos yaw) = −yaw
// clockwise from straight up. Yaw 0 faces north; yaw 90° faces east, with north
// at the left of the screen. Canvas turns clockwise for a positive angle, so
// the needle is drawn at −yaw. The small map's fan has the same yaw as its
// heading (`MiniMapCameraPose.fromOrbit`).

/** The compass's round disc, as drawn: the same as the collapsed small map's button. */
val MAP_3D_COMPASS_SIZE_DP: Dp = MINI_MAP_3D_BUTTON_SIZE_DP

/** The room it takes and answers a finger in. */
val MAP_3D_COMPASS_TOUCH_DP: Dp = touchTargetFor(MAP_3D_COMPASS_SIZE_DP)

/** What the compass shows of a camera. */
data class Map3DCompassState(
    /** The needle's angle, degrees clockwise from the top of the screen, in `(−180, 180]`. */
    val needleDegrees: Double,
    val facesNorth: Boolean,
) {
    companion object {
        /** `null` (no camera yet) and an angle that is no number are read as facing north: nothing to turn back. */
        fun of(orbit: CameraOrbitalState?): Map3DCompassState {
            val yaw = orbit?.yawDeg ?: 0.0
            return Map3DCompassState(Map3DCompassPolicy.needleDegrees(yaw), Map3DCompassPolicy.facesNorth(yaw))
        }
    }
}

object Map3DCompassPolicy {
    /** Within this of north the map counts as facing it, so that the compass does not blink there. */
    const val NORTH_TOLERANCE_DEGREES = 1.0

    /** How long the turn back takes: iOS's `MotionRule.turnNorth`, 0.24 s, slowing down. */
    const val TURN_NORTH_MILLIS = 240L

    /** [degrees] brought into `(−180, 180]`; 0 for an angle that is no number. */
    fun normalizeDegrees(degrees: Double): Double {
        if (!degrees.isFinite()) return 0.0
        var angle = degrees % 360.0
        if (angle > 180.0) {
            angle -= 360.0
        } else if (angle <= -180.0) {
            angle += 360.0
        }
        return if (angle == 0.0) 0.0 else angle // never −0.0
    }

    fun facesNorth(yawDeg: Double): Boolean = abs(normalizeDegrees(yawDeg)) <= NORTH_TOLERANCE_DEGREES

    /** Where north is on the screen: −yaw, degrees clockwise from its top (derived above). */
    fun needleDegrees(yawDeg: Double): Double = normalizeDegrees(-yawDeg)

    /** What to add to [currentYawDeg] to face north the shorter way round: 350° turns on by 10°, not back by 350°. */
    fun shortestYawDeltaToNorth(currentYawDeg: Double): Double = normalizeDegrees(-currentYawDeg)

    /** The yaw when [share] (0 to 1) of the turn from [fromYawDeg] is done; exactly 0 at its end. */
    fun yawTurningNorth(fromYawDeg: Double, share: Double): Double {
        if (!fromYawDeg.isFinite() || !share.isFinite() || share >= 1.0) return 0.0
        return fromYawDeg + shortestYawDeltaToNorth(fromYawDeg) * share.coerceAtLeast(0.0)
    }

    /**
     * The angle to turn a needle now at [fromDegrees] to, so that it points to
     * [toDegrees] the shorter way round. It may lie beyond ±180.
     */
    fun nearestTurn(fromDegrees: Double, toDegrees: Double): Double {
        if (!fromDegrees.isFinite()) return normalizeDegrees(toDegrees)
        return fromDegrees + normalizeDegrees(toDegrees - fromDegrees)
    }

    /**
     * Whether the compass is on the map: only the 3D one, turned from north.
     * Not while a train is followed (that camera is the train's), while the
     * controls are put away to look at the map ([inspectionMode]), or under
     * something that covers it ([hasBlockingSheet]).
     */
    fun shouldShowCompass(
        mode3D: Boolean,
        isFollowingTrain: Boolean,
        inspectionMode: Boolean,
        facesNorth: Boolean,
        hasBlockingSheet: Boolean,
    ): Boolean = mode3D && !isFollowingTrain && !inspectionMode && !facesNorth && !hasBlockingSheet
}

/** Where the compass's touch box goes, from the top start corner of the HUD. Not shown when [visible] is false. */
data class Map3DCompassPlacement(
    val visible: Boolean,
    val startMargin: Dp = 0.dp,
    val topMargin: Dp = 0.dp,
)

/** Room left between the compass and what stands next to it. */
private val COMPASS_GAP_DP: Dp = 4.dp

/**
 * Decision 2006: the compass stands at the start edge, under the row of the
 * place's name and the map's credit ([resolveOsmAttributionPlacement]), which
 * is itself under the clock. That column is empty in every layout but where a
 * low window brings the small map ([resolveMiniMap3DPlacement]) up to it: there
 * the compass stands beside the small map. The small map is taken at its open
 * size, so opening it does not move the compass.
 *
 * An open side panel and a book fold are always further along than either
 * place. Not shown where the window is too low for it over the dock or a
 * tabletop fold, nor while the narrow layout's drawer is open, which reaches
 * up to the top HUD.
 */
fun resolveMap3DCompassPlacement(
    layoutMode: HudLayoutMode,
    activePanel: HudPanel,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
): Map3DCompassPlacement {
    val hidden = Map3DCompassPlacement(visible = false)
    val panelOpen = activePanel != HudPanel.NONE
    if (layoutMode == HudLayoutMode.NARROW_BOTTOM_SHEET && panelOpen) return hidden
    val credit = resolveOsmAttributionPlacement(
        layoutMode = layoutMode,
        narrowTopLayout = resolveNarrowTopHudLayout(maxWidth, fontScale),
        hudHidden = false,
        maxWidthDp = maxWidth.value,
        fontScale = fontScale,
    )
    val top = (credit.topMarginDp + OSM_ATTRIBUTION_HEIGHT_DP).dp + COMPASS_GAP_DP
    val bottom = top + MAP_3D_COMPASS_TOUCH_DP

    // How far down it may reach.
    val floor = when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> maxHeight - (if (isLargeFontScale(fontScale)) 100.dp else 84.dp)
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> maxHeight - 10.dp
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> {
            val dock = maxHeight - 82.dp
            if (foldPosture.isTabletop && foldPosture.hingeBoundsTopDp > 0.dp) minOf(dock, foldPosture.hingeBoundsTopDp) else dock
        }
    }
    if (bottom + COMPASS_GAP_DP > floor) return hidden

    fun fits(start: Dp): Boolean = start + MAP_3D_COMPASS_TOUCH_DP <= maxWidth
    val start = credit.startMarginDp.dp
    val small = resolveMiniMap3DPlacement(
        layoutMode = layoutMode,
        activePanel = activePanel,
        hudHidden = false,
        isFollowingTrain = false,
        maxWidth = maxWidth,
        maxHeight = maxHeight,
        fontScale = fontScale,
        foldPosture = foldPosture,
        isRtl = isRtl,
    )
    // The open small map and its buttons fill at most a square of its longest side.
    val smallStart = if (small.corner == MiniMap3DCorner.BOTTOM_START) small.horizontalMargin else maxWidth - small.horizontalMargin - small.longestSide
    val smallTop = if (small.corner == MiniMap3DCorner.TOP_END) small.verticalMargin else maxHeight - small.verticalMargin - small.longestSide
    val sameHeight = small.visible && bottom + COMPASS_GAP_DP > smallTop && top < smallTop + small.longestSide + COMPASS_GAP_DP
    fun clearOfSmallMap(at: Dp): Boolean = !sameHeight ||
        at + MAP_3D_COMPASS_TOUCH_DP + COMPASS_GAP_DP <= smallStart || at >= smallStart + small.longestSide + COMPASS_GAP_DP

    val place = listOf(start, smallStart + small.longestSide + COMPASS_GAP_DP).firstOrNull { fits(it) && clearOfSmallMap(it) }
        ?: return hidden
    return Map3DCompassPlacement(visible = true, startMargin = place, topMargin = top)
}

/**
 * Decision 2564: the start edge's column that an alert under the 3D map's credit stays beside. In a
 * low window the compass stands past the small map, so the column is that much wider there.
 */
fun mapTopStartColumn(
    layoutMode: HudLayoutMode,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
): Dp {
    val usual = MAP_TOP_START_COLUMN_DP.dp
    val compass = resolveMap3DCompassPlacement(layoutMode, HudPanel.NONE, maxWidth, maxHeight, fontScale, foldPosture, isRtl)
    val past = compass.startMargin + MAP_3D_COMPASS_TOUCH_DP + COMPASS_GAP_DP
    return if (compass.visible && past <= maxWidth / 3) maxOf(usual, past) else usual
}
