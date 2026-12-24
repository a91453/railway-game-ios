package io.github.a91453.railwaygame

import kotlin.math.floor
import kotlin.math.pow

// Decision 1950: the network overview's three layers, one at a time, with the
// iOS app's own colours and steps (`PopTravel`, `PopulationHeatmap`,
// `CityMap`'s coverage, `SectionFlow`). Pure Kotlin; the panel only draws.

enum class NetworkOverviewLayer(val key: String) {
    POPULATION("population"),
    PASSENGER_LOAD("passengerLoad"),
    COVERAGE("coverage");

    /** Whether it is drawn from the map's population grid ([PopulationGrid]). */
    val needsPopulation: Boolean get() = this != PASSENGER_LOAD

    companion object {
        /** The layer kept under [key], `null` for none or one this version does not know. */
        fun fromKey(key: String?): NetworkOverviewLayer? = entries.firstOrNull { it.key == key }

        /** The layer shown after [pressed]'s button: that one, or none when it is the one shown. */
        fun pressing(pressed: NetworkOverviewLayer, shown: NetworkOverviewLayer?): NetworkOverviewLayer? =
            pressed.takeIf { it != shown }
    }
}

/** [a] to [b] by [t] (0 to 1), each channel rounded: `PopTravel.mix`. */
internal fun mixRgb(a: Int, b: Int, t: Double): Int {
    fun channel(shift: Int): Int {
        val from = (a shr shift) and 0xFF
        val to = (b shr shift) and 0xFF
        return Math.round(from + (to - from) * t).toInt().coerceIn(0, 255)
    }
    return (channel(16) shl 16) or (channel(8) shl 8) or channel(0)
}

/** The population layer's gradient, `PopTravel`'s: people in a 30″ cell (about 1 km), 0 to 10,000 in 40 steps. */
object PopulationColors {
    const val BANDS = 40
    const val MOST_PEOPLE = 10_000
    const val OPACITY = 0.72f

    val STOPS: List<Pair<Double, Int>> = listOf(
        0.0 to 0xF7FBFF,
        0.10 to 0xDEEBF7,
        0.20 to 0xC6DBEF,
        0.30 to 0x9ECAE1,
        0.40 to 0x6BAED6,
        0.52 to 0x4292C6,
        0.64 to 0x2171B5,
        0.76 to 0x08519C,
        0.88 to 0x08306B,
        1.0 to 0x041F4A,
    )

    fun band(people: Double): Int =
        if (!(people > 0.0) || people.isInfinite()) 0 else minOf(BANDS - 1.0, floor(people / MOST_PEOPLE * BANDS)).toInt()

    fun bandRgb(band: Int): Int = rgb((band.coerceIn(0, BANDS - 1) + 0.5) / BANDS)

    fun rgb(position: Double): Int {
        val at = if (position.isFinite()) position.coerceIn(0.0, 1.0) else 0.0
        val upper = STOPS.indexOfFirst { at <= it.first }.coerceAtLeast(1)
        val (low, from) = STOPS[upper - 1]
        val (high, to) = STOPS[upper]
        return mixRgb(from, to, (at - low) / (high - low))
    }
}

/** The passenger load's colours, `SectionFlow.color(ratio:)`: pale to dark blue as trains fill, red past full. */
object PassengerLoadColors {
    const val EMPTY_RGB = 0xE3F2FD
    const val FULL_RGB = 0x0D47A1
    const val OVER_RGB = 0xD32F2F

    /** The colour of trains [permille] full, riders against the seats and standing room they are rated for. */
    fun rgb(permille: Long): Int =
        if (permille > 1000) OVER_RGB else mixRgb(EMPTY_RGB, FULL_RGB, (permille.coerceAtLeast(0) / 1000.0).pow(0.72))
}

/** The coverage layer's colours, the iOS app's (`CityMap`): reached with people, reached and empty, people not reached. */
object CoverageColors {
    const val COVERED_RGB = 0x2B8CBE
    const val COVERED_EMPTY_RGB = 0xA6BDDB
    const val UNCOVERED_RGB = 0xE7298A
    const val OPACITY = 0.8f
}

/** Of a map's residents and jobs, how many a station reaches (`CoverageSummary`). */
data class CoverageShare(val people: Long, val covered: Long) {
    /** Whole percent rounded down, so 100 only when everyone is; `null` with no one on the map. */
    val percent: Int? get() = if (people > 0) (covered * 100 / people).toInt() else null

    /** Some are reached, but less than one in a hundred: "under 1%" rather than 0%. */
    val isUnderOnePercent: Boolean get() = percent == 0 && covered > 0
}
