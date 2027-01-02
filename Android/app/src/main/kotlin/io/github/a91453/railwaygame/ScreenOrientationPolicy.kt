package io.github.a91453.railwaygame

import android.content.pm.ActivityInfo

/**
 * Decision 2564: which way up the game is held, as on iOS (`project.yml`): a phone plays on its
 * side, either side up, and a tablet or an unfolded foldable plays any way up.
 *
 * Asked for while the app runs and never written in the manifest, so that a large screen, DeX and
 * a split window stay freely resizable. Numbers in, a number out: tested on the JVM.
 */
object ScreenOrientationPolicy {
    /** Android's own line between a phone and a tablet, dp of the smallest width. */
    const val LARGE_SCREEN_MIN_WIDTH_DP: Int = 600

    /** The `ActivityInfo.SCREEN_ORIENTATION_*` to ask for. */
    fun resolveRequestedOrientation(
        smallestScreenWidthDp: Int,
        isInMultiWindowMode: Boolean,
        allowPortraitForTest: Boolean,
    ): Int = when {
        allowPortraitForTest || isInMultiWindowMode -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        // 0 is `Configuration.SMALLEST_SCREEN_WIDTH_DP_UNDEFINED`: not known, so nothing is locked.
        smallestScreenWidthDp <= 0 || smallestScreenWidthDp >= LARGE_SCREEN_MIN_WIDTH_DP ->
            ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        else -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    }

    /** `--ez portrait true` holds the game upright for a test of a narrow window, in a debug build only. */
    fun allowsPortraitForTest(isDebuggable: Boolean, portraitRequested: Boolean): Boolean =
        isDebuggable && portraitRequested
}
