package io.github.a91453.railwaygame

enum class HudPanel {
    NONE, CAMERA, LINES, STATIONS, BUILD, TRAINS, FINANCE, SETTINGS,

    /** Decision 1842: the network overview, the corner small map opened out. */
    NETWORK,

    /** Decision 2034: the network's records, and the postcard of it. */
    RECORDS, POSTCARD,

    /** Decision 2223: the goals, and the opening festival's card. */
    GOALS,

    /** Decision 2314: the sights reached and the districts' local food. */
    PASSPORT,
}

/** Low-frequency UI state only. A dialog takes window focus away from the game. */
internal data class BackNavigationState(
    val windowFocused: Boolean = true,
    val imeVisible: Boolean = false,
    val hasMapDraft: Boolean = false,
    val hudHidden: Boolean = false,
    val followingTrain: Boolean = false,
    val activePanel: HudPanel = HudPanel.NONE,
    /** Decision 1842: the network overview covers the whole screen, the followed train's card with it. */
    val networkOverviewFull: Boolean = false,
    val selectedLineIndex: Int? = null,
    val selectedStationIndex: Int? = null,
    /** Decision 1862: the lines panel shows its air routes page. */
    val airRoutesOpen: Boolean = false,
    /** Decision 2034: the records were opened from the postcard. */
    val recordsOverPostcard: Boolean = false,
    /** Decision 2325: the photo mode is open over the 3D map, and whether its buttons are put away. */
    val photoModeOpen: Boolean = false,
    val photoControlsHidden: Boolean = false,
    /** Decision 2405: the followed train is driven by hand, over everything of the HUD. */
    val drivingByHand: Boolean = false,
)

internal enum class BackAction {
    CANCEL_MAP_DRAFT,
    SHOW_PHOTO_CONTROLS,
    CLOSE_PHOTO_MODE,
    STOP_DRIVING,
    SHOW_HUD,
    SHRINK_NETWORK_OVERVIEW,
    STOP_FOLLOW,
    CLOSE_LINE_DETAIL,
    CLOSE_AIR_ROUTES,
    CLOSE_STATION_DETAIL,
    BACK_TO_POSTCARD,
    CLOSE_PANEL,
}

/** Resolve a single press. A null result leaves navigation to the platform. */
internal fun resolveBackAction(state: BackNavigationState): BackAction? = with(state) {
    when {
        !windowFocused || imeVisible -> null
        hasMapDraft -> BackAction.CANCEL_MAP_DRAFT
        photoModeOpen -> if (photoControlsHidden) BackAction.SHOW_PHOTO_CONTROLS else BackAction.CLOSE_PHOTO_MODE
        drivingByHand -> BackAction.STOP_DRIVING
        hudHidden -> BackAction.SHOW_HUD
        networkOverviewFull && activePanel == HudPanel.NETWORK -> BackAction.SHRINK_NETWORK_OVERVIEW
        followingTrain -> BackAction.STOP_FOLLOW
        // Selections survive panel switches. Only the current panel can show its detail.
        activePanel == HudPanel.LINES && selectedLineIndex != null -> BackAction.CLOSE_LINE_DETAIL
        activePanel == HudPanel.LINES && airRoutesOpen -> BackAction.CLOSE_AIR_ROUTES
        activePanel == HudPanel.STATIONS && selectedStationIndex != null -> BackAction.CLOSE_STATION_DETAIL
        activePanel == HudPanel.RECORDS && recordsOverPostcard -> BackAction.BACK_TO_POSTCARD
        activePanel != HudPanel.NONE -> BackAction.CLOSE_PANEL
        else -> null
    }
}

/** Consume repeats without applying the next action exposed by recomposition. */
internal fun handleEscapeDown(action: BackAction?, repeatCount: Int, perform: (BackAction) -> Unit): Boolean {
    if (action == null) return false
    if (repeatCount == 0) perform(action)
    return true
}
