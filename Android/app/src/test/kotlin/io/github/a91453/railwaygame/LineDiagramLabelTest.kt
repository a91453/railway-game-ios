package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.components.labelStart
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2609: the train diagram's labels in a window narrower, or with text larger, than they fit in. */
class LineDiagramLabelTest {
    @Test
    fun aLabelThatFits_staysInside() {
        assertEquals(180f, labelStart(200f, 40, 76f, 400f))
        assertEquals(76f, labelStart(80f, 40, 76f, 400f))
        assertEquals(360f, labelStart(399f, 40, 76f, 400f))
        assertEquals(360f, labelStart(380f, 40, 360f, 400f))
    }

    @Test
    fun aLabelThatDoesNotFit_beginsAtTheEdge_andDoesNotThrow() {
        // A clock label at 2.0x text on a canvas barely wider than the names' column; a name higher than the canvas.
        assertEquals(76f, labelStart(85f, 120, 76f, 100f))
        assertEquals(0f, labelStart(5f, 300, 0f, 240f))
        for (length in 0..400 step 7) for (high in 0..300 step 11) {
            assertTrue(labelStart(high / 2f, length, 76f, high.toFloat()) >= 76f)
        }
        val source = StringsAndWiringTestSources.source("ui/components/LineDiagramView.kt")
        assertEquals(3, Regex("labelStart\\(").findAll(source).count())
        assertFalse(source.contains("- measured.size"))
    }
}
