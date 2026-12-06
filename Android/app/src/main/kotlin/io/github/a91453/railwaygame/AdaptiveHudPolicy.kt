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
 * - [NARROW_BOTTOM_SHEET]: `< 680.dp` width (portrait phones, Z Flip 8 portrait,
 *   cover screens, narrow split-screen / DeX windows) -> auto-degrades panels
 *   to snug `wrapContentHeight()` bottom drawers above the bottom dock.
 * - [PHONE_LANDSCAPE_RAIL]: `>= 680.dp` width with `< 480.dp` compact height
 *   (phone landscape / Z Flip 8 landscape) -> trailing vertical tool rail to
 *   preserve scarce vertical viewport height.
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
val MAX_SIDE_PANEL_WIDTH_DP: Dp = 380.dp
const val MAX_SIDE_PANEL_WIDTH_FRACTION: Float = 0.45f

fun resolveHudLayoutMode(maxWidth: Dp, maxHeight: Dp): HudLayoutMode = when {
    maxWidth < NARROW_WINDOW_BREAKPOINT_DP -> HudLayoutMode.NARROW_BOTTOM_SHEET
    maxHeight < COMPACT_HEIGHT_BREAKPOINT_DP -> HudLayoutMode.PHONE_LANDSCAPE_RAIL
    else -> HudLayoutMode.TABLET_FOLDABLE_DOCK
}

/**
 * Computes the single-side floating card width on tablet/foldable/wide windows.
 * Enforces the `ipad-layout-1120` cap `min(380.dp, maxWidth * 0.45f)` and avoids
 * crossing a separating vertical fold hinge when in book mode.
 */
fun computeSidePanelWidth(
    maxWidth: Dp,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
    isRtl: Boolean = false,
): Dp {
    val capped = minOf(MAX_SIDE_PANEL_WIDTH_DP, maxWidth * MAX_SIDE_PANEL_WIDTH_FRACTION)
    if (!foldPosture.isBookMode) return capped
    val trailingPaneSpace = if (isRtl) {
        foldPosture.hingeBoundsLeftDp - 24.dp
    } else {
        maxWidth - foldPosture.hingeBoundsRightDp - 24.dp
    }
    return if (trailingPaneSpace >= 220.dp) minOf(capped, trailingPaneSpace) else capped
}

/**
 * Computes the compact-height phone-landscape side panel width so even combined
 * with the trailing vertical tool rail it never crowds the 3D scene beyond 45%.
 */
fun computePhoneLandscapePanelWidth(maxWidth: Dp): Dp {
    val budget = minOf(MAX_SIDE_PANEL_WIDTH_DP, maxWidth * MAX_SIDE_PANEL_WIDTH_FRACTION) - 56.dp
    return budget.coerceIn(220.dp, 296.dp)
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
