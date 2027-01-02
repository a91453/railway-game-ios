package io.github.a91453.railwaygame

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

// Decision 2413: the postcard with the lines where they really run, on the
// land and the sea: iOS's other choice of map (decisions 215 and 2353). Pure
// Kotlin, JVM-testable; `PostcardGeographicMap.kt` draws it.

/** Which map the network postcard shows (iOS `PostcardMapStyle`, the same words and the same keys). */
enum class PostcardMapStyle(val key: String) {
    /** The network as an official route map draws it. */
    SCHEMATIC("schematic"),

    /** The lines where they really run. */
    GEOGRAPHIC("geographic"),
    ;

    fun title(language: AdvisorLanguage): String = when (this) {
        SCHEMATIC -> language.pick("Diagram", "路線圖", "路線図")
        GEOGRAPHIC -> language.pick("Map", "地理圖", "地図")
    }

    companion object {
        /** What a player who never chose sees. */
        val STANDARD = SCHEMATIC

        fun fromKey(key: String?): PostcardMapStyle = entries.firstOrNull { it.key == key } ?: STANDARD

        /** What the choice between the two is called. */
        fun choiceTitle(language: AdvisorLanguage): String = language.pick("Map style", "地圖樣式", "地図のスタイル")
    }
}

/** A map worked out for the postcard, of either [PostcardMapStyle]. */
sealed interface PostcardPosterMap {
    /** Which way round the card stands. */
    val shape: PostcardSchematicResult.Shape

    /** The map's width over its height, for a tall card, whose map is no wider than it needs. */
    val aspect: Double

    /** Whether there is nothing on it. */
    val isEmpty: Boolean
}

/** The lines where they run, fitted to a postcard. A large network's takes a while: never on the main thread. */
class PostcardGeographicPoster private constructor(
    override val shape: PostcardSchematicResult.Shape,
    override val aspect: Double,
    /** `null` with nothing built. */
    internal val network: PostcardNetwork?,
    /** `null` on a map whose water is not known. */
    internal val sea: PostcardSea?,
) : PostcardPosterMap {
    override val isEmpty: Boolean get() = network == null

    companion object {
        /**
         * [tracks] are x, y pairs in the scene's metres, as [input]'s stations
         * are; [geo] and [water] say where the sea is.
         */
        internal fun of(
            input: PostcardSchematicInput, tracks: List<DoubleArray>, geo: SceneGeoFrame?, water: NetworkOverviewWater?, hasLegend: Boolean,
        ): PostcardGeographicPoster {
            val region = PostcardRegion.of(tracks, input.stations)
                ?: return PostcardGeographicPoster(PostcardSchematicResult.Shape.WIDE, 1.0, null, null)
            // iOS `NetworkPostcard.shape`: tall when a tenth taller than wide.
            val shape = if (region.height > region.width * 1.1) PostcardSchematicResult.Shape.TALL else PostcardSchematicResult.Shape.WIDE
            val aspect = region.width / region.height
            val map = PostcardPosterLayout.parts(shape, if (hasLegend) 1 else 0, 0, aspect).map
            val projection = PostcardProjection(region, map.width, map.height)
            val routes = PostcardTrackRoutes.of(tracks, input.stations, input.lines)
            return PostcardGeographicPoster(
                shape, aspect, PostcardNetwork.of(input, routes, projection),
                if (geo == null || water == null) null else PostcardSea.of(water, geo, projection),
            )
        }
    }
}

/**
 * The sea over a postcard's map, as runs of small square cells, row by row
 * (iOS `PostcardSea`). Only water that reaches the map's edge: rivers and ponds
 * are specks at a postcard's scale. Past where the water is known is what its
 * edge is there (decision 2610): off an island sea, and where it ends inland land.
 */
internal class PostcardSea(val cell: Double, val runs: List<Run>) {
    /** Cells of one [row], from [start] up to [end], which is not one of them. */
    data class Run(val row: Int, val start: Int, val end: Int)

    companion object {
        /** A cell's side, points. */
        const val CELL = 0.5

        /** How wide water or land at the edge of what is known is for it to run on beyond, points: the sea, not a river. */
        const val LEAST_BEYOND = 6.0

        /**
         * Dries the runs of fewer than [least] wet cells among [count], [step]
         * apart from [start], then floods such runs of dry ones, but for one that
         * reaches either end.
         */
        internal fun level(least: Int, wet: BooleanArray, start: Int, step: Int, count: Int) {
            for (value in listOf(true, false)) {
                var first = 0
                while (first < count) {
                    var end = first
                    while (end < count && wet[start + end * step] == value) end += 1
                    if (end > first && end - first < least && first > 0 && end < count) {
                        for (index in first until end) wet[start + index * step] = !value
                    }
                    first = max(end, first + 1)
                }
            }
        }

        fun of(water: NetworkOverviewWater, geo: SceneGeoFrame, projection: PostcardProjection, cell: Double = CELL): PostcardSea {
            val columns = ceil(projection.width / cell).toInt().coerceAtLeast(0)
            val rows = ceil(projection.height / cell).toInt().coerceAtLeast(0)
            fun at(longitude: Double, latitude: Double) = projection.point(geo.sceneX(longitude), geo.sceneZ(latitude))
            val northWest = at(water.west, water.north)
            val southEast = at(water.east, water.south)
            // Each row's middle, or for one past where the water is known the edge of that, a hair inside.
            val inset = min(cell, southEast.y - northWest.y) / 2
            fun middle(row: Int): Double {
                val y = (row + 0.5) * cell
                return if (y < northWest.y) northWest.y + inset else if (y > southEast.y) southEast.y - inset else y
            }
            val north = (0 until rows).count { (it + 0.5) * cell < northWest.y }
            val south = (0 until rows).count { (it + 0.5) * cell <= southEast.y }
            // Where each row's middle crosses a shore: water between every two (even-odd).
            val shores = Array(rows) { mutableListOf<Double>() }
            for (ring in water.rings) {
                val count = ring.size / 2
                var a = at(ring[2 * count - 2], ring[2 * count - 1])
                for (i in 0 until count) {
                    val b = at(ring[2 * i], ring[2 * i + 1])
                    val top = min(a.y, b.y)
                    val foot = max(a.y, b.y)
                    fun cross(row: Int) {
                        shores[row] += a.x + (middle(row) - a.y) / (b.y - a.y) * (b.x - a.x)
                    }
                    // The rows whose middle is in [top, foot), so a corner on a row counts once.
                    val first = max(north, ceil(top / cell - 0.5).toInt())
                    val last = min(south, ceil(foot / cell - 0.5).toInt())
                    for (row in first until last) cross(row)
                    // All the rows past an edge are the same one.
                    if (north > 0 && middle(0) >= top && middle(0) < foot) cross(0)
                    if (south < rows && middle(rows - 1) >= top && middle(rows - 1) < foot) cross(rows - 1)
                    a = b
                }
            }
            // The columns whose middle is past x.
            fun column(x: Double) = floor(x / cell + 0.5).coerceIn(0.0, columns.toDouble()).toInt()
            val west = column(northWest.x)
            val east = column(southEast.x)
            val wet = BooleanArray(rows * columns)
            fun fill(row: Int) {
                val start = row * columns
                val crossings = shores[row].apply { sort() }
                for (i in 0 until crossings.size - 1 step 2) wet.fill(true, start + column(crossings[i]), start + column(crossings[i + 1]))
                fun isWet(x: Double) = crossings.count { it <= x } % 2 == 1
                val side = min(cell, southEast.x - northWest.x) / 2
                wet.fill(isWet(northWest.x + side), start, start + west)
                wet.fill(isWet(southEast.x - side), start + east, start + columns)
            }
            for (row in north until south) fill(row)
            // A river or an inlet at the edge does not run on beyond it.
            val least = ceil(LEAST_BEYOND / cell).toInt()
            for ((edge, past) in listOf(0 to (1 until north), rows - 1 to (max(south, 0) until rows - 1))) {
                if (if (edge == 0) north == 0 else south >= rows) continue
                fill(edge)
                level(least, wet, edge * columns, 1, columns)
                for (row in past) wet.copyInto(wet, row * columns, edge * columns, edge * columns + columns)
            }
            for (column in (0 until west) + (east until columns)) level(least, wet, column, columns, rows)
            return PostcardSea(cell, runs(sea(wet, rows, columns), rows, columns))
        }

        /** The wet cells joined (side by side) to a wet cell on the edge. */
        fun sea(wet: BooleanArray, rows: Int, columns: Int): BooleanArray {
            val sea = BooleanArray(wet.size)
            val queue = IntArray(wet.size)
            var count = 0
            fun visit(index: Int) {
                if (wet[index] && !sea[index]) {
                    sea[index] = true
                    queue[count] = index
                    count += 1
                }
            }
            if (rows == 0 || columns == 0) return sea
            for (row in 0 until rows) {
                visit(row * columns)
                visit(row * columns + columns - 1)
            }
            for (column in 0 until columns) {
                visit(column)
                visit((rows - 1) * columns + column)
            }
            var next = 0
            while (next < count) {
                val index = queue[next]
                next += 1
                val row = index / columns
                val column = index % columns
                if (column > 0) visit(index - 1)
                if (column + 1 < columns) visit(index + 1)
                if (row > 0) visit(index - columns)
                if (row + 1 < rows) visit(index + columns)
            }
            return sea
        }

        fun runs(cells: BooleanArray, rows: Int, columns: Int): List<Run> {
            val runs = mutableListOf<Run>()
            for (row in 0 until rows) {
                var column = 0
                while (column < columns) {
                    val start = column
                    while (column < columns && cells[row * columns + column]) column += 1
                    if (column > start) runs += Run(row, start, column) else column += 1
                }
            }
            return runs
        }
    }
}
