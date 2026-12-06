package io.github.a91453.railwaygame

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.util.Locale

enum class ViewMode { MAP_2D, MAP_3D }

@Composable
fun GameScreen(
    session: GameSession,
    initialMode: ViewMode = ViewMode.MAP_2D,
    initialPreset: CameraPreset3D = CameraPreset3D.TAIPEI,
    preferOpenGL3D: Boolean = false,
    initialFocusX: Float? = null,
    initialFocusZ: Float? = null,
    initialFocusDistance: Float? = null,
) {
    val state by session.state.collectAsStateWithLifecycle()
    val frame by session.frame.collectAsStateWithLifecycle()
    val speed by session.speed.collectAsStateWithLifecycle()
    val scene3d by session.scene3d.collectAsStateWithLifecycle()

    var mode by remember { mutableStateOf(initialMode) }
    var preset by remember { mutableStateOf(initialPreset) }
    var stats3d by remember { mutableStateOf<Stats3D?>(null) }

    Box(Modifier.fillMaxSize()) {
        when (val current = state) {
            SessionState.Loading -> CircularProgressIndicator(Modifier.align(Alignment.Center))
            is SessionState.Failed -> Text(
                stringResource(R.string.load_failed, current.reason),
                Modifier.align(Alignment.Center).padding(24.dp),
                color = MaterialTheme.colorScheme.error,
            )
            is SessionState.Running -> {
                val dark = isSystemInDarkTheme()
                if (mode == ViewMode.MAP_2D) {
                    TrainMap(current.map, frame, dark = dark, modifier = Modifier.fillMaxSize())
                } else {
                    FilamentMap3D(
                        frame = frame,
                        sceneMesh = scene3d,
                        preset = preset,
                        dark = dark,
                        preferOpenGL = preferOpenGL3D,
                        initialFocusX = initialFocusX,
                        initialFocusZ = initialFocusZ,
                        initialFocusDistance = initialFocusDistance,
                        onRequestCorridor = { cx, cz -> session.requestScene3D(cx, cz) },
                        onStats = { stats3d = it },
                        modifier = Modifier.fillMaxSize(),
                    )
                }

                frame?.let {
                    Status(
                        frame = it,
                        speed = speed,
                        mode = mode,
                        preset = preset,
                        stats3d = if (mode == ViewMode.MAP_3D) stats3d else null,
                        onSpeed = session::setSpeed,
                        onMode = { mode = it },
                        onPreset = { preset = it },
                        modifier = Modifier.align(Alignment.TopStart),
                    )
                }
            }
        }
    }
}

@Composable
private fun Status(
    frame: WorldFrame,
    speed: Speed,
    mode: ViewMode,
    preset: CameraPreset3D,
    stats3d: Stats3D?,
    onSpeed: (Speed) -> Unit,
    onMode: (ViewMode) -> Unit,
    onPreset: (CameraPreset3D) -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier.safeDrawingPadding().padding(12.dp).testTag("status"),
        shape = MaterialTheme.shapes.large,
        tonalElevation = 3.dp,
        shadowElevation = 3.dp,
    ) {
        Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val day = frame.seconds / 86_400 + 1
                val inDay = frame.seconds % 86_400
                Text(
                    stringResource(R.string.clock, day, String.format(Locale.ROOT, "%02d:%02d:%02d", inDay / 3600, inDay / 60 % 60, inDay % 60)),
                    style = MaterialTheme.typography.titleMedium,
                )
                FilterChip(
                    selected = mode == ViewMode.MAP_2D,
                    onClick = { onMode(ViewMode.MAP_2D) },
                    label = { Text(stringResource(R.string.mode_2d)) },
                )
                FilterChip(
                    selected = mode == ViewMode.MAP_3D,
                    onClick = { onMode(ViewMode.MAP_3D) },
                    label = { Text(stringResource(R.string.mode_3d)) },
                )
            }
            val moving = (0 until frame.trainCount).count { frame.trains[it * GameCoreNative.TRAIN_STRIDE + 4].toInt() and 1 == 1 }
            Text(stringResource(R.string.trains, frame.trainCount, moving), style = MaterialTheme.typography.bodyMedium)
            Text(
                stringResource(R.string.bridge_time, frame.advanceNanos / 1000, frame.readNanos / 1000),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            stats3d?.let { s ->
                Text(
                    stringResource(R.string.stats_3d, s.backend, s.fps, s.frameMs, s.triangles / 1000),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
            Row(
                Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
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
            if (mode == ViewMode.MAP_3D) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(
                        selected = preset == CameraPreset3D.TAIPEI,
                        onClick = { onPreset(CameraPreset3D.TAIPEI) },
                        label = { Text(stringResource(R.string.preset_taipei)) },
                    )
                    FilterChip(
                        selected = preset == CameraPreset3D.TAIPEI_101,
                        onClick = { onPreset(CameraPreset3D.TAIPEI_101) },
                        label = { Text(stringResource(R.string.preset_101)) },
                    )
                    FilterChip(
                        selected = preset == CameraPreset3D.LIVE_TRAIN,
                        onClick = { onPreset(CameraPreset3D.LIVE_TRAIN) },
                        label = { Text(stringResource(R.string.preset_train)) },
                    )
                }
            }
        }
    }
}
