package io.github.a91453.railwaygame

/*
 * Decision 2199 (Android port of ARCHITECTURE decisions 1334 and 1366): the
 * shared metric track layout of `Sources/Map3DTrackLayout/Map3DTrackLayout.swift`,
 * rule for rule: lateral distances in metres, positive to the right looking
 * toward the last stop, with no scene or world state.
 *
 * Every type is nested inside [Map3DTrackLayoutEngine]. It reuses [RailGauge]
 * and [QuadTrackCoreTypesEngine]. Floating point here is IEEE 754 addition,
 * subtraction, multiplication, division and square root only, each rounded
 * once, in the order Swift writes them, so the bits are the same on both sides;
 * [SwiftNumbers] keeps Swift's own answers where Java's differ. GameCore stays
 * the one authority for a running game. Change iOS first: the tests lock the
 * Swift source.
 */

/** Metric track geometry shared with iOS (`Map3DTrackLayout.swift`). */
internal object Map3DTrackLayoutEngine {
    // region Canonical metric constants

    /** Steel rail head width (metres). */
    const val RAIL_WIDTH_METRES: Double = 0.14

    /** Steel rail vertical height (metres). */
    const val RAIL_HEIGHT_METRES: Double = 0.20

    /** Ballast / slab track bed top width per track (metres). */
    const val BED_TOP_WIDTH_METRES: Double = 3.4

    /** Vertical drop from rail top to viaduct concrete deck top (metres). */
    const val BED_DROP_METRES: Double = 0.35

    /** Ballast top relative to rail top on a co-structured concrete deck (metres). */
    const val QUAD_BALLAST_LIFT_METRES: Double = -0.21

    /** Ballast thickness resting on the deck slab (metres). */
    const val QUAD_BALLAST_DEPTH_METRES: Double = 0.14

    /** Rail top vertical lift above raw [TrackGeometry] height (metres). */
    const val RAIL_LIFT_METRES: Double = 0.85

    /** Lateral shoulder outside the outermost track centreline on a shared deck (metres). */
    const val DECK_SHOULDER_METRES: Double = 2.5

    /** Concrete deck slab thickness (metres). */
    const val SLAB_DEPTH_METRES: Double = 0.50

    /** Longitudinal main girder width (metres). */
    const val GIRDER_WIDTH_METRES: Double = 2.8

    /** Total depth from deck top to girder soffit (metres). */
    const val GIRDER_DEPTH_METRES: Double = 1.80

    /** Largest height difference for tracks to share one deck; beyond it they split (metres). */
    const val CO_LEVEL_TOLERANCE_METRES: Double = 0.5

    /** Largest centre-to-centre gap between neighbouring tracks sharing one deck (metres). */
    const val MAX_ADJACENT_GAP_METRES: Double = 18.0

    /** Standard concrete parapet height above deck top (metres). */
    const val PARAPET_HEIGHT_METRES: Double = 0.9

    /** Outer parapet / noise barrier thickness (metres). */
    const val PARAPET_WIDTH_METRES: Double = 0.35

    /** Urban opaque sound barrier height above deck top (metres). */
    const val NOISE_BARRIER_HEIGHT_METRES: Double = 2.0

    /** Longitudinal panel rib spacing on urban sound barriers (metres). */
    const val NOISE_BARRIER_PANEL_SPACING_METRES: Double = 4.0

    /** Standard shared pier longitudinal span (metres). */
    const val PIER_SPAN_METRES: Double = 32.0

    /** Pier leg dimension along track (metres). */
    const val PIER_ALONG_METRES: Double = 1.6

    /** Pier leg dimension across track (metres). */
    const val PIER_ACROSS_METRES: Double = 2.2

    /** Pier cap beam vertical depth (metres). */
    const val PIER_CAP_DEPTH_METRES: Double = 1.2

    /** Pier cap beam longitudinal thickness (metres). */
    const val PIER_CAP_ALONG_METRES: Double = 1.6

    /** Least horizontal clearance around lower tracks under an upper flyover deck (metres). */
    const val LOWER_TRACK_CLEARANCE_METRES: Double = 3.5

    /** Conventional railway platform edge setback from track centreline (metres). */
    const val PLATFORM_EDGE_CLEARANCE_METRES: Double = 1.6

    /** Conventional railway platform top height above rail top (metres). */
    const val PLATFORM_HEIGHT_METRES: Double = 1.15

    /** Default single-face side platform width (metres). */
    const val SIDE_PLATFORM_WIDTH_METRES: Double = 3.2

    /** Least drawable island platform net width (metres). */
    const val NARROWEST_PLATFORM_METRES: Double = 2.0

    /** Yellow tactile safety edge strip width (metres). */
    const val PLATFORM_YELLOW_STRIP_WIDTH_METRES: Double = 0.30

    /** Yellow tactile safety edge strip inset from platform edge (metres). */
    const val PLATFORM_YELLOW_STRIP_INSET_METRES: Double = 0.35

    /** Closed-face safety fence centreline inset from platform edge (metres). */
    const val CLOSED_FENCE_INSET_METRES: Double = 0.22

    /** Closed-face safety fence height above platform top (metres). */
    const val CLOSED_FENCE_HEIGHT_METRES: Double = 1.15

    /** Closed-face safety fence post spacing along platform (metres). */
    const val CLOSED_FENCE_POST_SPACING_METRES: Double = 2.5

    // endregion

    /**
     * Distance from a track centreline to either rail centreline for [gauge]
     * in metres (`railHalfSpan(gauge:)`): gauge is the clear gap between the
     * inner faces of the rails.
     */
    fun railHalfSpan(gauge: RailGauge): Double =
        (gauge.millimetres.toDouble() / 1_000 + RAIL_WIDTH_METRES) / 2

    /** A double track or a four-track section (the Swift enum `Map3DTrackLayout`). */
    sealed interface Layout {
        data object DoubleTrack : Layout

        data class Quad(val section: QuadTrackCoreTypesEngine.QuadSection) : Layout

        /** The track centres, left to right (`Map3DTrackLayout.centres`). */
        val centres: List<Double>
            get() = when (this) {
                DoubleTrack -> listOf(-QuadTrackCoreTypesEngine.QuadSection.SPACING_METRES, 0.0)
                is Quad -> section.centres
            }

        /** Both rail centres of every track (`Map3DTrackLayout.rails(gauge:)`). */
        fun rails(gauge: RailGauge): List<Double> {
            val half = railHalfSpan(gauge)
            return centres.flatMap { listOf(it - half, it + half) }
        }

        /**
         * Usable portions of the standard islands, less the clearance on each
         * side (`Map3DTrackLayout.islands`): the ordinary 5 m gap has none.
         */
        val islands: List<ClosedFloatingPointRange<Double>>
            get() = centres.zipWithNext().mapNotNull { (left, right) ->
                val start = left + PLATFORM_EDGE_CLEARANCE_METRES
                val end = right - PLATFORM_EDGE_CLEARANCE_METRES
                if (end - start >= NARROWEST_PLATFORM_METRES) start..end else null
            }

        /** Baseline edges for a common deck, before external structures (`Map3DTrackLayout.deck`). */
        val deck: ClosedFloatingPointRange<Double>
            get() {
                val offsets = centres
                return (offsets[0] - DECK_SHOULDER_METRES)..(offsets[offsets.size - 1] + DECK_SHOULDER_METRES)
            }
    }

    /**
     * Both lanes of one direction share a track on the double side: keeping the
     * role across the split avoids a lane-index swap.
     */
    private fun offset(
        layout: Layout,
        track: QuadTrackCoreTypesEngine.QuadTrackRole,
        order: QuadTrackCoreTypesEngine.QuadTrackOrder,
    ): Double? = when (layout) {
        Layout.DoubleTrack -> layout.centres[if (track.up) 0 else 1]
        is Layout.Quad -> layout.section.offset(track, order)
    }

    /**
     * A single track's lateral movement over a reference interval
     * (`Map3DTrackLayout.Transition`), made by [of]. A by-line pair must first
     * change order at a separate crossing.
     */
    class Transition private constructor(
        val start: Double,
        val end: Double,
        val interval: ClosedFloatingPointRange<Double>,
    ) {
        /** The lateral offset [metres] along, eased from [start] to [end] and held outside the interval. */
        fun offset(metres: Double): Double {
            val t = SwiftNumbers.min(
                1.0,
                SwiftNumbers.max(0.0, (metres - interval.start) / (interval.endInclusive - interval.start)),
            )
            return start + (end - start) * t * t * (3 - 2 * t)
        }

        companion object {
            /** `null` for a by-line pair to or from a double track, and for an interval that is empty or not finite. */
            fun of(
                track: QuadTrackCoreTypesEngine.QuadTrackRole,
                order: QuadTrackCoreTypesEngine.QuadTrackOrder,
                from: Layout,
                to: Layout,
                interval: ClosedFloatingPointRange<Double>,
            ): Transition? {
                if (order is QuadTrackCoreTypesEngine.QuadTrackOrder.ByLine &&
                    (from == Layout.DoubleTrack || to == Layout.DoubleTrack)
                ) {
                    return null
                }
                if (!interval.start.isFinite() || !interval.endInclusive.isFinite() || !(interval.start < interval.endInclusive)) {
                    return null
                }
                val start = offset(from, track, order) ?: return null
                val end = offset(to, track, order) ?: return null
                return Transition(start, end, interval)
            }
        }
    }

    /**
     * Swift's `min`, `max`, `rounded()` and integer conversions, which answer
     * unlike Java's: Swift compares with `<` and keeps an argument as it is
     * (so a not-a-number loses or wins by its place, where Java's always wins,
     * and either zero may come back), rounds halves away from zero (Java's go
     * up), and stops on a number an integer cannot hold (Java's saturate).
     */
    object SwiftNumbers {
        /** `Swift.min(x, y)`: [y] only when it is below [x]. */
        fun min(x: Double, y: Double): Double = if (y < x) y else x

        fun min(x: Float, y: Float): Float = if (y < x) y else x

        /** `Swift.max(x, y)`: [y] when it is [x] or above. */
        fun max(x: Double, y: Double): Double = if (y >= x) y else x

        fun max(x: Float, y: Float): Float = if (y >= x) y else x

        /** `Sequence.min()`: the first of the least, or `null` when there is none. */
        fun least(values: List<Float>): Float? {
            if (values.isEmpty()) return null
            var result: Float = values[0]
            for (value: Float in values) if (value < result) result = value
            return result
        }

        /** `Sequence.max()`: the first of the greatest, or `null` when there is none. */
        fun greatest(values: List<Float>): Float? {
            if (values.isEmpty()) return null
            var result: Float = values[0]
            for (value: Float in values) if (value > result) result = value
            return result
        }

        /** By `<` alone, as Swift sorts numbers: the two zeros are equal and keep their order. */
        val ascending: Comparator<Float> = Comparator { a, b ->
            val x: Float = a
            val y: Float = b
            if (x < y) -1 else if (x > y) 1 else 0
        }

        /** `Int64(value.rounded())`: to the nearest whole number, halves away from zero. */
        fun roundedToLong(value: Double): Long {
            val size = Math.abs(value)
            val whole = Math.floor(size)
            return exactLong(Math.copySign(if (size - whole >= 0.5) whole + 1 else whole, value))
        }

        /** `Int64(value.rounded(.up))`. */
        fun roundedUpToLong(value: Double): Long = exactLong(Math.ceil(value))

        /** Where Swift stops (not a number, or beyond 64 bits) this throws [IllegalArgumentException]. */
        private fun exactLong(value: Double): Long {
            require(value >= -9.223372036854775808E18 && value < 9.223372036854775808E18) { "$value does not fit a 64-bit integer" }
            return value.toLong()
        }
    }
}
