package io.github.a91453.railwaygame

import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Decision 2330: how dense the 3D map's street traffic is, ported 1:1 from
 * iOS `Map3DTrafficDensity` (`Map3DTraffic.swift`, decision 2313). The
 * [level] is the step's beside [NORMAL]'s 40.
 *
 * Decision 2335: the 3D map's drawn roads have as many vehicles as it says
 * ([Map3DStreetLifeEngine], within [Map3DMotionBudget.limits]).
 */
enum class Map3DTrafficDensity(val level: Int) {
    /** No traffic of the streets' own; the player's buses still run. */
    NONE(0),
    SPARSE(16),

    /** The default. */
    NORMAL(40),
    BUSY(60),
    ;

    /** How many times [NORMAL]'s vehicles a road has. */
    val multiplier: Float get() = level.toFloat() / NORMAL.level.toFloat()

    /**
     * How many vehicles a road of [length] metres has each way and how far
     * apart, `null` for none: iOS's `Map3DStreetLife.places(on:density:)`.
     * [perHundred] is the road's own every 100 m; at least 9 m from one to
     * the next, and where the road's own leave room for [buses], no closer
     * than they need.
     */
    internal fun places(length: Float, perHundred: Float, buses: Boolean): Places? {
        if (!length.isFinite() || !perHundred.isFinite() || !(length > 0f) || !(perHundred > 0f) || multiplier <= 0f) return null
        val desired = length / 100f * perHundred * multiplier
        val cap = length / LEAST_SPACING
        if (!desired.isFinite() || !cap.isFinite()) return null
        // Never negative, so Kotlin's rounding is Swift's `rounded()`.
        var count = min(desired.roundToInt(), cap.toInt())
        if (buses && multiplier > 1f) {
            val normal = NORMAL.places(length, perHundred, buses)
            if (normal != null && normal.spacing >= BUS_SPACING) count = min(count, (length / BUS_SPACING).toInt())
        }
        return if (count > 0) Places(count, length / count.toFloat()) else null
    }

    internal data class Places(val count: Int, val spacing: Float)

    companion object {
        /** A car and its gap, metres. */
        const val LEAST_SPACING: Float = 9f

        /** What a bus needs from one vehicle to the next, metres (iOS `Map3DStreetLife.busSpacing`). */
        const val BUS_SPACING: Float = 17f
    }
}

fun trafficDensityToStorageKey(density: Map3DTrafficDensity): String = when (density) {
    Map3DTrafficDensity.NONE -> "none"
    Map3DTrafficDensity.SPARSE -> "sparse"
    Map3DTrafficDensity.NORMAL -> "normal"
    Map3DTrafficDensity.BUSY -> "busy"
}

/** The choice kept as [raw]; [Map3DTrafficDensity.NORMAL] for none or anything else. */
fun parseTrafficDensity(raw: String?): Map3DTrafficDensity =
    Map3DTrafficDensity.entries.firstOrNull { trafficDensityToStorageKey(it) == raw } ?: Map3DTrafficDensity.NORMAL
