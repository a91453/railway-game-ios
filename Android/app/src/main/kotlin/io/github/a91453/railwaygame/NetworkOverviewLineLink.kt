package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

// Decision 1970 (iOS decision 1947): the way from a line shown alone on the
// network overview to its page in the lines panel and back, and how the
// overview's layer buttons say their names. Pure rules; the screens only read
// the answers.

/** Whether the overview has a line to show, and what of the world it is. */
object NetworkOverviewLineLink {
    /** A line needs this many stops in different places to be drawn. */
    const val LEAST_STOPS = 2

    /** Whether the overview can show the line that stops at [stationIndices] of [stations]. */
    fun shows(stationIndices: List<Int>, stations: List<StationPlace>): Boolean {
        if (stationIndices.size < LEAST_STOPS) return false
        val byIndex = stations.associateBy { it.index }
        return stationIndices.asSequence()
            .mapNotNull { byIndex[it] }
            .filter { it.sceneX.isFinite() && it.sceneZ.isFinite() }
            .map { it.sceneX to it.sceneZ }
            .distinct()
            .take(LEAST_STOPS)
            .count() >= LEAST_STOPS
    }

    /** The ground [path] runs over; `null` for no path. */
    fun bounds(path: MiniMapLinePath?): MiniMapBounds? {
        val points = path?.points?.takeIf { it.isNotEmpty() } ?: return null
        return MiniMapBounds(points.minOf { it.x }, points.minOf { it.y }, points.maxOf { it.x }, points.maxOf { it.y })
    }
}

/**
 * Which panel is open, the line the overview shows alone (by its own id, which
 * stays when lines are bought or sold) and the line whose page the lines panel
 * shows (by its index, as [GameSession.selectLine] takes it).
 */
internal data class NetworkLineBridge(
    val panel: HudPanel = HudPanel.NONE,
    val focusedLineId: Long? = null,
    val selectedLineIndex: Int? = null,
) {
    /** The overview opened by its own button: every line. */
    fun overviewOpened() = copy(panel = HudPanel.NETWORK, focusedLineId = null)

    /** "Show on Network Overview" on [line]'s page: the overview, framing that line alone. */
    fun overviewOpenedAt(line: LineSummary) = copy(panel = HudPanel.NETWORK, focusedLineId = line.id)

    /** A line picked on the overview, or with `null` every line again. */
    fun focused(lineId: Long?) = copy(focusedLineId = lineId)

    /** "Details" of the line shown alone: its page. Nothing changes when none is, or it is no longer the company's. */
    fun detailsOpened(lines: List<LineSummary>): NetworkLineBridge {
        val line = focusedLine(lines) ?: return this
        return copy(panel = HudPanel.LINES, selectedLineIndex = line.index)
    }

    /** The line shown alone, while there is such a line. */
    fun focusedLine(lines: List<LineSummary>): LineSummary? = focusedLineId?.let { id -> lines.firstOrNull { it.id == id } }
}

/** How the overview's three layer buttons say what they are, all three alike, in one row. */
sealed interface NetworkLayerLabels {
    /** Their names whole, drawn at [fontScale]. */
    data class Names(val fontScale: Float) : NetworkLayerLabels

    /** Their pictures alone; TalkBack still says each layer in full. */
    data object Icons : NetworkLayerLabels

    companion object {
        /** The sizes tried after the player's own, never below the standard one. */
        private val SMALLER = listOf(1.15f, 1f)

        /** From this text size on a name that does not fit is not made smaller: someone who needs it large could not read it. */
        const val LARGE_TEXT = 1.5f

        /** A button's own padding and edges, beside its name, dp. */
        val BUTTON_SIDES: Dp = 24.dp

        /**
         * The largest names that fit whole in a row [room] wide, else the
         * pictures. [nameWidths] measures the three names at a text size.
         */
        fun fitting(room: Dp, fontScale: Float, nameWidths: (Float) -> List<Dp>): NetworkLayerLabels {
            val scale = if (fontScale.isFinite() && fontScale > 0f) fontScale else 1f
            val sizes = listOf(scale) + (if (scale < LARGE_TEXT) SMALLER.filter { it < scale } else emptyList())
            return sizes.firstOrNull { rowWidth(nameWidths(it)) <= room }?.let(::Names) ?: Icons
        }

        private fun rowWidth(names: List<Dp>): Dp {
            var width = NETWORK_OVERVIEW_GAP * (names.size - 1).coerceAtLeast(0)
            for (name in names) width += maxOf(MIN_TOUCH_TARGET_DP, name + BUTTON_SIDES)
            return width
        }
    }
}
