package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2363: the real mountains round the native 3D map, 3 to 35 km off,
// past the land that is built: four rings of upright curtains round the eye,
// each edge standing where the map's own heights file has its highest ground
// against the sky.
//
// This file is the numbers alone, line by line iOS's `Map3DHorizonRings.swift`;
// change both together (`horizon_rings_ios.txt` compares them).
// `Map3DHorizonKeeper.kt` puts them on the map (decision 2371).
//
// Everything is in the scene's metres: x east, y up, z south. A way round the
// horizon is in radians clockwise from north, so it runs along (sin, -cos).

/** The map laid over the Earth: Web Mercator, a metre of the scene to a metre at the anchor's latitude. */
internal data class Map3DHorizonProjection(
    val anchorLatitude: Double,
    val anchorLongitude: Double,
    /** Where in the scene the anchor lies. */
    val anchorX: Double,
    val anchorZ: Double,
) {
    /** The Earth's radius times the cosine of the anchor's latitude: the scene's metres to a radian of longitude. */
    private val scale = EARTH_RADIUS * StrictMath.cos(anchorLatitude * RADIAN)

    fun x(longitude: Double): Double = anchorX + (longitude - anchorLongitude) * RADIAN * scale
    fun z(latitude: Double): Double = anchorZ - (mercator(latitude) - mercator(anchorLatitude)) * scale
    fun longitude(x: Double): Double = anchorLongitude + (x - anchorX) / scale / RADIAN
    fun latitude(z: Double): Double = StrictMath.asin(StrictMath.tanh(mercator(anchorLatitude) - (z - anchorZ) / scale)) / RADIAN

    companion object {
        private const val EARTH_RADIUS = 6_378_137.0
        private const val RADIAN = PI / 180

        private fun mercator(latitude: Double): Double {
            val sine = StrictMath.sin(latitude * RADIAN)
            return StrictMath.log((1 + sine) / (1 - sine)) / 2
        }

        /** Of a scene whose origin is the world point ([originX], [originY]), over a world laid by [frame]. */
        fun of(frame: RealTrainMotionEngine.WorldFrame, originX: Double, originY: Double): Map3DHorizonProjection {
            val metre = WorldCoordinate.UNITS_PER_METRE.toDouble()
            return Map3DHorizonProjection(
                frame.anchor.latitude / 10_000_000.0, frame.anchor.longitude / 10_000_000.0,
                (frame.middleX - originX) / metre, (frame.middleY - originY) / metre,
            )
        }
    }
}

/**
 * A map's heights file (`heights.dat`, `taiwan_heights.dat`), `TWHG` v1, as
 * iOS's `HeightGrid` reads it: each row on its own, as varint differences with
 * runs of zeros. [file] may be a mapped file and is read in place.
 *
 * Or what the app carries of one (`TWHM` v1, `Android/horizon/pack_horizon_heights.py`,
 * decision 2371): the same header and rows, but one height for each square of
 * [stored] × [stored] cells, its highest. [rows] and [columns] stay the file's own.
 */
internal class Map3DHeightFile private constructor(
    private val file: ByteBuffer,
    val north: Double,
    val west: Double,
    val cellDegrees: Double,
    val rows: Int,
    val columns: Int,
    /** The cells a side of what each height kept stands for: 1 in the file itself. */
    val stored: Int,
) {
    private val storedRows = across(rows, stored)
    private val storedColumns = across(columns, stored)
    private val body = HEADER + 4 * (storedRows + 1)

    private fun offset(row: Int): Int = body + file.getInt(HEADER + 4 * row)

    /**
     * The highest height in each square of [side] × [side] cells, for the squares
     * [wantedRows] down from the grid's north edge and [wantedColumns] across from
     * its west edge, row by row. A square past the grid's end counts only the cells
     * it has, and is 0 with none; a row that does not decode counts as 0. Each row
     * goes from the file's bytes straight into its squares and is kept nowhere.
     */
    fun blockMaxima(wantedRows: IntRange, wantedColumns: IntRange, side: Int = 4): ShortArray {
        require(side > 0 && side % stored == 0) { "A square is made of whole ones of $stored cells a side" }
        val step = side / stored
        val across = wantedColumns.count()
        val maxima = ShortArray(wantedRows.count() * across) { Short.MIN_VALUE }
        if (maxima.isEmpty()) return maxima
        val line = ShortArray(across)
        for ((down, blockRow) in wantedRows.withIndex()) {
            for (row in max(blockRow * step, 0) until min((blockRow + 1) * step, storedRows)) {
                line.fill(Short.MIN_VALUE)
                val isWhole = foldRow(row, step, wantedColumns.first, wantedColumns.last, line)
                for (index in 0 until across) {
                    val height = if (isWhole) line[index] else 0
                    if (maxima[down * across + index] < height) maxima[down * across + index] = height
                }
            }
        }
        for (index in maxima.indices) if (maxima[index] == Short.MIN_VALUE) maxima[index] = 0
        return maxima
    }

    /** [row]'s heights into [line], the highest of each square from [firstBlock] to [lastBlock]; false for a row that does not come to [storedColumns] heights. */
    private fun foldRow(row: Int, side: Int, firstBlock: Int, lastBlock: Int, line: ShortArray): Boolean {
        var index = offset(row)
        val end = offset(row + 1)
        var column = 0
        var height = 0L

        /** The next varint, or -1 where there is none. */
        fun varint(): Long {
            var value = 0L
            var shift = 0
            while (index < end && shift < 35) {
                val byte = file.get(index).toInt() and 0xFF
                index += 1
                value = value or ((byte and 0x7F).toLong() shl shift)
                if (byte < 0x80) return value
                shift += 7
            }
            return -1
        }
        while (index < end) {
            val value = varint()
            if (value < 0) return false
            var count = 1L
            if (value == 0L) {
                count = varint()
                if (count <= 0) return false
            } else {
                height += (value shr 1) xor -(value and 1)
            }
            if (column + count > storedColumns || height < Short.MIN_VALUE || height > Short.MAX_VALUE) return false
            val first = max(column / side, firstBlock)
            val last = min((column + count.toInt() - 1) / side, lastBlock)
            for (block in first..last) if (line[block - firstBlock] < height) line[block - firstBlock] = height.toInt().toShort()
            column += count.toInt()
        }
        return column == storedColumns
    }

    companion object {
        private const val HEADER = 4 + 2 + 2 + 8 * 3 + 4 * 2

        /** How many squares of [side] cells hold [cells] of them, the last maybe not full. */
        private fun across(cells: Int, side: Int): Int = (cells + side - 1) / side

        /** Reads [bytes] from its position to its limit. Throws for a file out of shape, as iOS's `HeightGrid` does; a row is checked as it is read. */
        fun of(bytes: ByteBuffer): Map3DHeightFile {
            val file = bytes.slice().order(ByteOrder.LITTLE_ENDIAN)
            val size = file.limit()
            require(size >= HEADER) { "The heights file is shorter than its header." }
            fun starts(magic: String) = magic.indices.all { file.get(it).toInt() == magic[it].code } && file.getShort(4).toInt() == 1
            val stored = if (starts("TWHG")) 1 else if (starts("TWHM")) file.getShort(6).toInt() else 0
            require(stored in 1..64) { "The file starts with TWHG v1, or TWHM v1 and the cells a side of a square." }
            val north = file.getDouble(8)
            val west = file.getDouble(16)
            val cell = file.getDouble(24)
            val rows = file.getInt(32)
            val columns = file.getInt(36)
            val most = 1 shl 20
            require(north.isFinite() && west.isFinite() && cell > 0 && rows in 1..most && columns in 1..most && size >= HEADER + 4 * (across(rows, stored) + 1)) {
                "The heights grid needs a corner, a positive cell size, its rows and columns and their offsets."
            }
            val kept = across(rows, stored)
            val length = size - (HEADER + 4 * (kept + 1))
            var last = 0
            for (row in 0..kept) {
                val offset = file.getInt(HEADER + 4 * row)
                require(offset >= last && (row > 0 || offset == 0)) { "The heights file's rows are in order and fill it." }
                last = offset
            }
            require(last == length) { "The heights file's rows are in order and fill it." }
            return Map3DHeightFile(file, north, west, cell, rows, columns, stored)
        }
    }
}

/**
 * The heights [RADIUS] round a place, the highest of each 4 × 4 cells of the file
 * (some 230 m), so no summit is lost between the samples. Read once and good
 * until the eye is [Map3DHorizonRingsEngine.WINDOW_SLACK] from its middle. The
 * squares are counted from the file's own corner, so two windows give the same
 * height for the same place.
 */
internal class Map3DHorizonWindow private constructor(
    val centreX: Double,
    val centreZ: Double,
    val rows: Int,
    val columns: Int,
    /** The highest height in each square, whole metres, row by row from the north-west. */
    val maxima: ShortArray,
    /** The scene z of each row's north edge, and last the south edge of the last. */
    private val rowEdges: DoubleArray,
    private val west: Double,
    private val squareWidth: Double,
    /** The file's four edges, in the scene's metres. */
    private val fileWest: Double,
    private val fileEast: Double,
    private val fileNorth: Double,
    private val fileSouth: Double,
) {
    /** The highest ground of the square ([x], [z]) is in, sinking to 0 over the last [EDGE_FADE] before the file's edge; 0 off the file and off the window. */
    fun height(x: Double, z: Double): Double {
        val toEdge = min(min(x - fileWest, fileEast - x), min(z - fileNorth, fileSouth - z))
        if (!(toEdge > 0)) return 0.0
        val column = floor((x - west) / squareWidth).toInt()
        if (column < 0 || column >= columns || z < rowEdges[0] || z >= rowEdges[rows]) return 0.0
        // The rows are nearly even: a guess, then a step or two.
        var row = min(((z - rowEdges[0]) / (rowEdges[rows] - rowEdges[0]) * rows).toInt(), rows - 1)
        while (z < rowEdges[row]) row -= 1
        while (z >= rowEdges[row + 1]) row += 1
        return maxima[row * columns + column] * Map3DHorizonRingsEngine.smoothstep(0.0, EDGE_FADE, toEdge)
    }

    companion object {
        /** 35 km of rings and the 10 km the eye may go before it is read anew. */
        const val RADIUS = 45_000.0

        /** The file's cells a side of a square. */
        const val SIDE = 4

        /** How far inside the file's edge the ground starts to sink, in metres, to the sea at the edge itself. */
        const val EDGE_FADE = 2_000.0

        /** The heights round ([centreX], [centreZ]); `null` where [grid] has none within [RADIUS]. */
        fun of(grid: Map3DHeightFile, projection: Map3DHorizonProjection, centreX: Double, centreZ: Double): Map3DHorizonWindow? {
            if (!centreX.isFinite() || !centreZ.isFinite()) return null
            val square = grid.cellDegrees * SIDE
            fun squares(from: Double, to: Double, cells: Int): IntRange? {
                val first = max(floor(from / square), 0.0)
                val last = min(floor(to / square), ((cells - 1) / SIDE).toDouble())
                return if (first <= last) first.toInt()..last.toInt() else null
            }
            val rows = squares(
                grid.north - projection.latitude(centreZ - RADIUS), grid.north - projection.latitude(centreZ + RADIUS), grid.rows,
            ) ?: return null
            val columns = squares(
                projection.longitude(centreX - RADIUS) - grid.west, projection.longitude(centreX + RADIUS) - grid.west, grid.columns,
            ) ?: return null
            val fileWest = projection.x(grid.west)
            val fileEast = projection.x(grid.west + grid.columns * grid.cellDegrees)
            return Map3DHorizonWindow(
                centreX, centreZ, rows.count(), columns.count(),
                maxima = grid.blockMaxima(rows, columns, SIDE),
                rowEdges = DoubleArray(rows.count() + 1) { projection.z(grid.north - (rows.first + it) * square) },
                west = projection.x(grid.west + columns.first * square),
                squareWidth = (fileEast - fileWest) / grid.columns * SIDE,
                fileWest = fileWest,
                fileEast = fileEast,
                fileNorth = projection.z(grid.north),
                fileSouth = projection.z(grid.north - grid.rows * grid.cellDegrees),
            )
        }
    }
}

/** A colour or a way, three numbers. */
internal data class Map3DHorizonTriple(val x: Double, val y: Double, val z: Double)

/** The air between the eye and the mountains. */
internal data class Map3DHorizonAir(
    /** The colour at the horizon, 0–1 (as the screen shows it, not linear). */
    val fogColour: Map3DHorizonTriple,
    /** How far the weather lets one see, as a share of a clear day: 1, rain 0.76, snow 0.84. */
    val fogFar: Double,
    /** The mountains' own colour now ([Map3DHorizonRingsEngine.ridgeColour]). */
    val ridgeColour: Map3DHorizonTriple,
    /** `null` where the sun does not show. */
    val sun: Sun? = null,
) {
    /** Toward the sun, one long, and its colour. */
    data class Sun(val direction: Map3DHorizonTriple, val colour: Map3DHorizonTriple)
}

/** A landmark seen against the sky this frame, whose colour the mountain behind it must stand off from. */
internal data class Map3DHorizonBeacon(
    /** Radians clockwise from north, and metres from the eye. */
    val azimuth: Double,
    val distance: Double,
    /** Its brightness on the screen, 0–1 ([Map3DHorizonRingsEngine.luma]). */
    val luma: Double,
)

/** The rings' vertices: three numbers a place, and a colour each, red lowest and the marker for its alpha. */
internal class Map3DHorizonVertices(val positions: FloatArray, val colours: IntArray)

/** The four rings of mountains seen from one place: [SEGMENTS] columns to a ring, each a ridge, a shoulder and a foot. */
internal class Map3DHorizonRingsEngine private constructor(
    /**
     * The eye they were worked out from. The vertices' x and z are counted from it
     * (a float cannot hold a place 300 km from the map's origin); their y is the
     * scene's.
     */
    val eyeX: Double,
    val eyeY: Double,
    val eyeZ: Double,
    /** Ring by ring from the nearest, [SEGMENTS] to each. */
    val columns: List<Column>,
) {
    /** One upright of a ring. */
    data class Column(
        /** The way of the ray its highest point was found on. */
        val azimuth: Double,
        /** How far off that point is, and its height over the sea. */
        val distance: Double,
        val ground: Double,
        /** Its angle over the horizon as it is, and as drawn, in radians. */
        val rawElevation: Double,
        val elevation: Double,
        /** Nothing but sea this way: drawn in the fog's own colour. */
        val isSea: Boolean,
        /** How far off it is drawn, and the scene heights there. */
        val place: Double,
        val ridge: Double,
        val shoulder: Double,
        val foot: Double,
    )

    /** Land built further out one way than the rest: the strip ahead of a followed train. */
    data class BuiltStrip(
        /** The way it runs from the eye, radians clockwise from north. */
        val azimuth: Double,
        /** How far it reaches from the eye, and how wide it is each side. */
        val reach: Double,
        val halfWidth: Double,
    ) {
        /** How far along [way] the strip ends; 0 behind. */
        fun exit(way: Double): Double {
            val ahead = StrictMath.cos(way - azimuth)
            val aside = abs(StrictMath.sin(way - azimuth))
            if (!(ahead > 1e-9 && reach > 0)) return 0.0
            return min(reach / ahead, halfWidth / max(aside, 1e-9))
        }
    }

    /** Brightnesses a column keeps out of, and which way it leaves them. */
    internal data class Push(val low: Double, val high: Double, val isUp: Boolean)

    /** Whose mountains they are, and the woods on them by day, 0–1. */
    enum class Region(val ridge: Map3DHorizonTriple) {
        TAIWAN(Map3DHorizonTriple(0.36, 0.45, 0.42)),
        HONG_KONG(Map3DHorizonTriple(0.40, 0.47, 0.44)),
        KANSAI(Map3DHorizonTriple(0.33, 0.41, 0.41)),
        KYUSHU(Map3DHorizonTriple(0.35, 0.43, 0.41)),
        LAPLAND(Map3DHorizonTriple(0.47, 0.54, 0.63)),
        ;

        companion object {
            /** The one a map at ([latitude], [longitude]) is in. */
            fun of(latitude: Double, longitude: Double): Region = when {
                latitude >= 59.5 -> LAPLAND
                latitude in 22.1..22.6 && longitude in 113.8..114.5 -> HONG_KONG
                latitude >= 24 && longitude >= 122.5 -> if (longitude < 133.5) KYUSHU else KANSAI
                else -> TAIWAN
            }
        }
    }

    /** Whether any of it is land. All sea is the fog's colour throughout and need not be drawn. */
    val hasLand: Boolean get() = columns.any { !it.isSea }

    /**
     * The vertices under [air], [VERTEX_COUNT] of them, each with [MARKER] for its
     * alpha: to be made again when the hour, the weather or the landmarks in sight
     * change, without the ground being read again.
     */
    fun vertices(air: Map3DHorizonAir, beacons: List<Map3DHorizonBeacon> = emptyList()): Map3DHorizonVertices {
        val colours = colours(air)
        val pushes = pushes(colours, beacons)
        val positions = FloatArray(VERTEX_COUNT * 3)
        val packed = IntArray(VERTEX_COUNT)
        var vertex = 0
        for (ring in BANDS.indices) {
            for (segment in 0..SEGMENTS) {
                val index = ring * SEGMENTS + segment % SEGMENTS
                val column = columns[index]
                val x = (StrictMath.sin(column.azimuth) * column.place).toFloat()
                val z = (-StrictMath.cos(column.azimuth) * column.place).toFloat()
                for (row in 0 until ROWS_PER_COLUMN) {
                    positions[vertex * 3] = x
                    positions[vertex * 3 + 1] = (if (row == 0) column.ridge else if (row == 1) column.shoulder else column.foot).toFloat()
                    positions[vertex * 3 + 2] = z
                    packed[vertex] = packed(colours[index][row], pushes[index])
                    vertex += 1
                }
            }
        }
        return Map3DHorizonVertices(positions, packed)
    }

    /** Each column's three colours before the landmarks: the mountain's own through the air, and the low sun's in the air. */
    internal fun colours(air: Map3DHorizonAir): List<List<Map3DHorizonTriple>> = columns.map { column ->
        if (column.isSea) return@map List(ROWS_PER_COLUMN) { air.fogColour }
        val clear = clear(column.distance, air.fogFar)
        ROW_CLEAR.map { share ->
            val colour = mix(air.fogColour, air.ridgeColour, clear * share)
            val sun = air.sun
            if (sun == null) colour else mix(colour, sun.colour, scatter(column.azimuth, clear * share, sun.direction))
        }
    }

    /**
     * What each column keeps out of: the brightnesses within [BEACON_CONTRAST] of the
     * landmarks before it, those of a landmark's own segment and the one either side
     * (so the whole width drawn between them does). Bands that meet are left as one.
     * The way out is one for all of a band: that of the ridge behind the landmark, so
     * no colour in between is drawn across it.
     */
    internal fun pushes(colours: List<List<Map3DHorizonTriple>>, beacons: List<Map3DHorizonBeacon>): List<List<Push>> {
        val out = List(columns.size) { mutableListOf<Push>() }
        val near = beacons.filter { it.azimuth.isFinite() && it.distance.isFinite() && it.luma.isFinite() }
            .sortedWith(compareBy({ it.distance }, { it.azimuth }, { it.luma })).take(BEACON_LIMIT)
            .sortedWith(compareBy({ it.luma }, { it.azimuth }, { it.distance }))
        if (near.isEmpty()) return out
        val ahead = near.map {
            val turns = it.azimuth / (2 * PI)
            min(((turns - floor(turns)) * SEGMENTS).toInt(), SEGMENTS - 1)
        }
        for (ring in BANDS.indices) {
            for (segment in 0 until SEGMENTS) {
                val index = ring * SEGMENTS + segment
                if (columns[index].isSea) continue
                var low = 0.0
                var high = 0.0
                var lumas = 0.0
                var count = 0
                fun close() {
                    if (count == 0) return
                    val middle = (low + high) / 2
                    out[index].add(Push(low, high, isUp = low < 0 || (high <= 1 && lumas / count >= middle)))
                }
                for ((beacon, segmentAhead) in near.zip(ahead)) {
                    val apart = (segment - segmentAhead + SEGMENTS) % SEGMENTS
                    if (!(apart <= 1 || apart == SEGMENTS - 1) || !(columns[index].distance > beacon.distance)) continue
                    val from = beacon.luma - BEACON_CONTRAST
                    if (count > 0 && from > high) {
                        close()
                        count = 0
                    }
                    if (count == 0) {
                        low = from
                        lumas = 0.0
                    }
                    high = beacon.luma + BEACON_CONTRAST
                    lumas += luma(colours[ring * SEGMENTS + segmentAhead][0])
                    count += 1
                }
                close()
            }
        }
        return out
    }

    companion object {
        // The shape.

        /** The rings, metres from the eye. The nearest is sampled from 3 km, where the built land ends. */
        val BANDS: List<Pair<Double, Double>> = listOf(3_000.0 to 7_000.0, 7_000.0 to 13_000.0, 13_000.0 to 22_000.0, 22_000.0 to 35_000.0)
        const val SEGMENTS = 128

        /** The ways looked along in each segment. */
        const val RAYS_PER_SEGMENT = 4

        /** The ridge, the shoulder and the foot. */
        const val ROWS_PER_COLUMN = 3

        /** The first column stands again at the end of each ring, so that the rings close. */
        const val VERTEX_COUNT = 4 * (SEGMENTS + 1) * ROWS_PER_COLUMN
        const val TRIANGLE_COUNT = 4 * SEGMENTS * 4

        /** Each sample along a ray lies this much further than the one before. */
        fun step(distance: Double): Double = max(120.0, distance * 0.012)

        /** The Earth's radius as light bends round it: 13 % of its curve is taken back by the air. */
        const val EFFECTIVE_RADIUS = 6_371_000 / (1 - 0.13)

        /** How far the Earth has curved away [distance] metres off. */
        fun drop(distance: Double): Double = distance * distance / (2 * EFFECTIVE_RADIUS)

        /** How much of a peak's angle over the horizon the smoothing leaves at least. */
        const val PEAK_KEPT = 0.85

        /** Ground lower than this is the sea. */
        const val SEA_LEVEL = 1.0

        /** How far under the lowest ground a curtain reaches. */
        const val FOOT_DEPTH = 30.0
        const val SHOULDER_SHARE = 0.7

        /** The nearest a curtain stands, and how far past the built land. */
        const val NEAREST_PLACE = 3_300.0
        const val BUILT_MARGIN = 300.0

        /** How far apart rings pushed out to the same place stand, so that they do not flicker through each other. */
        const val RING_GAP = 25.0

        /** The furthest a curtain is pushed: within [FAR_PLANE]. */
        const val FURTHEST_PLACE = 39_000.0

        // When to work it out again, and whether to draw it.

        /** The far plane a view needs to hold the rings. */
        const val FAR_PLANE = 40_000.0

        /** How far the eye goes, and how far up or down, before the rings are worked out again. */
        const val RING_SLACK = 800.0
        const val RING_SLACK_UP = 200.0

        /** How far the eye goes from a window's middle before it is read again. */
        const val WINDOW_SLACK = 10_000.0

        /** The rings are not drawn when the top of the picture looks further down than this, in degrees. */
        const val LOWEST_TOP_RAY = -2.0

        fun shouldRebuildRing(eyeMove: Double, eyeYDelta: Double): Boolean = eyeMove > RING_SLACK || abs(eyeYDelta) > RING_SLACK_UP
        fun shouldRebuildWindow(distanceFromWindowCentre: Double): Boolean = distanceFromWindowCentre > WINDOW_SLACK
        fun shouldDraw(topRayElevation: Double): Boolean = topRayElevation >= LOWEST_TOP_RAY

        /**
         * The nearest a curtain may stand to the eye, so that it cuts through nothing
         * built: [eyeToTarget] metres seen from above to the camera's target, round
         * which the land is built [edgeReach] far.
         */
        fun placeMinimum(eyeToTarget: Double, edgeReach: Double): Double = max(NEAREST_PLACE, eyeToTarget + edgeReach + BUILT_MARGIN)

        /** Every ray's way, and its x and z a metre along, segment by segment. */
        private val rayAzimuth = DoubleArray(SEGMENTS * RAYS_PER_SEGMENT) { it.toDouble() * 2 * PI / (SEGMENTS * RAYS_PER_SEGMENT).toDouble() }
        private val rayX = DoubleArray(rayAzimuth.size) { StrictMath.sin(rayAzimuth[it]) }
        private val rayZ = DoubleArray(rayAzimuth.size) { -StrictMath.cos(rayAzimuth[it]) }

        /** How far off each ring is sampled. */
        private val samples: List<DoubleArray> = BANDS.map { (from, to) ->
            val out = mutableListOf<Double>()
            var distance = from
            while (distance < to) {
                out.add(distance)
                distance += step(distance)
            }
            out.toDoubleArray()
        }
        private val sampleDrops: List<DoubleArray> = samples.map { ring -> DoubleArray(ring.size) { drop(ring[it]) } }

        /**
         * The rings seen from ([eyeX], [eyeY], [eyeZ]) over [window]'s ground, standing
         * no nearer than [placeMinimum] nor than the end of [strip]. `null` for an eye
         * that is nowhere.
         */
        fun build(
            window: Map3DHorizonWindow,
            eyeX: Double,
            eyeY: Double,
            eyeZ: Double,
            placeMinimum: Double = NEAREST_PLACE,
            strip: BuiltStrip? = null,
        ): Map3DHorizonRingsEngine? {
            if (!eyeX.isFinite() || !eyeY.isFinite() || !eyeZ.isFinite() || !placeMinimum.isFinite()) return null
            val columns = ArrayList<Column>(BANDS.size * SEGMENTS)
            val azimuths = DoubleArray(SEGMENTS)
            val distances = DoubleArray(SEGMENTS)
            val grounds = DoubleArray(SEGMENTS)
            val lows = DoubleArray(SEGMENTS)
            val elevations = DoubleArray(SEGMENTS)
            for (ring in BANDS.indices) {
                val ringSamples = samples[ring]
                val drops = sampleDrops[ring]
                // The highest point against the sky of each segment, and its lowest ground.
                for (segment in 0 until SEGMENTS) {
                    var bestSlope = Double.NEGATIVE_INFINITY
                    var bestRay = 0
                    var bestSample = 0
                    var bestGround = 0.0
                    var low = Double.POSITIVE_INFINITY
                    for (ray in segment * RAYS_PER_SEGMENT until (segment + 1) * RAYS_PER_SEGMENT) {
                        val wayX = rayX[ray]
                        val wayZ = rayZ[ray]
                        for (sample in ringSamples.indices) {
                            val distance = ringSamples[sample]
                            val ground = window.height(eyeX + wayX * distance, eyeZ + wayZ * distance)
                            low = min(low, ground)
                            // The angle grows with its tangent, so the tangents are compared.
                            val slope = (ground - drops[sample] - eyeY) / distance
                            if (slope > bestSlope) {
                                bestSlope = slope
                                bestRay = ray
                                bestSample = sample
                                bestGround = ground
                            }
                        }
                    }
                    azimuths[segment] = rayAzimuth[bestRay]
                    distances[segment] = ringSamples[bestSample]
                    grounds[segment] = bestGround
                    lows[segment] = low
                    elevations[segment] = StrictMath.atan2(bestGround - drops[bestSample] - eyeY, ringSamples[bestSample])
                }
                for (segment in 0 until SEGMENTS) {
                    val raw = elevations[segment]
                    val isSea = grounds[segment] < SEA_LEVEL
                    var place = max(distances[segment], placeMinimum + ring * RING_GAP)
                    if (strip != null) {
                        val exit = strip.exit(azimuths[segment])
                        if (exit > 0) place = max(place, exit + BUILT_MARGIN + ring * RING_GAP)
                    }
                    place = min(place, FURTHEST_PLACE + ring * RING_GAP)
                    val drop = drop(place)
                    var elevation = raw
                    var ridge = -drop
                    if (!isSea) {
                        // 1-2-1 with the segments either side, but a summit keeps most of its
                        // angle. Under the horizon the angle is negative, and "most of" is a
                        // little further down.
                        val before = elevations[(segment + SEGMENTS - 1) % SEGMENTS]
                        val after = elevations[(segment + 1) % SEGMENTS]
                        elevation = max((before + 2 * raw + after) / 4, raw - (1 - PEAK_KEPT) * abs(raw))
                        ridge = eyeY + StrictMath.tan(elevation) * place
                    }
                    val foot = min(lows[segment] - drop, ridge) - FOOT_DEPTH
                    columns.add(
                        Column(
                            azimuths[segment], distances[segment], grounds[segment], raw, elevation, isSea, place, ridge,
                            shoulder = foot + (ridge - foot) * SHOULDER_SHARE, foot = foot,
                        ),
                    )
                }
            }
            return Map3DHorizonRingsEngine(eyeX, eyeY, eyeZ, columns)
        }

        /**
         * The triangles, the same for every ring built: three to a triangle,
         * counter-clockwise seen from the eye. A vertex's number is its ring's × 387,
         * its column's × 3 and its row (0 the ridge, 2 the foot).
         */
        val INDICES: ShortArray = ShortArray(TRIANGLE_COUNT * 3).also { out ->
            var at = 0
            for (ring in BANDS.indices) {
                for (segment in 0 until SEGMENTS) {
                    for (row in 0 until ROWS_PER_COLUMN - 1) {
                        val topLeft = (ring * (SEGMENTS + 1) + segment) * ROWS_PER_COLUMN + row
                        val topRight = topLeft + ROWS_PER_COLUMN
                        for (index in intArrayOf(topLeft, topLeft + 1, topRight + 1, topLeft, topRight + 1, topRight)) out[at++] = index.toShort()
                    }
                }
            }
        }

        // What colour they are.

        /**
         * The alpha every vertex carries, by which the shaders know a mountain (253/255;
         * the landmarks on the skyline are 254, the rest 255): its colour has its air in
         * it, so no light, fog or haze is put on it.
         */
        const val MARKER = 253

        /** What is left of a mountain's own colour on a moonlit night, a channel: dark, the blue least. */
        private val NIGHT_SHARE = Map3DHorizonTriple(0.24, 0.28, 0.36)

        /** The mountains' own colour, [night] from 0 by day to 1. */
        fun ridgeColour(region: Region, night: Double): Map3DHorizonTriple {
            val day = region.ridge
            return mix(day, Map3DHorizonTriple(day.x * NIGHT_SHARE.x, day.y * NIGHT_SHARE.y, day.z * NIGHT_SHARE.z), min(max(night, 0.0), 1.0))
        }

        /** How much of its own colour a mountain [distance] metres off keeps with the weather's [Map3DHorizonAir.fogFar]. */
        fun clear(distance: Double, fogFar: Double): Double =
            0.62 * StrictMath.exp(-max(distance - 3_500, 0.0) / (16_000 * max(fogFar * fogFar, 0.01)))

        /** The ridge's, the shoulder's and the foot's share of that: 9 % and 18 % of it given to the mist lying on the ground. */
        private val ROW_CLEAR = listOf(1.0, 0.91, 0.82)

        /** The most of the sun's colour the air takes toward a low sun. */
        private const val SCATTER_MOST = 0.35

        /** The share of the sun's colour in the air along [azimuth], [clear] of the mountain showing through it. */
        fun scatter(azimuth: Double, clear: Double, sun: Map3DHorizonTriple): Double {
            val level = sqrt(sun.x * sun.x + sun.z * sun.z)
            if (!(level > 1e-6)) return 0.0
            val low = smoothstep(-0.12, 0.02, sun.y) * (1 - smoothstep(0.1, 0.5, sun.y))
            val toward = max((StrictMath.sin(azimuth) * sun.x - StrictMath.cos(azimuth) * sun.z) / level, 0.0)
            val lobe = toward * toward * toward * toward
            return SCATTER_MOST * low * lobe * (1 - clear)
        }

        /** How far a mountain's brightness stands off from the landmark in front, and the most it is moved for it. */
        const val BEACON_CONTRAST = 0.06
        const val BEACON_MOST_PUSH = 0.12

        /** The most landmarks looked at, the nearest first. */
        const val BEACON_LIMIT = 18

        fun luma(c: Map3DHorizonTriple): Double = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z

        private fun mix(a: Map3DHorizonTriple, b: Map3DHorizonTriple, t: Double) =
            Map3DHorizonTriple(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)

        fun smoothstep(low: Double, high: Double, x: Double): Double {
            val t = min(max((x - low) / (high - low), 0.0), 1.0)
            return t * t * (3 - 2 * t)
        }

        /**
         * [colour] moved out of the band of [push] it lies in, by at most
         * [BEACON_MOST_PUSH], and packed as the vertices carry it (red lowest) with
         * [MARKER]. Brighter goes toward white and darker toward black, so the hue
         * stays; the last step is rounded the way it goes, so the contrast is not lost
         * to it.
         */
        internal fun packed(colour: Map3DHorizonTriple, push: List<Push>): Int {
            val now = luma(colour)
            var moved = colour
            var rounding = 0.5
            val band = push.firstOrNull { it.low < now && now < it.high }
            if (band != null) {
                // The way the band leaves by, or the other where that is too far.
                var target = if (band.isUp) band.high else band.low
                val other = if (band.isUp) band.low else band.high
                if (abs(target - now) > BEACON_MOST_PUSH && abs(other - now) <= BEACON_MOST_PUSH && other >= 0 && other <= 1) target = other
                target = min(min(max(max(target, now - BEACON_MOST_PUSH), 0.0), now + BEACON_MOST_PUSH), 1.0)
                if (target > now) {
                    moved = mix(colour, Map3DHorizonTriple(1.0, 1.0, 1.0), (target - now) / (1 - now))
                    rounding = 1 - 1e-6
                } else {
                    moved = Map3DHorizonTriple(colour.x * (target / now), colour.y * (target / now), colour.z * (target / now))
                    rounding = 1e-6
                }
            }
            fun channel(value: Double): Int = min(max(floor(value * 255 + rounding), 0.0), 255.0).toInt()
            return channel(moved.x) or (channel(moved.y) shl 8) or (channel(moved.z) shl 16) or (MARKER shl 24)
        }
    }
}
