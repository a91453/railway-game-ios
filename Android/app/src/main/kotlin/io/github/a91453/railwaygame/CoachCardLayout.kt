package io.github.a91453.railwaygame

import androidx.compose.runtime.Immutable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp

/** Decision 2559: where the coach's card goes, measured inside the safe area (system bars and cutouts already taken off). */
@Immutable
data class CoachCardPlacement(
    val start: Dp,
    val end: Dp,
    val bottom: Dp,
    val maxWidth: Dp,
    /** The card scrolls inside when its text needs more. */
    val maxHeight: Dp,
    /** The button under the text and not beside it, where beside it the text would have too little room. */
    val stacksButton: Boolean,
    /** Decision 2575: false where nothing readable fits; the card comes back once there is room, and is not taken as read. */
    val visible: Boolean = true,
)

/** Under this much room, in dp of 1× text, the button goes under the text. */
private val COACH_SIDE_BY_SIDE_MIN_DP: Dp = 300.dp
private val COACH_MIN_WIDTH_DP: Dp = 240.dp
private val COACH_MIN_HEIGHT_DP: Dp = 96.dp

/**
 * Decision 2559: the coach's card at the bottom of the bare map, clear of what else is there.
 *
 * - [HudLayoutMode.NARROW_BOTTOM_SHEET]: over the dock, and over the followed train's card.
 * - [HudLayoutMode.PHONE_LANDSCAPE_RAIL]: there is no dock, so down at the edge, where the height
 *   is; between the small map (or the followed train's card) and the trailing tool rail.
 * - [HudLayoutMode.TABLET_FOLDABLE_DOCK]: over the dock, and over the followed train's card.
 */
fun resolveCoachCardPlacement(
    layoutMode: HudLayoutMode,
    isFollowingTrain: Boolean,
    map2D: Boolean,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
): CoachCardPlacement {
    val large = isLargeFontScale(fontScale)
    val followCard = if (isFollowingTrain) followCardReserve(fontScale) + 8.dp else 0.dp
    val start: Dp
    val end: Dp
    val bottom: Dp
    val top: Dp
    when (layoutMode) {
        HudLayoutMode.NARROW_BOTTOM_SHEET -> {
            start = 16.dp
            end = 16.dp
            bottom = (if (large) 104.dp else 88.dp) + followCard
            top = when (resolveNarrowTopHudLayout(maxWidth, fontScale)) {
                NarrowTopHudLayout.SINGLE_ROW -> 64.dp
                NarrowTopHudLayout.TWO_ROW -> 116.dp
                NarrowTopHudLayout.STACKED -> if (large) 132.dp else 116.dp
            }
        }
        HudLayoutMode.PHONE_LANDSCAPE_RAIL -> {
            end = 76.dp
            // The small map is 120 dp at most; while a train is followed it is a 48 dp button beside the train's card.
            start = if (isFollowingTrain) {
                val besideTrain = 12.dp + FOLLOW_CARD_MAX_WIDTH_DP + 8.dp
                // In the narrowest windows the words need the room more than the button's clear edge.
                minOf(besideTrain + 56.dp, maxWidth - end - COACH_MIN_WIDTH_DP).coerceAtLeast(besideTrain)
            } else {
                12.dp + 120.dp + 8.dp
            }
            bottom = 12.dp + if (map2D) MINI_MAP_2D_BOTTOM_START_RESERVE_DP else 0.dp
            top = if (large) 76.dp else 64.dp
        }
        HudLayoutMode.TABLET_FOLDABLE_DOCK -> {
            start = 16.dp
            end = 16.dp
            bottom = if (isFollowingTrain) maxOf(88.dp, 12.dp + followCard) else 88.dp
            top = if (maxWidth >= 900.dp) 66.dp else 108.dp
        }
    }
    val widest = if (large) 560.dp else 420.dp
    val width = minOf(widest, (maxWidth - start - end).coerceAtLeast(0.dp))
    return CoachCardPlacement(
        start = start,
        end = end,
        bottom = bottom,
        maxWidth = widest,
        maxHeight = (maxHeight - top - bottom - 8.dp).coerceAtLeast(COACH_MIN_HEIGHT_DP),
        visible = maxWidth - start - end >= COACH_MIN_WIDTH_DP,
        stacksButton = width / plannedFontScale(fontScale) < COACH_SIDE_BY_SIDE_MIN_DP,
    )
}
