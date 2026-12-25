package io.github.a91453.railwaygame

/*
 * Decision 2199 (Android port of ARCHITECTURE decisions 1307, 1334 and 1366):
 * the four-track cross-section and role primitives of
 * `Sources/Map3DTrackLayout/QuadTrackCoreTypes.swift`, rule for rule.
 *
 * Every type is nested inside [QuadTrackCoreTypesEngine], so nothing collides
 * with [QuadTrackBindingEngine] or another port. It reuses
 * [LineRunsEngine.RunLane]. Pure values: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Change iOS first: the
 * tests lock the Swift source.
 */

/** Four-track cross-sections and track roles (`QuadTrackCoreTypes.swift`). */
internal object QuadTrackCoreTypesEngine {
    /** How a line's four tracks are shared out (`TrackArrangement`, decision 1307). */
    enum class TrackArrangement {
        /** By direction: a fast and a stopping track each way, the lanes of one line. */
        DIRECTIONAL,

        /** By line: two double lines side by side sharing their stations, each its own line with no lanes. */
        BY_LINE,
    }

    /** Which pair of a directional four-track line the fast trains run on (`ExpressSide`). */
    enum class ExpressSide {
        /** Outside, the stopping trains inside: the line's old double track is the stopping pair. */
        OUTER,

        /** Inside, the stopping trains outside: the line's old double track is the fast pair. */
        INNER,
    }

    /**
     * A physical track slot in a four-track corridor, by its lane and travel
     * direction (`QuadTrackRole`); [up] is toward the line's last stop.
     */
    data class QuadTrackRole(val lane: LineRunsEngine.RunLane, val up: Boolean)

    /**
     * Physical roles in increasing offset order, looking toward the last stop
     * (`QuadTrackOrder`, decision 1334). A pair by line needs an explicit
     * left-hand line, since neither line is the inner pair there.
     */
    sealed interface QuadTrackOrder {
        data class Directional(val express: ExpressSide) : QuadTrackOrder

        data class ByLine(val left: LineRunsEngine.RunLane) : QuadTrackOrder

        /** The four roles from the leftmost track to the rightmost (`QuadTrackOrder.slots`). */
        val slots: List<QuadTrackRole>
            get() {
                val forward = QuadTrackRole(LineRunsEngine.RunLane.EXPRESS, up = true)
                val reverse = QuadTrackRole(LineRunsEngine.RunLane.EXPRESS, up = false)
                val localForward = QuadTrackRole(LineRunsEngine.RunLane.LOCAL, up = true)
                val localReverse = QuadTrackRole(LineRunsEngine.RunLane.LOCAL, up = false)
                return when (this) {
                    is Directional -> when (express) {
                        ExpressSide.OUTER -> listOf(forward, localForward, localReverse, reverse)
                        ExpressSide.INNER -> listOf(localForward, forward, reverse, localReverse)
                    }

                    is ByLine -> when (left) {
                        LineRunsEngine.RunLane.EXPRESS -> listOf(forward, reverse, localForward, localReverse)
                        LineRunsEngine.RunLane.LOCAL -> listOf(localForward, localReverse, forward, reverse)
                    }
                }
            }
    }

    /**
     * Standard four-track sections in metres, centred on the midpoint of the
     * old double track (`QuadSection`): even the track at zero moves when the
     * middle gap takes an island.
     */
    enum class QuadSection {
        THROUGH,
        SINGLE_ISLAND,
        TWIN_ISLANDS,
        TRIPLE_ISLANDS,
        ;

        /** The four track centres, left to right (`QuadSection.centres`). */
        val centres: List<Double>
            get() {
                val middle = -SPACING_METRES / 2
                val halfGap = (if (this == SINGLE_ISLAND || this == TRIPLE_ISLANDS) ISLAND_METRES else SPACING_METRES) / 2
                val outer = halfGap + if (this == TWIN_ISLANDS || this == TRIPLE_ISLANDS) ISLAND_METRES else SPACING_METRES
                return listOf(middle - outer, middle - halfGap, middle + halfGap, middle + outer)
            }

        /** Where [track] lies when the roles stand in [order], or `null` (`QuadSection.offset(of:in:)`). */
        fun offset(track: QuadTrackRole, order: QuadTrackOrder): Double? {
            val index = order.slots.indexOf(track)
            return if (index >= 0) centres[index] else null
        }

        companion object {
            /** Standard two-track centre-to-centre spacing in metres. */
            const val SPACING_METRES: Double = 5.0

            /** Standard island-platform track centre-to-centre spacing in metres. */
            const val ISLAND_METRES: Double = 11.0
        }
    }
}
