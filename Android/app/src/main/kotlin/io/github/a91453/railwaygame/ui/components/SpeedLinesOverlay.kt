package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.SpeedSense3D

/**
 * Decision 1972: the lines of air the 3D map found for its last frame, kept in
 * one array that is written over. Only [SpeedLinesOverlay]'s drawing reads it,
 * so a frame draws again and composes nothing. Main thread only.
 */
@Stable
class SpeedLinesState {
    internal val lines = FloatArray(SpeedSense3D.AIR_LINES * SpeedSense3D.AIR_LINE_FLOATS)
    internal var count = 0
        private set
    internal var drawing by mutableIntStateOf(0)
        private set

    /** Shows the first [count] of [lines]; with none before and none now, nothing is drawn again. */
    internal fun show(count: Int) {
        if (count == 0 && this.count == 0) return
        this.count = count
        drawing += 1
    }

    internal fun clear() = show(0)
}

/**
 * Decision 1972: the lines of air at the edges of the picture past 120 km/h
 * ([SpeedSense3D.airLines]), over the 3D map and under everything laid on it. It
 * takes no touch and says nothing to TalkBack.
 */
@Composable
fun SpeedLinesOverlay(state: SpeedLinesState, modifier: Modifier = Modifier) {
    Canvas(modifier) {
        if (state.drawing == 0) return@Canvas
        val lines = state.lines
        val width = 1.5.dp.toPx()
        for (line in 0 until state.count) {
            val at = line * SpeedSense3D.AIR_LINE_FLOATS
            drawLine(
                color = COLD_WHITE,
                start = Offset((1 + lines[at]) * size.width / 2, (1 - lines[at + 1]) * size.height / 2),
                end = Offset((1 + lines[at + 2]) * size.width / 2, (1 - lines[at + 3]) * size.height / 2),
                strokeWidth = width,
                cap = StrokeCap.Butt,
                alpha = lines[at + 4],
            )
        }
    }
}

private val COLD_WHITE = Color(0.88f, 0.94f, 1f)
