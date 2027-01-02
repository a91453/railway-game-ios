package io.github.a91453.railwaygame

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import kotlin.math.atan
import kotlin.math.tan

/**
 * Decision 1193 (ANDROID-UI-PHASE3-TABLET-FOLDABLE):
 * Responsive HUD layout regimes enforcing `ipad-layout-1120`:
 * - [NARROW_BOTTOM_SHEET]: any other `< 680.dp` width (portrait phones, Z Flip 8 portrait,
 *   cover screens, narrow split-screen / DeX windows) -> auto-degrades panels
 *   to snug `wrapContentHeight()` bottom drawers above the bottom dock.
 * - [PHONE_LANDSCAPE_RAIL]: wider than tall with `< 480.dp` compact height
 *   (phone landscape / Z Flip 8 landscape), from `480.dp` wide (decision 2575;
 *   `680.dp` before) -> trailing vertical tool rail to preserve scarce vertical
 *   viewport height.
 * - [TABLET_FOLDABLE_DOCK]: `>= 680.dp` width and `>= 480.dp` height
 *   (Galaxy Tab S12+ / S12 Ultra, Z Fold 8 4:3, Z Fold 8 Ultra 10:9, wide DeX)
 *   -> bottom floating tool dock (never side-by-side with an open panel) and a
 *   single trailing floating panel capped strictly at `min(380.dp, 45% width)`.
 */
enum class HudLayoutMode {
    NARROW_BOTTOM_SHEET,
    PHONE_LANDSCAPE_RAIL,
    TABLET_FOLDABLE_DOCK,
}

@Immutable
data class FoldPostureInfo(
    val isSeparating: Boolean = false,
    val isTabletop: Boolean = false,
    val isBookMode: Boolean = false,
    val hingeBoundsTopDp: Dp = 0.dp,
    val hingeBoundsBottomDp: Dp = 0.dp,
    val hingeBoundsLeftDp: Dp = 0.dp,
    val hingeBoundsRightDp: Dp = 0.dp,
)

@Immutable
data class CameraFramingShift(
    val shiftX: Float = 0f,
    val shiftY: Float = 0f,
)

val NARROW_WINDOW_BREAKPOINT_DP: Dp = 680.dp
val COMPACT_HEIGHT_BREAKPOINT_DP: Dp = 480.dp

/**
 * Decision 2575: a low window at least this wide, and wider than tall, is a phone held sideways. In
 * a narrower one (a split half) the rail and the narrowest panel would leave the map under 40 %.
 */
val MIN_LANDSCAPE_RAIL_WIDTH_DP: Dp = 480.dp
val MAX_SIDE_PANEL_WIDTH_DP: Dp = 380.dp
const val MAX_SIDE_PANEL_WIDTH_FRACTION: Float = 0.45f

/**
 * Decision 1406: at `fontScale >= 1.3f` a side card may grow to
 * `min(480.dp, 50% width)` so the larger text still fits, but never wider: the
 * map keeps at least half the window.
 */
val LARGE_FONT_MAX_SIDE_PANEL_WIDTH_DP: Dp = 480.dp
const val LARGE_FONT_MAX_SIDE_PANEL_WIDTH_FRACTION: Float = 0.5f

/** Narrowest side card the layouts ever draw. */
val MIN_SIDE_PANEL_WIDTH_DP: Dp = 220.dp

/**
 * Decision 1406: the narrowest side card that still reads at [fontScale]
 * (`240.dp` of 1× text). A tablet window whose capped side card is narrower
 * than this falls back to the full-width bottom drawer.
 */
fun minReadableSidePanelWidth(fontScale: Float): Dp = 240.dp * plannedFontScale(fontScale)

/**
 * Layout regime for a window. [fontScale] (decision 1406) only moves a tall,
 * wide window from the side card to the bottom drawer when the side card could
 * not hold the larger text; short landscape windows keep the rail (a bottom
 * drawer would be shorter still) and widen the card instead.
 */
fun resolveHudLayoutMode(maxWidth: Dp, maxHeight: Dp, fontScale: Float = 1f): HudLayoutMode = when {
    maxWidth >= MIN_LANDSCAPE_RAIL_WIDTH_DP && maxWidth > maxHeight && maxHeight < COMPACT_HEIGHT_BREAKPOINT_DP ->
        HudLayoutMode.PHONE_LANDSCAPE_RAIL
    maxWidth < NARROW_WINDOW_BREAKPOINT_DP -> HudLayoutMode.NARROW_BOTTOM_SHEET
    maxHeight < COMPACT_HEIGHT_BREAKPOINT_DP -> HudLayoutMode.PHONE_LANDSCAPE_RAIL
    isLargeFontScale(fontScale) &&
        computeSidePanelWidth(maxWidth, fontScale = fontScale) < minReadableSidePanelWidth(fontScale) ->
        HudLayoutMode.NARROW_BOTTOM_SHEET
    else -> HudLayoutMode.TABLET_FOLDABLE_DOCK
}

/**
 * Computes the single-side floating card width on tablet/foldable/wide windows.
 * Enforces the `ipad-layout-1120` cap `min(380.dp, maxWidth * 0.45f)` and avoids
 * crossing a separating vertical fold hinge when in book mode. At
 * `fontScale >= 1.3f` the cap becomes `min(480.dp, maxWidth * 0.5f)` (decision 1406).
 */
fun computeSidePanelWidth(
    maxWidth: Dp,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
    fontScale: Float = 1f,
): Dp {
    val capped = if (isLargeFontScale(fontScale)) {
        minOf(LARGE_FONT_MAX_SIDE_PANEL_WIDTH_DP, maxWidth * LARGE_FONT_MAX_SIDE_PANEL_WIDTH_FRACTION)
    } else {
        minOf(MAX_SIDE_PANEL_WIDTH_DP, maxWidth * MAX_SIDE_PANEL_WIDTH_FRACTION)
    }
    if (!foldPosture.isBookMode) return capped
    val trailingPaneSpace = if (isRtl) {
        foldPosture.hingeBoundsLeftDp - 24.dp
    } else {
        maxWidth - foldPosture.hingeBoundsRightDp - 24.dp
    }
    return if (trailingPaneSpace >= MIN_SIDE_PANEL_WIDTH_DP) minOf(capped, trailingPaneSpace) else capped
}

/**
 * Computes the compact-height phone-landscape side panel width so even combined
 * with the trailing vertical tool rail it never crowds the 3D scene beyond 45%
 * (50% at `fontScale >= 1.3f`, decision 1406, upper clamp 296 → 424 dp).
 * Decision 2575: under 680 dp wide the card keeps the width it has there as far
 * as the map keeps its own 45 % (200 dp beside large text), so its words still fit.
 */
fun computePhoneLandscapePanelWidth(maxWidth: Dp, fontScale: Float = 1f): Dp {
    if (maxWidth < NARROW_WINDOW_BREAKPOINT_DP) {
        val budget = if (isLargeFontScale(fontScale)) minOf(284.dp, maxWidth - 276.dp) else minOf(250.dp, maxWidth * MAX_SIDE_PANEL_WIDTH_FRACTION)
        return budget.coerceAtLeast(MIN_SIDE_PANEL_WIDTH_DP)
    }
    if (!isLargeFontScale(fontScale)) {
        val budget = minOf(MAX_SIDE_PANEL_WIDTH_DP, maxWidth * MAX_SIDE_PANEL_WIDTH_FRACTION) - 56.dp
        return budget.coerceIn(MIN_SIDE_PANEL_WIDTH_DP, 296.dp)
    }
    val budget = minOf(
        LARGE_FONT_MAX_SIDE_PANEL_WIDTH_DP,
        maxWidth * LARGE_FONT_MAX_SIDE_PANEL_WIDTH_FRACTION,
    ) - 56.dp
    return budget.coerceIn(MIN_SIDE_PANEL_WIDTH_DP, 424.dp)
}

/**
 * Decision 1406: width the panel's own content gets inside its card (card width
 * minus the card's padding, and for the bottom drawer the outer 12 dp margins).
 * Panels read it through `LocalPanelContentWidth` to pick their [PanelLayoutPolicy].
 */
fun computePanelContentWidth(layoutMode: HudLayoutMode, maxWidth: Dp, sidePanelWidth: Dp): Dp = when (layoutMode) {
    HudLayoutMode.NARROW_BOTTOM_SHEET -> (maxWidth - 24.dp - 28.dp).coerceAtLeast(120.dp)
    HudLayoutMode.PHONE_LANDSCAPE_RAIL -> (sidePanelWidth - 24.dp).coerceAtLeast(120.dp)
    HudLayoutMode.TABLET_FOLDABLE_DOCK -> (sidePanelWidth - 26.dp).coerceAtLeast(120.dp)
}

/** Decision 1842: the phone-landscape side card's max height (it scrolls inside). */
fun computePhoneLandscapePanelMaxHeight(maxHeight: Dp): Dp =
    minOf(360.dp, (maxHeight - 80.dp).coerceAtLeast(180.dp))

/** Decision 1842: how far down the wide layout's side card starts: under the top HUD, and under a tabletop hinge. */
fun computeTabletPanelTopPadding(maxWidth: Dp, foldPosture: FoldPostureInfo = FoldPostureInfo()): Dp {
    val topReserve = if (maxWidth >= 900.dp) 66.dp else 108.dp
    return if (foldPosture.isTabletop && foldPosture.hingeBoundsBottomDp > 0.dp) {
        maxOf(topReserve, foldPosture.hingeBoundsBottomDp + 10.dp)
    } else {
        topReserve
    }
}

/** Decision 1842: the wide layout's side card's max height, over the 82 dp dock (it scrolls inside). */
fun computeTabletPanelMaxHeight(maxWidth: Dp, maxHeight: Dp, foldPosture: FoldPostureInfo = FoldPostureInfo()): Dp =
    minOf(520.dp, (maxHeight - computeTabletPanelTopPadding(maxWidth, foldPosture) - 82.dp - 16.dp).coerceAtLeast(160.dp))

/** Smallest bottom drawer the narrow layout draws; it scrolls below this. */
val MIN_NARROW_DRAWER_HEIGHT_DP: Dp = 140.dp

/**
 * Decision 1406: max height of the narrow layout's bottom drawer. Keeps the
 * existing `min(420, max(58%, 180))` on ordinary phones (tabletop posture keeps
 * its hinge rule), lets large text use up to `min(520, 70%)`, and never lets the
 * drawer run under the top HUD or the bottom dock on short windows; the drawer
 * scrolls, so its last action stays reachable.
 */
fun computeNarrowDrawerMaxHeight(
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
): Dp {
    if (foldPosture.isTabletop && foldPosture.hingeBoundsBottomDp > 0.dp) {
        return (maxHeight - foldPosture.hingeBoundsBottomDp - 88.dp).coerceIn(150.dp, 380.dp)
    }
    val large = isLargeFontScale(fontScale)
    val base = if (large) {
        minOf(520.dp, (maxHeight * 0.70f).coerceAtLeast(180.dp))
    } else {
        minOf(420.dp, (maxHeight * 0.58f).coerceAtLeast(180.dp))
    }
    val topReserve = when (resolveNarrowTopHudLayout(maxWidth, fontScale)) {
        NarrowTopHudLayout.SINGLE_ROW -> 64.dp
        NarrowTopHudLayout.TWO_ROW -> 116.dp
        NarrowTopHudLayout.STACKED -> if (large) 132.dp else 116.dp
    }
    val bottomReserve = if (large) 100.dp else 84.dp
    val room = maxHeight - topReserve - bottomReserve - 8.dp
    return minOf(base, room).coerceAtLeast(MIN_NARROW_DRAWER_HEIGHT_DP)
}

/**
 * Decision 1406: spacing between the trailing rail's [itemCount] 48 dp buttons
 * in [availableHeight]. 4 dp when they fit, 0 dp when that is what makes them
 * fit; when even that is too tall (short landscape split windows) the rail
 * scrolls, see [toolRailNeedsScroll].
 */
fun computeToolRailItemSpacing(availableHeight: Dp, itemCount: Int): Dp {
    val count = itemCount.coerceAtLeast(1)
    val withGaps = MIN_TOUCH_TARGET_DP * count + 4.dp * (count - 1)
    return if (availableHeight >= withGaps) 4.dp else 0.dp
}

fun toolRailNeedsScroll(availableHeight: Dp, itemCount: Int): Boolean {
    val count = itemCount.coerceAtLeast(1)
    val spacing = computeToolRailItemSpacing(availableHeight, count)
    return availableHeight < MIN_TOUCH_TARGET_DP * count + spacing * (count - 1)
}

/**
 * Computes normalized Filament camera projection shift (`Camera.setShift`) so an
 * open side panel or bottom drawer never covers the centered landmark or tracked train.
 */
fun computeCameraFramingShift(
    layoutMode: HudLayoutMode,
    activePanel: HudPanel,
    maxWidth: Dp,
    sidePanelWidth: Dp,
    isRtl: Boolean,
): CameraFramingShift {
    if (activePanel == HudPanel.NONE) return CameraFramingShift(0f, 0f)
    if (layoutMode == HudLayoutMode.NARROW_BOTTOM_SHEET) {
        return CameraFramingShift(shiftX = 0f, shiftY = 0.14f)
    }
    val railMargin = if (layoutMode == HudLayoutMode.PHONE_LANDSCAPE_RAIL) 64f else 16f
    val coveredFraction = ((sidePanelWidth.value + railMargin) / maxWidth.value.coerceAtLeast(1f))
        .coerceIn(0f, 0.48f)
    val horizontalShift = (coveredFraction * 0.45f).coerceIn(0.08f, 0.22f)
    return CameraFramingShift(
        shiftX = if (isRtl) horizontalShift else -horizontalShift,
        shiftY = 0f,
    )
}

/**
 * Preserves full-scene horizontal FOV on portrait / narrow foldables (`aspect < 1.0`)
 * while keeping standard `42 deg` vertical FOV on `1:1`, `10:9`, `4:3`, `16:10`, and `22:9`
 * landscape/unfolded displays (`aspect >= 1.0`), eliminating jarring unfold crops.
 */
fun computeAdaptiveVerticalFovDegrees(aspect: Double): Double {
    if (!aspect.isFinite() || aspect <= 0.0) return 42.0
    if (aspect >= 1.0) return 42.0
    val halfBaseRad = Math.toRadians(21.0)
    val vFov = Math.toDegrees(2.0 * atan(tan(halfBaseRad) / aspect))
    return vFov.coerceIn(42.0, 72.0)
}

/**
 * Collects live `androidx.window.layout.FoldingFeature` posture info on real devices
 * while returning neutral [FoldPostureInfo] in Compose `@Preview` inspection mode.
 */
@Composable
fun rememberFoldPostureInfo(): FoldPostureInfo {
    if (LocalInspectionMode.current) return FoldPostureInfo()
    val context = LocalContext.current
    val activity = context.findActivity() ?: return FoldPostureInfo()
    val density = LocalDensity.current
    val posture by produceState(initialValue = FoldPostureInfo(), key1 = activity, key2 = density) {
        WindowInfoTracker.getOrCreate(activity)
            .windowLayoutInfo(activity)
            .collect { info ->
                val fold = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull()
                value = if (fold == null) {
                    FoldPostureInfo()
                } else {
                    val isTabletop = fold.state == FoldingFeature.State.HALF_OPENED &&
                        fold.orientation == FoldingFeature.Orientation.HORIZONTAL
                    val isBook = fold.isSeparating &&
                        fold.orientation == FoldingFeature.Orientation.VERTICAL
                    with(density) {
                        FoldPostureInfo(
                            isSeparating = fold.isSeparating,
                            isTabletop = isTabletop,
                            isBookMode = isBook,
                            hingeBoundsTopDp = fold.bounds.top.toDp(),
                            hingeBoundsBottomDp = fold.bounds.bottom.toDp(),
                            hingeBoundsLeftDp = fold.bounds.left.toDp(),
                            hingeBoundsRightDp = fold.bounds.right.toDp(),
                        )
                    }
                }
            }
    }
    return posture
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
