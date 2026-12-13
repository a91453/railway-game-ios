package io.github.a91453.railwaygame.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import io.github.a91453.railwaygame.DEFAULT_PANEL_CONTENT_WIDTH_DP
import io.github.a91453.railwaygame.PanelLayoutPolicy
import io.github.a91453.railwaygame.resolvePanelLayoutPolicy

/**
 * Decision 1406: content width the HUD host gave the open panel
 * (`computePanelContentWidth`). Panels shown outside the HUD (mockups,
 * previews) fall back to a 380 dp card's content width.
 */
val LocalPanelContentWidth = staticCompositionLocalOf<Dp> { DEFAULT_PANEL_CONTENT_WIDTH_DP }

/** The [PanelLayoutPolicy] for the current panel width and the user's font scale. */
@Composable
fun rememberPanelLayoutPolicy(): PanelLayoutPolicy {
    val width = LocalPanelContentWidth.current
    val fontScale = LocalDensity.current.fontScale
    return remember(width, fontScale) { resolvePanelLayoutPolicy(width, fontScale) }
}
