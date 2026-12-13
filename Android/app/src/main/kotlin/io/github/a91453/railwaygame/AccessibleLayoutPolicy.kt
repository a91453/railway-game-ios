package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/*
 * Decision 1406 (ANDROID-NARROW-UI-ACCESSIBILITY): pure layout rules for narrow
 * windows (320–360 dp), short landscape windows (< 420 dp tall), half-open and
 * split foldables, and large font scales (`fontScale >= 1.3f`, Android 14's
 * nonlinear scaling up to 2.0). Everything here is plain arithmetic on `Dp` and
 * `Float`, so `AccessibleLayoutPolicyTest` checks it on the JVM; the Compose
 * panels only read the answers.
 */

/** Material accessibility minimum for anything a finger taps. */
val MIN_TOUCH_TARGET_DP: Dp = 48.dp

/** From this font scale on, single-line rows wrap and side-by-side rows stack. */
const val LARGE_FONT_SCALE: Float = 1.3f

/** Highest font scale the rules plan for (Android 14+ allows up to 200%). */
const val MAX_PLANNED_FONT_SCALE: Float = 2.0f

/** Split-screen / cover-screen windows narrower than this get the stacked top HUD. */
val VERY_NARROW_WINDOW_DP: Dp = 360.dp

/** Landscape windows shorter than this squeeze the tool rail (spacing 0, then scroll). */
val SHORT_LANDSCAPE_HEIGHT_DP: Dp = 420.dp

/** Panel content width assumed when no host has said otherwise (380 dp card − padding). */
val DEFAULT_PANEL_CONTENT_WIDTH_DP: Dp = 354.dp

fun isLargeFontScale(fontScale: Float): Boolean = fontScale >= LARGE_FONT_SCALE

/** Font scale clamped to the range the rules plan for (never below 1). */
fun plannedFontScale(fontScale: Float): Float =
    if (fontScale.isNaN()) 1f else fontScale.coerceIn(1f, MAX_PLANNED_FONT_SCALE)

/**
 * Width a panel's content has, measured in "1× text" dp: a 354 dp panel at 2.0×
 * holds as much text as a 177 dp panel at 1.0×.
 */
fun effectiveTextWidth(contentWidth: Dp, fontScale: Float): Dp =
    contentWidth / plannedFontScale(fontScale)

/** Touch target for a control drawn [visualSize] big: never under 48 dp. */
fun touchTargetFor(visualSize: Dp): Dp = maxOf(visualSize, MIN_TOUCH_TARGET_DP)

/** Lines a button label may take before it ellipsizes. */
fun actionLabelMaxLines(fontScale: Float): Int = if (isLargeFontScale(fontScale)) 2 else 1

/**
 * How a panel lays out its rows for the width it was given and the user's font
 * scale. Thresholds are in effective (1×) dp, see [effectiveTextWidth].
 */
data class PanelLayoutPolicy(
    val contentWidth: Dp,
    val fontScale: Float,
    /** Two buttons side by side (Remove | Add train, Save | Autosave, Load | Delete) become a column. */
    val stackActionButtons: Boolean,
    /** Label–value and title–trailing rows put the trailing part on its own line. */
    val stackTrailingContent: Boolean,
    /** Metric tiles per row (finance, line and station 2×2 grids). */
    val metricColumns: Int,
    /** Choice tiles per row (theme, 3D quality). */
    val choiceTileColumns: Int,
    /** Max lines for titles and names that used to be single-line. */
    val titleMaxLines: Int,
    /** Max lines for subtitles, hints and spec strips that used to be one or two lines. */
    val bodyMaxLines: Int,
    val minTouchTarget: Dp = MIN_TOUCH_TARGET_DP,
) {
    val isLargeFont: Boolean get() = isLargeFontScale(fontScale)
}

/** Below this effective width two action buttons no longer fit side by side. */
val STACK_ACTIONS_BELOW_DP: Dp = 300.dp

/** Below this effective width label–value rows and the 2×2 metric grid stack. */
val STACK_ROWS_BELOW_DP: Dp = 240.dp

/** Below this effective width three choice tiles become a single column. */
val SINGLE_COLUMN_TILES_BELOW_DP: Dp = 300.dp

fun resolvePanelLayoutPolicy(contentWidth: Dp, fontScale: Float): PanelLayoutPolicy {
    val width = if (contentWidth.value.isFinite() && contentWidth > 0.dp) contentWidth else DEFAULT_PANEL_CONTENT_WIDTH_DP
    val effective = effectiveTextWidth(width, fontScale)
    val large = isLargeFontScale(fontScale)
    return PanelLayoutPolicy(
        contentWidth = width,
        fontScale = fontScale,
        stackActionButtons = effective < STACK_ACTIONS_BELOW_DP,
        stackTrailingContent = effective < STACK_ROWS_BELOW_DP,
        metricColumns = if (effective < STACK_ROWS_BELOW_DP) 1 else 2,
        choiceTileColumns = if (effective < SINGLE_COLUMN_TILES_BELOW_DP) 1 else 3,
        titleMaxLines = if (large) 3 else 1,
        bodyMaxLines = if (large) 4 else 2,
    )
}

/** How the narrow (bottom-sheet) layout arranges its top HUD. */
enum class NarrowTopHudLayout {
    /** Menu, clock + speed, finance and hide on one row (`>= 520 dp`, normal font). */
    SINGLE_ROW,

    /** Menu + clock | finance + hide, then the speed chips (`360–519 dp`, normal font). */
    TWO_ROW,

    /** Menu + clock | hide, then speed chips and finance wrapping in a flow row
     *  (`< 360 dp` split windows, or any width at `fontScale >= 1.3`). */
    STACKED,
}

fun resolveNarrowTopHudLayout(maxWidth: Dp, fontScale: Float): NarrowTopHudLayout = when {
    maxWidth < VERY_NARROW_WINDOW_DP || isLargeFontScale(fontScale) -> NarrowTopHudLayout.STACKED
    maxWidth >= 520.dp -> NarrowTopHudLayout.SINGLE_ROW
    else -> NarrowTopHudLayout.TWO_ROW
}

/** Whether the five-button portrait dock still shows its text labels (else icons with a description). */
fun portraitDockShowsLabels(maxWidth: Dp, fontScale: Float): Boolean =
    effectiveTextWidth(maxWidth, fontScale) >= 300.dp
