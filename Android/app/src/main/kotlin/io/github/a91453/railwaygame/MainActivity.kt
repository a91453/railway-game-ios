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

        session = GameSession { assets.open(SAVE).use { it.readBytes() } }
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                GameScreen(
                    session = session,
                    initialMode = initialMode,
                    initialPreset = initialPreset,
                    preferOpenGL3D = preferOpenGL3D,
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
