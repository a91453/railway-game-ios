package io.github.a91453.railwaygame

import java.io.DataInputStream
import java.io.InputStream
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

// Decision 1950: where each map's people live and work, from the iOS app's
// own grids, packed at build time by Android/population/pack_population.py;
// drawn as `PopulationHeatmap` does, and measured against the stations'
// 800 m as `CityMap.coveredCells` does. Pure Kotlin, off the main thread.

/** How far from a station people walk to it, metres in a straight line: `Land.catchmentRadius`. */
const val CATCHMENT_RADIUS_METRES: Double = 800.0

/** The least a drawn tile is on the screen, dp: `PopulationHeatmap.minimumTilePoints`. */
const val POPULATION_TILE_MIN_DP: Double = 6.0

/**
 * The cells (or the square blocks of [size] cells a side) with anyone in
 * them, row by row from the north, each row from the west. [rowStart] has
 * where each row begins in the others, and the end of the last.
 */
class PopulationLevel(
    val size: Int,
    val rowStart: IntArray,
    val columns: IntArray,
    val people: IntArray,
    val jobs: IntArray,
) {
    val rowCount: Int get() = rowStart.size - 1

    /** The first of row [row]'s entries at [column] or past it. */
    fun indexFrom(row: Int, column: Int): Int {
        val end = rowStart[row + 1]
        val at = columns.binarySearch(column, rowStart[row], end)
        return if (at >= 0) at else -at - 1
    }

    /** The same people in blocks twice as wide. */
    fun halved(): PopulationLevel {
        val rows = (rowCount + 1) / 2
        val starts = IntArray(rows + 1)
        val outColumns = IntArray(columns.size)
        val outPeople = IntArray(columns.size)
        val outJobs = IntArray(columns.size)
        var written = 0
        for (row in 0 until rows) {
            var upper = rowStart[row * 2]
            val upperEnd = rowStart[row * 2 + 1]
            var lower = upperEnd
            val lowerEnd = if (row * 2 + 2 <= rowCount) rowStart[row * 2 + 2] else lower
            val first = written
            while (upper < upperEnd || lower < lowerEnd) {
                val fromUpper = lower >= lowerEnd || (upper < upperEnd && columns[upper] <= columns[lower])
                val from = if (fromUpper) upper++ else lower++
                val column = columns[from] / 2
                if (written == first || outColumns[written - 1] != column) {
                    outColumns[written] = column
                    written += 1
                }
                outPeople[written - 1] += people[from]
                outJobs[written - 1] += jobs[from]
            }
            starts[row + 1] = written
        }
        return PopulationLevel(size * 2, starts, outColumns.copyOf(written), outPeople.copyOf(written), outJobs.copyOf(written))
    }
}

/** One map's residents and jobs on a grid of [cellDegrees] from its north-west corner. */
class PopulationGrid(
    val north: Double,
    val west: Double,
    val cellDegrees: Double,
    val columnCount: Int,
    cells: PopulationLevel,
) {
    /** The cells, then blocks of 2, 4, 8 … a side, up to one so wide that a map holds a few. */
    val levels: List<PopulationLevel> = buildList {
        add(cells)
        while (last().size < max(cells.rowCount, columnCount) && last().size < 1 shl 12) add(last().halved())
    }

    /** How many of these cells make a 30″ one, the gradient's own: 16 for 7.5″. */
    val cellsPerThirtySeconds: Double = ((1.0 / 120) / cellDegrees).let { if (abs(it - 1) < 1e-6) 1.0 else it * it }

    /** The step of the gradient a block of [size] cells a side with [people] in it is drawn in. */
    fun band(people: Int, size: Int): Int =
        PopulationColors.band(people.toDouble() / (size.toDouble() * size) * cellsPerThirtySeconds)

    companion object {
        /** The packed grid's asset for a map, by its region's id. */
        fun assetPath(regionId: String): String = "population/$regionId.bin"

        private const val MAGIC = 0x414C5047
        private const val VERSION = 1

        /** Reads what pack_population.py wrote; throws for anything else. */
        fun read(stream: InputStream): PopulationGrid {
            val data = DataInputStream(stream.buffered(1 shl 16))
            require(data.readInt() == MAGIC && data.readShort().toInt() == VERSION) { "not a population grid" }
            data.readUTF()
            val north = data.readDouble()
            val west = data.readDouble()
            val cellDegrees = data.readDouble()
            val rows = data.readInt()
            val columnCount = data.readInt()
            val count = data.readInt()
            require(rows in 0..MOST_ROWS && columnCount in 0..MOST_ROWS && count in 0..MOST_CELLS) { "a grid too big" }
            require(cellDegrees > 0.0 && north.isFinite() && west.isFinite()) { "a grid with no place" }
            val rowStart = IntArray(rows + 1)
            for (row in 0 until rows) rowStart[row + 1] = rowStart[row] + data.readVarint()
            require(rowStart[rows] == count) { "rows that do not add up" }
            val columns = IntArray(count)
            val people = IntArray(count)
            val jobs = IntArray(count)
            for (row in 0 until rows) {
                var column = -1
                for (cell in rowStart[row] until rowStart[row + 1]) {
                    column += data.readVarint()
                    require(column in 0 until columnCount) { "a cell past its row" }
                    columns[cell] = column
                    people[cell] = data.readVarint()
                    jobs[cell] = data.readVarint()
                }
            }
            return PopulationGrid(north, west, cellDegrees, columnCount, PopulationLevel(1, rowStart, columns, people, jobs))
        }

        private const val MOST_ROWS = 100_000
        private const val MOST_CELLS = 5_000_000

        private fun DataInputStream.readVarint(): Int {
            var value = 0
            var shift = 0
            while (true) {
                val byte = readUnsignedByte()
                value = value or ((byte and 0x7F) shl shift)
                if (byte < 0x80) {
                    require(value >= 0) { "a count below 0" }
                    return value
                }
                shift += 7
                require(shift < 35) { "a count too big" }
            }
        }
    }
}

/**
 * [grid] laid out in a world's scene metres: a cell of whole degrees is an
 * upright rectangle there, its sides depending on its column alone and its
 * top and bottom on its row alone.
 */
class PlacedPopulation(val grid: PopulationGrid, private val geo: SceneGeoFrame) {
    private val rowEdges = DoubleArray(grid.levels.first().rowCount + 1) { geo.sceneZ(grid.north - it * grid.cellDegrees) }
    private val left = geo.sceneX(grid.west)

    /** A cell's width in scene metres. */
    val cellWidth: Double = geo.sceneX(grid.west + grid.cellDegrees) - left

    fun x(column: Int): Double = left + column * cellWidth

    /** The north side of [row], or the grid's own end past its last. */
    fun y(row: Int): Double = rowEdges[row.coerceIn(0, rowEdges.size - 1)]

    /** The cells, or the smallest blocks that are [POPULATION_TILE_MIN_DP] wide at [dpPerMetre] (else the biggest). */
    fun level(dpPerMetre: Double): PopulationLevel {
        val width = cellWidth * dpPerMetre
        if (!(width > 0.0)) return grid.levels.first()
        return grid.levels.firstOrNull { it.size * width >= POPULATION_TILE_MIN_DP } ?: grid.levels.last()
    }

    /** The first row whose south side is past [y], as a cell; its count for none. */
    private fun rowAt(y: Double): Int {
        val at = rowEdges.binarySearch(y)
        return (if (at >= 0) at else -at - 2).coerceIn(0, rowEdges.size - 1)
    }

    /** Calls [tile] for each of [level]'s blocks with anyone in it that [seen] shows, in the grid's order. */
    inline fun forEachTile(
        level: PopulationLevel,
        seen: MiniMapBounds,
        tile: (index: Int, minX: Double, minY: Double, maxX: Double, maxY: Double) -> Unit,
    ) {
        val rows = visibleRows(level, seen)
        val columns = visibleColumns(level, seen)
        for (row in rows) {
            var index = level.indexFrom(row, columns.first)
            val end = level.rowStart[row + 1]
            val minY = y(row * level.size)
            val maxY = y((row + 1) * level.size)
            while (index < end && level.columns[index] <= columns.last) {
                val column = level.columns[index]
                tile(index, x(column * level.size), minY, x((column + 1) * level.size), maxY)
                index += 1
            }
        }
    }

    @PublishedApi
    internal fun visibleRows(level: PopulationLevel, seen: MiniMapBounds): IntRange {
        if (level.rowCount == 0 || seen.maxY < rowEdges.first() || seen.minY > rowEdges.last()) return IntRange.EMPTY
        return (rowAt(seen.minY) / level.size)..min(level.rowCount - 1, rowAt(seen.maxY) / level.size)
    }

    @PublishedApi
    internal fun visibleColumns(level: PopulationLevel, seen: MiniMapBounds): IntRange {
        val block = cellWidth * level.size
        val first = floor((seen.minX - left) / block).coerceIn(0.0, Int.MAX_VALUE / 2.0).toInt()
        val last = floor((seen.maxX - left) / block).coerceIn(-1.0, Int.MAX_VALUE / 2.0).toInt()
        return first..last
    }

    /**
     * How many of the map's residents and jobs are within
     * [CATCHMENT_RADIUS_METRES] of one of [stations] in a straight line; near
     * two, counted once. A cell is some 200 m wide, so it counts by the
     * sixteenth: the middles of 4 × 4 parts of it, taking its people as
     * spread evenly over it.
     */
    fun coverageShare(stations: List<MiniMapPoint>): CoverageShare {
        val cells = grid.levels.first()
        val reached = ShortArray(cells.columns.size)
        val radius = CATCHMENT_RADIUS_METRES
        for (station in stations) {
            if (!station.x.isFinite() || !station.y.isFinite()) continue
            val around = MiniMapBounds(station.x - radius, station.y - radius, station.x + radius, station.y + radius)
            forEachTile(cells, around) { index, minX, minY, maxX, maxY ->
                var mask = reached[index].toInt()
                for (part in 0 until PARTS * PARTS) {
                    val dx = minX + (maxX - minX) * (part % PARTS + 0.5) / PARTS - station.x
                    val dy = minY + (maxY - minY) * (part / PARTS + 0.5) / PARTS - station.y
                    if (dx * dx + dy * dy < radius * radius) mask = mask or (1 shl part)
                }
                reached[index] = mask.toShort()
            }
        }
        var people = 0L
        var sixteenths = 0L
        for (index in reached.indices) {
            val here = cells.people[index].toLong() + cells.jobs[index]
            people += here
            sixteenths += here * Integer.bitCount(reached[index].toInt() and 0xFFFF)
        }
        return CoverageShare(people, sixteenths / (PARTS * PARTS))
    }

    private companion object {
        const val PARTS = 4
    }
}
