package io.github.a91453.railwaygame

import android.animation.ValueAnimator
import android.content.Context
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.snap
import androidx.compose.runtime.staticCompositionLocalOf
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Decision 2575: the one answer to "does the player want less motion", as iOS's Reduce Motion.
 *
 * Android has no switch of that name: "Remove animations" (accessibility) and "Animator duration
 * scale: off" (developer options) both set [Settings.Global.ANIMATOR_DURATION_SCALE] to 0, and the
 * battery saver stops animators without touching it, which [ValueAnimator.areAnimatorsEnabled]
 * tells. Composables read `LocalReduceMotion`, the 3D map and other code off the composition
 * [isReduced]; nothing else in the app asks the system itself (`AndroidMotionPolicyTest`).
 */
object AndroidMotionPolicy {
    /** The rule itself. */
    fun reduces(animatorDurationScale: Float, animatorsEnabled: Boolean = true): Boolean =
        !animatorsEnabled || animatorDurationScale == 0f

    /** [moving] as it is, or straight to its end with [reduceMotion]. */
    fun <T> spec(reduceMotion: Boolean, moving: AnimationSpec<T>): AnimationSpec<T> = if (reduceMotion) snap() else moving

    @Volatile private var animatorDurationScale = 1f
    private val reduced = MutableStateFlow(false)
    private var observer: ContentObserver? = null
    private val scaleListener = ValueAnimator.DurationScaleChangeListener { refresh() }

    /** The same answer as it changes, for the composition. */
    val reduceMotion: StateFlow<Boolean> = reduced.asStateFlow()

    /** Now, on any thread, cheap enough for each frame. */
    val isReduced: Boolean get() = reduces(animatorDurationScale, ValueAnimator.areAnimatorsEnabled())

    /** From the app's first screen on, once a process. On the main thread. */
    fun watch(context: Context) {
        val resolver = context.applicationContext.contentResolver
        if (observer == null) {
            observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
                override fun onChange(selfChange: Boolean) = read(context.applicationContext)
            }.also {
                resolver.registerContentObserver(Settings.Global.getUriFor(Settings.Global.ANIMATOR_DURATION_SCALE), false, it)
            }
            // The battery saver's: the scale animators run at, not the setting.
            ValueAnimator.registerDurationScaleChangeListener(scaleListener)
        }
        read(context.applicationContext)
    }

    private fun read(context: Context) {
        animatorDurationScale = Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
        refresh()
    }

    private fun refresh() {
        reduced.value = isReduced
    }
}

/** Decision 2575: [AndroidMotionPolicy.reduceMotion] for composables; `AlongTheme` provides it. */
val LocalReduceMotion = staticCompositionLocalOf { false }
