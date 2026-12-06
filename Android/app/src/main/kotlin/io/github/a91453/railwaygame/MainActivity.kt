package io.github.a91453.railwaygame

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme

/**
 * Android Spike 2 & 3 (decisions 1117, 1184): 2D MapLibre map and Google
 * Filament 3D Taipei view, both driven live by GameCore over `@c` + JNI.
 */
class MainActivity : ComponentActivity() {
    private lateinit var session: GameSession

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val assets = applicationContext.assets
        val initialMode = if (intent?.getStringExtra("view") == "3d") ViewMode.MAP_3D else ViewMode.MAP_2D
        val initialPreset = when (intent?.getStringExtra("preset")) {
            "101" -> CameraPreset3D.TAIPEI_101
            "train" -> CameraPreset3D.LIVE_TRAIN
            else -> CameraPreset3D.TAIPEI
        }
        val preferOpenGL3D = intent?.getBooleanExtra("opengl3d", false) == true
        val initialSpeed = intent?.getIntExtra("speed", 10)?.let { req ->
            Speed.entries.firstOrNull { it.tenthsPerTick == req }
        } ?: Speed.X10
        val initialAdvanceTicks = intent?.getIntExtra("advanceTicks", 0)?.coerceAtLeast(0) ?: 0
        val hasFocus = intent?.hasExtra("focusX") == true && intent.hasExtra("focusZ")
        val initialFocusX = if (hasFocus) intent?.getFloatExtra("focusX", 195f) else null
        val initialFocusZ = if (hasFocus) intent?.getFloatExtra("focusZ", 125f) else null
        val initialFocusDistance = if (intent?.hasExtra("focusDistance") == true) {
            intent?.getFloatExtra("focusDistance", 580f)
        } else null

        session = GameSession(
            save = { assets.open(SAVE).use { it.readBytes() } },
            initialSpeed = initialSpeed,
            initialAdvanceTicks = initialAdvanceTicks,
        )
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                GameScreen(
                    session = session,
                    initialMode = initialMode,
                    initialPreset = initialPreset,
                    preferOpenGL3D = preferOpenGL3D,
                    initialFocusX = initialFocusX,
                    initialFocusZ = initialFocusZ,
                    initialFocusDistance = initialFocusDistance,
                )
            }
        }
    }

    override fun onStart() {
        super.onStart()
        session.setForeground(true)
    }

    override fun onStop() {
        session.setForeground(false)
        super.onStop()
    }

    override fun onDestroy() {
        session.close()
        super.onDestroy()
    }

    private companion object {
        /** `SaveFixtures/v107-terminal-platform-wait.json`, copied in by the build. */
        const val SAVE = "saves/demo.json"
    }
}
