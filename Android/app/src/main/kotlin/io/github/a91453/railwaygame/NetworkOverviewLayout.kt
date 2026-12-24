package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.ceil

// Decision 1842: how big the network overview is, what a tap does to it, and
// where the small map's two buttons go. Pure rules on `Dp`; the screens only
// read the answers.

/** The network map's three sizes: the corner small map, a panel over half the screen, the whole screen. */
enum class NetworkOverviewStage { CORNER, HALF, FULL }

/** The overview as the HUD draws it now. */
data class NetworkOverviewLayout(
    val stage: NetworkOverviewStage,
    /** Whether the window lets the player choose between half and full ([NetworkOverviewStage]). */
    val canResize: Boolean,
    /** The room for the map or a list, under the header and the tabs. */
    val bodyHeight: Dp,
)

/** The full-screen card's distance from the safe area's edges, over and under together. */
private val FULL_CARD_MARGINS = 20.dp

/** The overview's header row (48 dp buttons) and the gaps under it and under the tabs. */
private val OVERVIEW_HEADER = 48.dp + 8.dp + 8.dp

/** Below this the panel scrolls rather than squeeze the map. */
val NETWORK_OVERVIEW_MIN_BODY_DP: Dp = 160.dp

/**
 * The overview in a window. A narrow window has it in the bottom drawer,
 * which the player may make the whole screen ([fullRequested]); half-open like
 * a laptop it stays under the hinge. A phone on its side and a wide window
 * have it in the one side card every panel uses, which has one size.
 * [NetworkOverviewStage.CORNER] while [activePanel] is anything else.
 */
fun resolveNetworkOverviewLayout(
    layoutMode: HudLayoutMode,
    activePanel: HudPanel,
    fullRequested: Boolean,
    maxWidth: Dp,
    maxHeight: Dp,
    fontScale: Float = 1f,
    foldPosture: FoldPostureInfo = FoldPostureInfo(),
): NetworkOverviewLayout {
    val canResize = layoutMode == HudLayoutMode.NARROW_BOTTOM_SHEET && !foldPosture.isTabletop
    val stage = when {
        activePanel != HudPanel.NETWORK -> NetworkOverviewStage.CORNER
        canResize && fullRequested -> NetworkOverviewStage.FULL
        else -> NetworkOverviewStage.HALF
    }
    // Each card's height less its own padding (and the drawer's handle).
    val inside = when {
        stage == NetworkOverviewStage.FULL -> maxHeight - FULL_CARD_MARGINS - 20.dp
        layoutMode == HudLayoutMode.NARROW_BOTTOM_SHEET ->
            computeNarrowDrawerMaxHeight(maxWidth, maxHeight, fontScale, foldPosture) - 32.dp
        layoutMode == HudLayoutMode.PHONE_LANDSCAPE_RAIL -> computePhoneLandscapePanelMaxHeight(maxHeight) - 24.dp
        else -> computeTabletPanelMaxHeight(maxWidth, maxHeight, foldPosture) - 26.dp
    }
    // The tabs: a line of 13 sp text, its padding and underline, at least 48 dp, over a divider.
    val tabs = maxOf(MIN_TOUCH_TARGET_DP, 15.dp + 20.dp * plannedFontScale(fontScale)) + 1.dp
    return NetworkOverviewLayout(stage, canResize, (inside - OVERVIEW_HEADER - tabs).coerceAtLeast(NETWORK_OVERVIEW_MIN_BODY_DP))
}

/** The gap between the overview's rows, and between its layers' buttons. */
val NETWORK_OVERVIEW_GAP: Dp = 8.dp

/** The three layers' names at 11 sp in the widest language, and each button's own padding and edges, dp. */
private val LAYER_NAMES = 200.dp
private val LAYER_BUTTON_SIDES = 24.dp

/**
 * How many rows the layers' three buttons take in a panel [contentWidth]
 * wide: their names are never cut, they go to the next row instead.
 */
fun networkOverviewLayerRows(contentWidth: Dp, fontScale: Float): Int {
    val needed = LAYER_NAMES * plannedFontScale(fontScale) + LAYER_BUTTON_SIDES * 3 + NETWORK_OVERVIEW_GAP * 2
    return if (contentWidth <= 0.dp) 3 else ceil(needed / contentWidth).toInt().coerceIn(1, 3)
}

/**
 * Decision 1950: whether the map takes the height its layers' buttons and
 * their key leave of [bodyHeight]. Where that is less than
 * [NETWORK_OVERVIEW_MIN_BODY_DP] (a phone on its side, very large text) the
 * map is that tall and the panel scrolls.
 */
fun networkOverviewMapFills(bodyHeight: Dp, contentWidth: Dp, fontScale: Float): Boolean {
    val buttons = (MIN_TOUCH_TARGET_DP + NETWORK_OVERVIEW_GAP) * networkOverviewLayerRows(contentWidth, fontScale)
    val key = 64.dp * plannedFontScale(fontScale) + NETWORK_OVERVIEW_GAP
    return bodyHeight >= NETWORK_OVERVIEW_MIN_BODY_DP + buttons + key
}

/** What a tap on the overview does. */
data class NetworkOverviewStep(
    /** The overview after it: unchanged, or put away. */
    val stage: NetworkOverviewStage,
    /** Where the camera flies, in scene metres. */
    val flyTo: MiniMapPoint? = null,
    val selectStationIndex: Int? = null,
    val followTrainId: Long? = null,
)

/**
 * A place on the ground: the camera flies there and the overview stays. A
 * station: the same, and it is selected. A train: the overview is put away
 * and the camera follows it. Nothing for no [hit].
 */
fun networkOverviewStep(stage: NetworkOverviewStage, hit: NetworkOverviewHit?): NetworkOverviewStep = when (hit) {
    null -> NetworkOverviewStep(stage)
    is NetworkOverviewHit.Ground -> NetworkOverviewStep(stage, flyTo = MiniMapPoint(hit.x, hit.y))
    is NetworkOverviewHit.Station ->
        NetworkOverviewStep(stage, flyTo = MiniMapPoint(hit.x, hit.y), selectStationIndex = hit.stationIndex)
    is NetworkOverviewHit.Train -> NetworkOverviewStep(NetworkOverviewStage.CORNER, followTrainId = hit.trainId)
}

/** Where the open small map's close and expand buttons go. */
enum class MiniMapButtonSide {
    /** On the map: close in its top start corner, expand in its top end one. */
    INSIDE,

    /** In a column at the end of a thin, tall map: expand, and close under it. */
    BESIDE,

    /** In a row over a flat, wide map: close, then expand at the end. */
    ABOVE,
}

data class MiniMapFrame(val mapSize: MiniMapSize, val buttons: MiniMapButtonSide)

/** Both sides at least this long: two 48 dp buttons fit on the map and leave half of it to tap. */
private val BUTTONS_INSIDE_FROM = MIN_TOUCH_TARGET_DP.value * 2.0

/**
 * The open small map of [region] and its two 48 dp buttons within a square
 * of [longestSide]. A map too thin or too flat for the buttons has them
 * outside it, so they never take the place a tap flies to.
 */
fun miniMapFrame(region: MiniMapBounds, longestSide: Double): MiniMapFrame {
    val size = miniMapSize(region, longestSide)
    val beside = maxOf(longestSide - MIN_TOUCH_TARGET_DP.value, MINI_MAP_SHORTEST_SIDE_DP)
    return when {
        size.width >= BUTTONS_INSIDE_FROM && size.height >= BUTTONS_INSIDE_FROM -> MiniMapFrame(size, MiniMapButtonSide.INSIDE)
        size.width < size.height -> MiniMapFrame(size.copy(width = minOf(size.width, beside)), MiniMapButtonSide.BESIDE)
        else -> MiniMapFrame(size.copy(height = minOf(size.height, beside)), MiniMapButtonSide.ABOVE)
    }
}
