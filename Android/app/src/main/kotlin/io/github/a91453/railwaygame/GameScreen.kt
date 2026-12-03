package io.github.a91453.railwaygame

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.util.Locale

@Composable
fun GameScreen(session: GameSession) {
    val state by session.state.collectAsStateWithLifecycle()
    val frame by session.frame.collectAsStateWithLifecycle()
    val speed by session.speed.collectAsStateWithLifecycle()

    Box(Modifier.fillMaxSize()) {
        when (val current = state) {
            SessionState.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            is SessionState.Failed -> Text(
                stringResource(R.string.load_failed, current.reason),
                Modifier.align(Alignment.Center).padding(24.dp),
                color = MaterialTheme.colorScheme.error,
            )
            is SessionState.Running -> {
                TrainMap(current.map, frame, dark = isSystemInDarkTheme(), modifier = Modifier.fillMaxSize())
                frame?.let { Status(it, speed, session::setSpeed, Modifier.align(Alignment.TopStart)) }
            }
        }
    }
}

@Composable
private fun Status(frame: WorldFrame, speed: Speed, onSpeed: (Speed) -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier.safeDrawingPadding().padding(12.dp).testTag("status"),
        shape = MaterialTheme.shapes.large,
        tonalElevation = 3.dp,
        shadowElevation = 3.dp,
    ) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val day = frame.seconds / 86_400 + 1
            val inDay = frame.seconds % 86_400
            Text(
                stringResource(R.string.clock, day, String.format(Locale.ROOT, "%02d:%02d:%02d", inDay / 3600, inDay / 60 % 60, inDay % 60)),
                style = MaterialTheme.typography.titleMedium,
            )
            val moving = (0 until frame.trainCount).count { frame.trains[it * GameCoreNative.TRAIN_STRIDE + 4].toInt() and 1 == 1 }
            Text(stringResource(R.string.trains, frame.trainCount, moving), style = MaterialTheme.typography.bodyMedium)
            Text(
                stringResource(R.string.bridge_time, frame.advanceNanos / 1000, frame.readNanos / 1000),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (choice in Speed.entries) {
                    FilterChip(
                        selected = speed == choice,
                        onClick = { onSpeed(choice) },
                        label = {
                            Text(if (choice == Speed.PAUSED) stringResource(R.string.pause) else "${choice.tenthsPerTick}×")
                        },
                    )
                }
            }
        }
    }
}
