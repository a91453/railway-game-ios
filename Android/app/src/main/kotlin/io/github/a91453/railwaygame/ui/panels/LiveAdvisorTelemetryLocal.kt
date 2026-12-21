package io.github.a91453.railwaygame.ui.panels

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.staticCompositionLocalOf
import io.github.a91453.railwaygame.LiveAdvisorTelemetry

/**
 * Decision 1741: GameCore's live advisor snapshots ([io.github.a91453.railwaygame.GameSession.advisorTelemetry])
 * for the cards deep in the panels. The state itself is provided, not its value, so
 * only the cards that read it recompose when it changes (about once a second); `null`
 * (previews, tests) leaves every card on its estimate.
 */
val LocalLiveAdvisorTelemetry = staticCompositionLocalOf<State<LiveAdvisorTelemetry?>?> { null }

/** The latest live snapshots, `null` when there are none. */
@Composable
fun liveAdvisorTelemetry(): LiveAdvisorTelemetry? = LocalLiveAdvisorTelemetry.current?.value
