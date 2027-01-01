package io.github.a91453.railwaygame

import androidx.activity.compose.BackHandler
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.flow.StateFlow

/** Decision 2559: what a load says it is doing. */
@StringRes
internal fun worldLoadText(progress: WorldLoadProgress): Int = when (progress.phase) {
    WorldLoadPhase.SAVING_FIRST -> R.string.loading_saving_first
    WorldLoadPhase.FINISHING -> R.string.loading_almost_ready
    WorldLoadPhase.OPENING -> when (progress.kind) {
        WorldLoadKind.COLD_START -> R.string.loading_game
        WorldLoadKind.SAVE -> R.string.loading_save
        WorldLoadKind.NEW_GAME -> R.string.loading_map
    }
}

/**
 * Decision 2559: the page of a cold start: what is loading, and a way out of it. The system's back
 * does what the button does, and never leaves the app from here; once the game is as good as open,
 * both wait for it.
 */
@Composable
internal fun OpeningGameCard(
    progressFlow: StateFlow<WorldLoadProgress?>,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val progress by progressFlow.collectAsStateWithLifecycle()
    // Between the last word of the load and the game's first picture there is none.
    val shown = progress ?: WorldLoadProgress(WorldLoadKind.COLD_START, phase = WorldLoadPhase.FINISHING)
    BackHandler { onCancel() }
    WorldLoadingCard(
        progress = shown,
        onCancel = onCancel,
        modifier = modifier
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp),
    )
}

/**
 * Decision 2559: over the game on the screen while a new game or a save is on its way. A dialog, so
 * that no tap, key or TalkBack focus reaches the game about to be left; its back button cancels too.
 */
@Composable
internal fun WorldLoadDialog(progressFlow: StateFlow<WorldLoadProgress?>, onCancel: () -> Unit) {
    val progress by progressFlow.collectAsStateWithLifecycle()
    val shown = progress ?: return
    Dialog(onDismissRequest = onCancel, properties = DialogProperties(dismissOnClickOutside = false)) {
        WorldLoadingCard(progress = shown, onCancel = onCancel)
    }
}

@Composable
private fun WorldLoadingCard(progress: WorldLoadProgress, onCancel: () -> Unit, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val text = stringResource(worldLoadText(progress))
    val spoken = if (progress.label.isEmpty()) text else progress.label + ". " + text
    AlongFloatingCard(modifier = modifier.widthIn(max = 420.dp).testTag("world-loading")) {
        Column(
            modifier = Modifier.verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                // One stop for TalkBack, read again as the load goes on.
                modifier = Modifier
                    .fillMaxWidth()
                    .semantics(mergeDescendants = true) {
                        liveRegion = LiveRegionMode.Polite
                        contentDescription = spoken
                    },
            ) {
                CircularProgressIndicator(color = c.accentTeal, modifier = Modifier.size(32.dp))
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (progress.label.isNotEmpty()) {
                        Text(text = progress.label, color = c.textPrimary, style = AlongTheme.typography.cardTitle)
                    }
                    Text(text = text, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                }
            }
            AlongActionButton(
                text = stringResource(R.string.action_cancel),
                style = CtaStyle.SECONDARY,
                enabled = progress.canCancel,
                modifier = Modifier.fillMaxWidth(),
                onClick = onCancel,
            )
        }
    }
}

/** Decision 2559: after the player cancelled a cold start: load again, or close the game. */
@Composable
internal fun LoadStoppedCard(onRetry: () -> Unit, onCloseGame: (() -> Unit)?, modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    AlongFloatingCard(
        modifier = modifier
            .windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp)
            .widthIn(max = 420.dp)
            .testTag("load-stopped"),
    ) {
        Column(
            modifier = Modifier.verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(
                modifier = Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    text = stringResource(R.string.loading_stopped_title),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                )
                Text(
                    text = stringResource(R.string.loading_stopped_message),
                    color = c.textSecondary,
                    style = AlongTheme.typography.bodyCompact,
                )
            }
            AlongActionButton(
                text = stringResource(R.string.loading_again_action),
                style = CtaStyle.GOLD,
                modifier = Modifier.fillMaxWidth(),
                onClick = onRetry,
            )
            if (onCloseGame != null) {
                AlongActionButton(
                    text = stringResource(R.string.action_close_game),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onCloseGame,
                )
            }
        }
    }
}
