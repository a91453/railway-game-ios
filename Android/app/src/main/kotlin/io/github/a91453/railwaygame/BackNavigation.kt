package io.github.a91453.railwaygame

enum class HudPanel { NONE, CAMERA, LINES, STATIONS, BUILD, TRAINS, FINANCE, SETTINGS }

/** Low-frequency UI state only. A dialog takes window focus away from the game. */
internal data class BackNavigationState(
    val windowFocused: Boolean = true,
    val imeVisible: Boolean = false,
    val hasMapDraft: Boolean = false,
    val hudHidden: Boolean = false,
    val followingTrain: Boolean = false,
    val activePanel: HudPanel = HudPanel.NONE,
    val selectedLineIndex: Int? = null,
    val selectedStationIndex: Int? = null,
)

internal enum class BackAction {
    CANCEL_MAP_DRAFT,
    SHOW_HUD,
    STOP_FOLLOW,
    CLOSE_LINE_DETAIL,
    CLOSE_STATION_DETAIL,
    CLOSE_PANEL,
}

/** Resolve a single press. A null result leaves navigation to the platform. */
internal fun resolveBackAction(state: BackNavigationState): BackAction? = with(state) {
    when {
        !windowFocused || imeVisible -> null
        hasMapDraft -> BackAction.CANCEL_MAP_DRAFT
        hudHidden -> BackAction.SHOW_HUD
        followingTrain -> BackAction.STOP_FOLLOW
        // Selections survive panel switches. Only the current panel can show its detail.
        activePanel == HudPanel.LINES && selectedLineIndex != null -> BackAction.CLOSE_LINE_DETAIL
        activePanel == HudPanel.STATIONS && selectedStationIndex != null -> BackAction.CLOSE_STATION_DETAIL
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
