package io.github.a91453.railwaygame

import android.content.pm.ActivityInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2564: a phone plays on its side, a tablet, an unfolded foldable and a split window any way up. */
class ScreenOrientationPolicyTest {
    private val onItsSide = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
    private val anyWay = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED

    private fun resolve(smallestWidth: Int, multiWindow: Boolean = false, portraitTest: Boolean = false) =
        ScreenOrientationPolicy.resolveRequestedOrientation(smallestWidth, multiWindow, portraitTest)

    @Test
    fun aPhone_playsOnItsSide() {
        for (width in listOf(1, 320, 360, 411, 480, 599)) assertEquals("$width dp", onItsSide, resolve(width))
    }

    @Test
    fun aTablet_turnsFreely() {
        for (width in listOf(600, 601, 768, 840, 1280)) assertEquals("$width dp", anyWay, resolve(width))
    }

    @Test
    fun aFoldable_isAPhoneFolded_andATabletOpen() {
        val coverInnerCover = listOf(390, 720, 390).map { resolve(it) }
        assertEquals(listOf(onItsSide, anyWay, onItsSide), coverInnerCover)
    }

    @Test
    fun aSplitOrFreeformWindow_isNeverLocked() {
        for (width in listOf(220, 360, 411, 599, 600, 840)) assertEquals("$width dp", anyWay, resolve(width, multiWindow = true))
    }

    @Test
    fun aWidthNotKnown_locksNothing() {
        assertEquals(anyWay, resolve(0))
        assertEquals(anyWay, resolve(-1))
    }

    @Test
    fun thePortraitSwitch_isForDebugBuildsOnly() {
        assertTrue(ScreenOrientationPolicy.allowsPortraitForTest(isDebuggable = true, portraitRequested = true))
        assertFalse(ScreenOrientationPolicy.allowsPortraitForTest(isDebuggable = true, portraitRequested = false))
        assertFalse("a release build takes no notice", ScreenOrientationPolicy.allowsPortraitForTest(isDebuggable = false, portraitRequested = true))

        assertEquals(anyWay, resolve(411, portraitTest = true))
        val release = ScreenOrientationPolicy.allowsPortraitForTest(isDebuggable = false, portraitRequested = true)
        assertEquals(onItsSide, resolve(411, portraitTest = release))
    }

    @Test
    fun theActivityAsksBeforeTheFirstFrame_andAgainWhenTheWindowChanges() {
        val activity = StringsAndWiringTestSources.source("MainActivity.kt")
        val first = activity.indexOf("applyPreferredScreenOrientation(resources.configuration)")
        assertTrue("asked in onCreate, before the content", first in 0 until activity.indexOf("setContent {"))
        for (callback in listOf("onConfigurationChanged(newConfig: Configuration)", "onMultiWindowModeChanged(")) {
            val body = activity.substringAfter("override fun $callback", "").substringBefore("\n    }")
            assertTrue(callback, "applyPreferredScreenOrientation(newConfig" in body)
        }
        assertTrue("only when it differs", "if (requestedOrientation != wanted) requestedOrientation = wanted" in activity)
        assertTrue("""intent?.getBooleanExtra("portrait", false) == true""" in activity)
        // Google Play's large-screen rules: nothing is locked in the manifest.
        val manifest = StringsAndWiringTestSources.mainDir().resolve("AndroidManifest.xml").readText()
        assertFalse("android:screenOrientation" in manifest)
        assertTrue("android:resizeableActivity=\"true\"" in manifest)
    }
}
