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
 * Android Spike 2 (decision 1117): the map of the game's own style, the
 * world of a save GameCore runs, and its trains moving over the map.
 */
class MainActivity : ComponentActivity() {
    private lateinit var session: GameSession

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val assets = applicationContext.assets
        session = GameSession { assets.open(SAVE).use { it.readBytes() } }
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                GameScreen(session)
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
