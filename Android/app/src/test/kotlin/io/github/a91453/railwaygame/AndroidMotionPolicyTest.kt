package io.github.a91453.railwaygame

import androidx.compose.animation.core.SnapSpec
import androidx.compose.animation.core.tween
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2575: one answer to "less motion" for the whole Android app. */
class AndroidMotionPolicyTest {
    @Test fun aScaleOfZeroOrStoppedAnimatorsReduceMotion() {
        assertTrue(AndroidMotionPolicy.reduces(0f))
        assertTrue(AndroidMotionPolicy.reduces(-0f))
        assertTrue("the battery saver leaves the setting alone", AndroidMotionPolicy.reduces(1f, animatorsEnabled = false))
        for (scale in listOf(0.5f, 1f, 1.5f, 10f)) assertFalse("slower or faster still moves: $scale", AndroidMotionPolicy.reduces(scale))
    }

    @Test fun reducedMotionGoesStraightToTheEnd() {
        val moving = tween<Float>(300)
        assertSame(moving, AndroidMotionPolicy.spec(false, moving))
        val still = AndroidMotionPolicy.spec(true, moving)
        assertTrue(still is SnapSpec)
        assertEquals(0, (still as SnapSpec).delay)
    }

    /** Nothing asks the system past the policy, and every moving spec goes through it. */
    @Test fun theWholeAppAsksThePolicy() {
        val sources = File("src/main/kotlin").walkTopDown().filter { it.extension == "kt" && it.name != "AndroidMotionPolicy.kt" }.toList()
        assertTrue(sources.size > 100)
        val moves = Regex("""animate\w*AsState\(|\.animateTo\(|\.animateScrollTo\(|\banimate\(0f""")
        for (file in sources) {
            val text = file.readText()
            assertFalse(file.name, "areAnimatorsEnabled" in text || "ANIMATOR_DURATION_SCALE" in text)
            for (move in moves.findAll(text)) {
                val call = text.substring(move.range.first, minOf(text.length, move.range.first + 260))
                assertTrue("${file.name}: ${call.lines().first()}", "AndroidMotionPolicy.spec(" in call)
            }
        }
        val theme = StringsAndWiringTestSources.source("ui/theme/AlongTheme.kt")
        assertTrue(theme.contains("LocalReduceMotion provides reduceMotion"))
        assertTrue(StringsAndWiringTestSources.source("MainActivity.kt").contains("AndroidMotionPolicy.watch(this)"))
        assertTrue(StringsAndWiringTestSources.source("TrainMap.kt").contains("request.animated && !AndroidMotionPolicy.isReduced"))
    }
}
