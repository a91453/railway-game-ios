package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/*
 * Decision 2575: what stands at the top of the map and how it keeps off what is next to it: the top
 * HUD of a phone held sideways, and under it the place's name, the map's credit and the alerts. Plain
 * arithmetic (`TopHudClearanceTest`); the HUD only reads the answers.
 */

/** The trailing tool rail of a phone held sideways, with its margins: 12 dp, 48 dp targets and room beside them. */
val TOOL_RAIL_RESERVE_DP: Dp = 76.dp

/** The money's pill in dp of 1× text: a dot and a short sum with its margins. */
private val FINANCE_PILL_DP: Dp = 120.dp

/** The sights' star beside it, which does not grow with the text. */
private val SIGHTS_TILE_DP: Dp = 54.dp

/** What the top HUD of a phone held sideways shows, and where. */
data class RailTopHud(
    /** The money and the sights at the end of the first row; otherwise they are a second row at its start. */
    val financeOnFirstRow: Boolean,
    /** The camera's places at the top end; where they have no room the settings' panel still has them. */
    val showsCameraPlaces: Boolean,
    /** Beside the clock. Put away only where an open panel leaves room for the clock alone. */
    val showsSpeeds: Boolean,
)

/**
 * Decision 2575. Widths are measured in dp of 1× text, so a wide window with large text is laid out
 * as a narrow one: at 820 dp and over everything is on one row; from 680 dp the money goes under the
 * clock; under that the camera's places give way and the money is back at the end of the row, or
 * under the clock again below 520 dp. A second row never reaches under an open panel.
 */
fun resolveRailTopHud(maxWidth: Dp, fontScale: Float, panelOpen: Boolean): RailTopHud {
    val width = effectiveTextWidth(maxWidth, fontScale)
    val places = width >= NARROW_WINDOW_BREAKPOINT_DP
    val oneRow = width >= 820.dp || (!places && width >= 520.dp)
    val besidePanel = maxWidth - TOOL_RAIL_RESERVE_DP - computePhoneLandscapePanelWidth(maxWidth, fontScale) - 24.dp
    val squeezed = panelOpen && !oneRow && besidePanel < FINANCE_PILL_DP * plannedFontScale(fontScale) + SIGHTS_TILE_DP
    return RailTopHud(
        financeOnFirstRow = oneRow || squeezed,
        showsCameraPlaces = places && !squeezed,
        showsSpeeds = !squeezed,
    )
}

/** Whether the followed train's card has room at the bottom start beside an open panel and the tool rail. */
fun railShowsFollowCard(maxWidth: Dp, fontScale: Float, panelOpen: Boolean): Boolean =
    !panelOpen || 12.dp + FOLLOW_CARD_MAX_WIDTH_DP + 8.dp <= maxWidth - 68.dp - computePhoneLandscapePanelWidth(maxWidth, fontScale)

/** How much of the window's trailing side, under the top HUD, the tool rail and an open side panel take. */
fun topTrailingReserve(layoutMode: HudLayoutMode, panelOpen: Boolean, sidePanelWidth: Dp): Dp = when (layoutMode) {
    HudLayoutMode.NARROW_BOTTOM_SHEET -> 12.dp
    HudLayoutMode.PHONE_LANDSCAPE_RAIL -> TOOL_RAIL_RESERVE_DP + if (panelOpen) sidePanelWidth else 0.dp
    HudLayoutMode.TABLET_FOLDABLE_DOCK -> 14.dp + if (panelOpen) sidePanelWidth + 8.dp else 0.dp
}

/** Where the place's name and the map's credit stand, on one line under the top HUD. */
data class MapCaptionRow(
    val start: Dp,
    /** The most the two take together; never under the tool rail or a panel. */
    val maxWidth: Dp,
    /** The most the name takes; `null` where it has no room or something else is being said there. */
    val placeMaxWidth: Dp?,
)

/** Between the name and the credit. */
val MAP_CAPTION_GAP_DP: Dp = 6.dp

/** The shortest name's pill worth showing, in dp of 1× text: three or four signs. */
private val PLACE_MIN_DP: Dp = 52.dp

/** The credit's shortest text, "© OpenStreetMap" at 10 sp, in dp of 1× text, and its margins. */
private val CREDIT_TEXT_DP: Dp = 84.dp
private val CREDIT_MARGINS_DP: Dp = 12.dp

/**
 * Decision 2575, as iOS's decision 2558: the credit comes first, the name takes what is left, and
 * goes while an alert stands on its line. [trailingReserve] is [topTrailingReserve];
 * [secondRowWidth] the top HUD's second row, which is on this line; [hasCredit] is false on the
 * 2D map, which writes its own.
 */
fun resolveMapCaptionRow(
    maxWidth: Dp,
    fontScale: Float,
    startMargin: Dp,
    secondRowWidth: Dp,
    trailingReserve: Dp,
    hasCredit: Boolean,
    alertOnThisLine: Boolean = false,
): MapCaptionRow {
    val start = startMargin + mapCaptionShift(secondRowWidth)
    val room = (maxWidth - start - trailingReserve).coerceAtLeast(MIN_TOUCH_TARGET_DP)
    val scale = plannedFontScale(fontScale)
    val left = if (hasCredit) room - CREDIT_TEXT_DP * scale - CREDIT_MARGINS_DP - MAP_CAPTION_GAP_DP else room
    val place = minOf(maxWidth * 0.28f, 160.dp, left)
    return MapCaptionRow(start, room, place.takeIf { !alertOnThisLine && it >= PLACE_MIN_DP * scale })
}

/**
 * Decision 2564: how far the place's name and the credit move along their line when the top HUD
 * has a second row at its start (a phone held sideways), which would cover them.
 */
internal fun mapCaptionShift(secondRowWidth: Dp): Dp = if (secondRowWidth > 0.dp) secondRowWidth + 6.dp else 0.dp

/** An alert at the top beside an open panel is never squeezed narrower than this; there it waits for the panel to close. */
val TOP_BANNER_MIN_WIDTH_DP: Dp = 200.dp

/** The insolvency banner's trailing margin: clear of the tool rail, and of an open panel; `null` where that leaves it no room. */
fun insolvencyBannerEndPadding(layoutMode: HudLayoutMode, maxWidth: Dp, start: Dp, panelOpen: Boolean, sidePanelWidth: Dp): Dp? {
    val end = maxOf(16.dp, topTrailingReserve(layoutMode, panelOpen, sidePanelWidth))
    return end.takeIf { maxWidth - start - it >= TOP_BANNER_MIN_WIDTH_DP }
}
