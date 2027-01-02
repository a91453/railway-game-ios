package io.github.a91453.railwaygame

import android.app.UiModeManager
import android.content.Context
import android.database.ContentObserver
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Decision 2607: the one answer to "does the player want more contrast", as iOS's Increase Contrast
 * and Reduce Transparency. `AlongTheme` then draws its glass nearly solid.
 *
 * Android has no switch for transparency. It has a contrast level (Android 14,
 * [UiModeManager.getContrast]: 0 as it comes, 0.5 medium, 1 high) and, before and beside it, high
 * contrast text, a secure setting with no public name until Android 16.
 */
object AndroidContrastPolicy {
    private const val HIGH_CONTRAST_TEXT = "high_text_contrast_enabled"

    /** From the system's medium contrast on. */
    const val RAISED_CONTRAST = 0.5f

    /** The rule itself. */
    fun wantsHighContrast(contrast: Float, highContrastText: Boolean): Boolean = highContrastText || contrast >= RAISED_CONTRAST

    private val wanted = MutableStateFlow(false)
    private var observer: ContentObserver? = null

    /** The answer as it changes, for the composition. */
    val highContrast: StateFlow<Boolean> = wanted.asStateFlow()

    /** From the app's first screen on, once a process. On the main thread. */
    fun watch(context: Context) {
        val app = context.applicationContext
        if (observer == null) {
            val watcher = object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) = read(app)
            }
            observer = watcher
            try {
                app.contentResolver.registerContentObserver(Settings.Secure.getUriFor(HIGH_CONTRAST_TEXT), false, watcher)
            } catch (_: SecurityException) {
                // A maker's build may keep the setting to itself: the contrast level still answers.
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                app.getSystemService(UiModeManager::class.java)?.addContrastChangeListener(app.mainExecutor) { read(app) }
            }
        }
        read(app)
    }

    private fun read(app: Context) {
        val contrast = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            app.getSystemService(UiModeManager::class.java)?.contrast ?: 0f
        } else {
            0f
        }
        val text = runCatching { Settings.Secure.getInt(app.contentResolver, HIGH_CONTRAST_TEXT, 0) == 1 }.getOrDefault(false)
        wanted.value = wantsHighContrast(contrast, text)
    }
}
