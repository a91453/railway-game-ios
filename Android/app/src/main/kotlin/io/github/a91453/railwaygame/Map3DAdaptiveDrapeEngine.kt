package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2373: a finer ground laid over part of the 3D map (a steep
// hillside, a landmark on a slope, a river bank) without making the whole
// map's 64 m ground finer: one continuous height function, and a mesh that is
// fine only where the ground bends.
//
// The method is ported from the terrain drape of Slop New York
// (https://github.com/mrdoob/slop-newyork) as extended for Taipei in
// https://github.com/hebe13579/slop-taipei, both under the MIT License
// (Copyright (c) 2026 Mr.doob; `assets/licenses/MIT-notices.txt`). Decision
// 2373 lists what is the same and what is not.
//
// This file is the numbers alone, line by line iOS's `Map3DAdaptiveDrape.swift`;
// change both together (`adaptive_drape_ios.txt` compares them). Nothing draws
// them yet.
//
// Everything is in the scene's metres: x east, y up, z south. A ring is flat,
// [x, z, x, z, …], and closes itself.

/** 0 up to 0, 1 from 1 on, level at both ends. */
private fun smoothstep(t: Double): Double = t * t * (3 - 2 * t)

/** A box on the ground. */
internal data class Map3DDrapeRect(val minX: Double, val minZ: Double, val maxX: Double, val maxZ: Double) {
    val isSound: Boolean
        get() = minX.isFinite() && minZ.isFinite() && maxX.isFinite() && maxZ.isFinite() && minX <= maxX && minZ <= maxZ

    /** 1 inside the box, falling to 0 over [feather] metres outside it; 0 for non-finite coordinates. */
    fun weight(x: Double, z: Double, feather: Double): Double {
        if (!x.isFinite() || !z.isFinite()) return 0.0
        val dx = max(max(minX - x, 0.0), x - maxX)
        val dz = max(max(minZ - z, 0.0), z - maxZ)
        val distance = sqrt(dx * dx + dz * dz)
        if (distance <= 0) return 1.0
        return if (feather.isFinite() && distance < feather) smoothstep(1 - distance / feather) else 0.0
    }
}

/** Heights in whole metres at evenly spaced postings, row 0 the northernmost. */
internal class Map3DDrapeGrid private constructor(
    /** Where the north-western posting lies. */
    val originX: Double,
    val originZ: Double,
    /** Metres between postings, east and south. */
    val stepX: Double,
    val stepZ: Double,
    val columns: Int,
    val rows: Int,
    val heights: ShortArray,
) {
    /** The bilinear blend of the four postings round the point; past the grid's edge (or for non-finite coordinates), clamped to the edge. */
    fun height(x: Double, z: Double): Double {
        val across = if (x.isFinite()) min(max((x - originX) / stepX, 0.0), (columns - 1).toDouble()) else 0.0
        val down = if (z.isFinite()) min(max((z - originZ) / stepZ, 0.0), (rows - 1).toDouble()) else 0.0
        val column = min(across.toInt(), columns - 2)
        val row = min(down.toInt(), rows - 2)
        val dx = across - column
        val dz = down - row
        val at = row * columns + column
        return heights[at].toDouble() * (1 - dx) * (1 - dz) + heights[at + 1].toDouble() * dx * (1 - dz) +
            heights[at + columns].toDouble() * (1 - dx) * dz + heights[at + columns + 1].toDouble() * dx * dz
    }

    companion object {
        /** `null` for a grid of less than one cell, a step that is not a length or the wrong number of heights. */
        fun of(originX: Double, originZ: Double, stepX: Double, stepZ: Double, columns: Int, rows: Int, heights: ShortArray): Map3DDrapeGrid? {
            val isSound = originX.isFinite() && originZ.isFinite() && stepX.isFinite() && stepZ.isFinite() && stepX > 0 && stepZ > 0 &&
                columns in 2..(1 shl 20) && rows in 2..(1 shl 20) && heights.size.toLong() == columns.toLong() * rows
            return if (isSound) Map3DDrapeGrid(originX, originZ, stepX, stepZ, columns, rows, heights) else null
        }
    }
}

/** Ground held level inside a ring (a landmark's grounds, a river), easing back to the hillside over [feather] metres outside it. */
internal class Map3DDrapeFlatSite(
    ring: DoubleArray,
    feather: Double,
    /** The height inside the ring; `null` leaves the map's own ground there as it is. */
    val height: Double?,
) {
    val ring: DoubleArray = if (ring.size % 2 == 0) ring else ring.copyOf(ring.size - 1)
    val feather: Double = if (feather > 0) feather else 0.0

    /** The ring's box, [feather] wider all round. */
    private val reach: Map3DDrapeRect? = reachOf(this.ring, feather, height)

    /** Fewer than three corners, or a number that is not one: it does nothing. */
    val isSound: Boolean get() = reach != null

    fun reaches(west: Double, north: Double, east: Double, south: Double): Boolean {
        val reach = reach ?: return false
        return east >= reach.minX && west <= reach.maxX && south >= reach.minZ && north <= reach.maxZ
    }

    /** How much of the hillside is left at a point: 0 inside the ring, 1 from [feather] metres outside it on. */
    fun factor(x: Double, z: Double): Double {
        val reach = reach ?: return 1.0
        if (!(x >= reach.minX && x <= reach.maxX && z >= reach.minZ && z <= reach.maxZ)) return 1.0
        var isInside = false
        var nearest = Double.POSITIVE_INFINITY
        var previous = ring.size - 2
        for (index in ring.indices step 2) {
            val ax = ring[index]
            val az = ring[index + 1]
            val bx = ring[previous]
            val bz = ring[previous + 1]
            if ((az > z) != (bz > z) && x < (bx - ax) * (z - az) / (bz - az) + ax) isInside = !isInside
            val dx = bx - ax
            val dz = bz - az
            val length = dx * dx + dz * dz
            val along = if (length > 0) max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / length)) else 0.0
            val offX = x - (ax + along * dx)
            val offZ = z - (az + along * dz)
            nearest = min(nearest, offX * offX + offZ * offZ)
            previous = index
        }
        if (isInside) return 0.0
        val distance = sqrt(nearest)
        return if (distance < feather) smoothstep(distance / feather) else 1.0
    }

    private companion object {
        fun reachOf(ring: DoubleArray, feather: Double, height: Double?): Map3DDrapeRect? {
            if (ring.size < 6 || !ring.all { it.isFinite() } || !feather.isFinite() || height?.isFinite() == false) return null
            var minX = ring[0]
            var maxX = ring[0]
            var minZ = ring[1]
            var maxZ = ring[1]
            for (index in 2 until ring.size step 2) {
                minX = min(minX, ring[index])
                maxX = max(maxX, ring[index])
                minZ = min(minZ, ring[index + 1])
                maxZ = max(maxZ, ring[index + 1])
            }
            val margin = max(feather, 0.0)
            return Map3DDrapeRect(minX - margin, minZ - margin, maxX + margin, maxZ + margin)
        }
    }
}

/**
 * The one height function everything on the draped ground asks: the ground
 * itself, the roads on it, a building's foot. With one answer there are no two
 * heights to disagree at an edge.
 *
 * `sites` and `waters` are level only inside the boxes: across the feather
 * they go over into the map's own ground as the hillside does. Where a site
 * stands in the water, the site wins.
 */
internal class Map3DAdaptiveDrapeField(
    val grid: Map3DDrapeGrid,
    rects: List<Map3DDrapeRect>,
    feather: Double = FEATHER,
    sites: List<Map3DDrapeFlatSite> = emptyList(),
    waters: List<Map3DDrapeFlatSite> = emptyList(),
    /** Off, every height is the map's own ground. */
    val isEnabled: Boolean = true,
    /** The map's own ground, which the drape leaves and comes back to. */
    private val base: (x: Double, z: Double) -> Double = { _, _ -> 0.0 },
) {
    /** Where the finer heights hold in full. */
    val rects: List<Map3DDrapeRect> = rects.filter { it.isSound }
    val feather: Double = if (feather.isFinite()) max(feather, 0.0) else 0.0

    /** Level grounds, the ones that win where rings overlap first, and after them the water. */
    val levels: List<Map3DDrapeFlatSite> = (sites + waters).filter { it.isSound }

    /** 1 inside a box, 0 from [feather] metres outside every box on; the most any box gives. */
    fun weight(x: Double, z: Double): Double {
        var most = 0.0
        for (rect in rects) {
            most = max(most, rect.weight(x, z, feather))
            if (most >= 1) break
        }
        return most
    }

    fun height(x: Double, z: Double): Double {
        if (!isEnabled) return base(x, z)
        val weight = weight(x, z)
        if (!(weight > 0)) return base(x, z)
        val full = levelled(x, z)
        if (!(weight < 1)) return full
        val ground = base(x, z)
        return ground + (full - ground) * weight
    }

    /** Whether the ground in a box inside one cell of the grid is the grid's own bilinear blend and nothing else. */
    fun isPlain(west: Double, north: Double, east: Double, south: Double): Boolean =
        isEnabled && rects.any { it.minX <= west && it.maxX >= east && it.minZ <= north && it.maxZ >= south } &&
            levels.none { it.reaches(west, north, east, south) }

    /**
     * The finer heights with the level grounds and the water let into them.
     * Between two level grounds the one nearer in its own feather counts for
     * more, without end as its ring is reached, so each ring is met at its own
     * height.
     */
    private fun levelled(x: Double, z: Double): Double {
        var least = 1.0
        var sum = 0.0
        var total = 0.0
        for (level in levels) {
            val factor = level.factor(x, z)
            if (!(factor < 1)) continue
            val height = level.height ?: base(x, z)
            if (!(factor > 1e-9)) return height
            val pull = (1 - factor) / factor
            sum += height * pull
            total += pull
            least = min(least, factor)
        }
        val hillside = grid.height(x, z)
        if (!(total > 0)) return hillside
        val level = sum / total
        return level + (hillside - level) * least
    }

    companion object {
        /** Metres over which the finer heights give way to the map's own ground outside a box. */
        const val FEATHER = 200.0
    }
}

/**
 * Where the ground is worth making finer: within reach of a road. Far from
 * every road an open hillside can be coarse, for there is nothing on it to
 * bury. `roads` are lines, flat like a ring but open.
 */
internal class Map3DDrapeRefineMask(roads: List<DoubleArray>, radius: Double = RADIUS) {
    private val cells: Set<Long>

    init {
        val on = HashSet<Long>()
        for (road in roads) {
            if (!road.all { it.isFinite() }) continue
            for (index in 0 until road.size - 3 step 2) {
                val x = road[index]
                val z = road[index + 1]
                val dx = road[index + 2] - x
                val dz = road[index + 3] - z
                val pieces = max(1, ceil(sqrt(dx * dx + dz * dz) / 10).toInt())
                for (piece in 0..pieces) {
                    val along = piece.toDouble() / pieces
                    on.add(key(index(x + dx * along), index(z + dz * along)))
                }
            }
        }
        val reach = ceil(max(radius, 0.0) / CELL).toInt()
        val cells = HashSet<Long>()
        for (cell in on) {
            val column = cell.toInt()
            val row = (cell shr 32).toInt()
            for (down in -reach..reach) {
                for (across in -reach..reach) cells.add(key(column + across, row + down))
            }
        }
        this.cells = cells
    }

    fun refines(x: Double, z: Double): Boolean = key(index(x), index(z)) in cells

    companion object {
        const val CELL = 25.0
        const val RADIUS = 150.0

        private fun index(place: Double): Int = floor(place / CELL).toInt()
        private fun key(column: Int, row: Int): Long = (row.toLong() shl 32) or (column.toLong() and 0xFFFFFFFFL)
    }
}

/** The draped ground as triangles, seen from above counter-clockwise. */
internal class Map3DAdaptiveDrapeMesh(
    /**
     * The scene's place that [positions] count x and z from (a map is hundreds
     * of kilometres wide, too far for a `Float` to keep millimetres).
     */
    val originX: Double,
    val originZ: Double,
    /** x, y, z of each vertex; y is the scene's own. */
    val positions: FloatArray,
    val indices: IntArray,
    val stats: Stats,
) {
    data class Stats(
        /** Cells of the grid it covers, and how many of them could be split. */
        val cells: Int = 0,
        val refinedCells: Int = 0,
        /** Quads split into four, and quads left at the end. */
        val splits: Int = 0,
        val leaves: Int = 0,
        /** Leaves beside finer ones, drawn as a fan that takes in the finer ones' corners. */
        val stitched: Int = 0,
        val deepest: Int = 0,
        /** Leaves still off by more than allowed when the depth ran out. */
        val capped: Int = 0,
        /** How far the leaves of the refined cells ride over the ground and sag under it, at the points looked at. */
        val worstBurial: Double = 0.0,
        val worstSag: Double = 0.0,
    )

    val vertexCount: Int get() = positions.size / 3
    val triangleCount: Int get() = indices.size / 3
}

/**
 * One mesh over a field's boxes and their feathers: a quad to each cell of the
 * grid, split in four, and again, only where it does not lie on the ground.
 *
 * The quads start on the grid's own lines because the ground bends sharply
 * there and nowhere else: a triangle across such a line is off by its width,
 * one inside a cell by the square of it, so four quads for one leave a quarter
 * of the error.
 */
internal object Map3DAdaptiveDrapeEngine {
    /** Beyond this a cell of 58 m would be cut under 25 cm. */
    const val DEEPEST_ALLOWED = 8

    /**
     * [burialToleranceM] is how far a triangle may ride over the ground (and
     * bury a road on it), [sagToleranceM] how far under it (and leave the road
     * in the air). [mask] keeps the splitting near the roads; without one every
     * cell may be split.
     */
    fun build(
        field: Map3DAdaptiveDrapeField,
        burialToleranceM: Double = 0.02,
        sagToleranceM: Double = 0.10,
        maxDepth: Int = 4,
        mask: Map3DDrapeRefineMask? = null,
    ): Map3DAdaptiveDrapeMesh = Work(field, burialToleranceM, sagToleranceM, maxDepth.coerceIn(0, DEEPEST_ALLOWED)).build(mask)

    /** A corner of a level ground: a place looked at however large the quad round it, so a small pad inside one cell is not missed. */
    private class Pin(val x: Double, val z: Double, val height: Double)

    private class Leaf(val u: Int, val v: Int, val side: Int)

    private class Box(val left: Int, val top: Int, val right: Int, val bottom: Int)

    /** Numbers in a row, without an object for each. */
    private class Floats {
        var values = FloatArray(1_024)
        var size = 0

        fun add(value: Float) {
            if (size == values.size) values = values.copyOf(size * 2)
            values[size++] = value
        }
    }

    private class Ints {
        var values = IntArray(1_024)
        var size = 0

        fun add(value: Int) {
            if (size == values.size) values = values.copyOf(size * 2)
            values[size++] = value
        }
    }

    private class Work(
        private val field: Map3DAdaptiveDrapeField,
        private val burial: Double,
        private val sag: Double,
        /** A cell's side in lattice steps is 2 to this. */
        private val depth: Int,
    ) {
        private val grid = field.grid
        private val side = 1 shl depth
        private var firstColumn = 0
        private var firstRow = 0

        /** Every corner of every quad, by its place on the lattice. */
        private val known = HashMap<Long, Int>()
        private var heights = DoubleArray(1_024)
        private var vertices = 0
        private val positions = Floats()
        private val indices = Ints()
        private val leaves = ArrayList<Leaf>()
        private var cells = 0
        private var refinedCells = 0
        private var splits = 0
        private var stitched = 0
        private var deepest = 0
        private var capped = 0
        private var worstBurial = 0.0
        private var worstSag = 0.0

        /** What [look] has found of the quad in hand. */
        private var over = 0.0
        private var under = 0.0

        private fun x(u: Int): Double = grid.originX + grid.stepX * (firstColumn.toDouble() + u.toDouble() / side)
        private fun z(v: Int): Double = grid.originZ + grid.stepZ * (firstRow.toDouble() + v.toDouble() / side)
        private fun key(u: Int, v: Int): Long = (v.toLong() shl 32) or u.toLong()

        fun build(mask: Map3DDrapeRefineMask?): Map3DAdaptiveDrapeMesh {
            // The cells any box or its feather reaches, each once, by row and
            // then column.
            val boxes = field.rects.map { rect ->
                val left = floor((rect.minX - field.feather - grid.originX) / grid.stepX).toInt()
                val top = floor((rect.minZ - field.feather - grid.originZ) / grid.stepZ).toInt()
                val right = ceil((rect.maxX + field.feather - grid.originX) / grid.stepX).toInt()
                val bottom = ceil((rect.maxZ + field.feather - grid.originZ) / grid.stepZ).toInt()
                Box(left, top, max(right, left + 1), max(bottom, top + 1))
            }
            if (boxes.isEmpty()) return Map3DAdaptiveDrapeMesh(grid.originX, grid.originZ, FloatArray(0), IntArray(0), Map3DAdaptiveDrapeMesh.Stats())
            val left = boxes.minOf { it.left }
            val top = boxes.minOf { it.top }
            firstColumn = left
            firstRow = top
            val pins = field.levels.flatMap { level ->
                (level.ring.indices step 2).map { index ->
                    val x = level.ring[index]
                    val z = level.ring[index + 1]
                    Pin(x, z, field.height(x, z))
                }
            }
            for (row in top until boxes.maxOf { it.bottom }) {
                val spans = boxes.filter { row >= it.top && row < it.bottom }
                if (spans.isEmpty()) continue
                val v = (row - top) * side
                val rowPins = pins.filter { it.z >= z(v) && it.z <= z(v + side) }
                for (column in spans.minOf { it.left } until spans.maxOf { it.right }) {
                    if (spans.none { column >= it.left && column < it.right }) continue
                    val u = (column - left) * side
                    cells += 1
                    if (mask == null || mask.refines(x(u) + grid.stepX / 2, z(v) + grid.stepZ / 2)) {
                        refinedCells += 1
                        split(u, v, side, 0, rowPins)
                    } else {
                        corner(u, v)
                        corner(u, v + side)
                        corner(u + side, v + side)
                        corner(u + side, v)
                        leaves.add(Leaf(u, v, side))
                    }
                }
            }
            for (leaf in leaves) draw(leaf)
            return Map3DAdaptiveDrapeMesh(
                grid.originX + grid.stepX * left,
                grid.originZ + grid.stepZ * top,
                positions.values.copyOf(positions.size),
                indices.values.copyOf(indices.size),
                Map3DAdaptiveDrapeMesh.Stats(cells, refinedCells, splits, leaves.size, stitched, deepest, capped, worstBurial, worstSag),
            )
        }

        private fun add(u: Int, v: Int, height: Double): Int {
            if (vertices == heights.size) heights = heights.copyOf(vertices * 2)
            heights[vertices] = height
            positions.add((grid.stepX * (u.toDouble() / side)).toFloat())
            positions.add(height.toFloat())
            positions.add((grid.stepZ * (v.toDouble() / side)).toFloat())
            return vertices++
        }

        private fun corner(u: Int, v: Int): Int {
            val key = key(u, v)
            known[key]?.let { return it }
            val index = add(u, v, field.height(x(u), z(v)))
            known[key] = index
            return index
        }

        private fun look(nw: Double, sw: Double, se: Double, ne: Double, across: Double, down: Double, height: Double) {
            val plane = if (across >= down) nw + (ne - nw) * across + (se - ne) * down else nw + (sw - nw) * down + (se - sw) * across
            over = max(over, plane - height)
            under = max(under, height - plane)
        }

        /**
         * How far the quad's two triangles ride over the ground ([over]) and
         * sag under it ([under]), at most. On plain ground the most is at the
         * middle of the edge they share, so one look there is exact; where a
         * feather bends the ground as well, a look every quarter of the quad's
         * side and at the pins.
         */
        private fun measure(
            west: Double, north: Double, east: Double, south: Double,
            nw: Double, sw: Double, se: Double, ne: Double, pins: List<Pin>,
        ) {
            val width = east - west
            val length = south - north
            if (field.isPlain(west, north, east, south)) {
                val off = (nw + se) / 2 - field.height(west + width / 2, north + length / 2)
                over = max(off, 0.0)
                under = max(-off, 0.0)
                return
            }
            over = 0.0
            under = 0.0
            for (row in 0..4) {
                for (column in 0..4) {
                    val across = column.toDouble() / 4
                    val down = row.toDouble() / 4
                    look(nw, sw, se, ne, across, down, field.height(west + width * across, north + length * down))
                }
            }
            for (pin in pins) look(nw, sw, se, ne, (pin.x - west) / width, (pin.z - north) / length, pin.height)
        }

        private fun split(u: Int, v: Int, side: Int, level: Int, around: List<Pin>) {
            val west = x(u)
            val north = z(v)
            val east = x(u + side)
            val south = z(v + side)
            val pins = if (around.isEmpty()) around else around.filter { it.x >= west && it.x <= east && it.z >= north && it.z <= south }
            val nw = corner(u, v)
            val sw = corner(u, v + side)
            val se = corner(u + side, v + side)
            val ne = corner(u + side, v)
            measure(west, north, east, south, heights[nw], heights[sw], heights[se], heights[ne], pins)
            val isWithin = over <= burial && under <= sag
            if (isWithin || level >= depth) {
                leaves.add(Leaf(u, v, side))
                deepest = max(deepest, level)
                if (!isWithin) capped += 1
                worstBurial = max(worstBurial, over)
                worstSag = max(worstSag, under)
                return
            }
            splits += 1
            val half = side / 2
            split(u, v, half, level + 1, pins)
            split(u + half, v, half, level + 1, pins)
            split(u, v + half, half, level + 1, pins)
            split(u + half, v + half, half, level + 1, pins)
        }

        /**
         * The corners finer quads have put on the edge from `a` to `b`, in that
         * order. A finer quad halves the edge before it quarters it, so no
         * corner in the middle means none at all.
         */
        private fun between(au: Int, av: Int, bu: Int, bv: Int, found: Ints) {
            if (abs(bu - au) + abs(bv - av) <= 1) return
            val u = (au + bu) / 2
            val v = (av + bv) / 2
            val middle = known[key(u, v)] ?: return
            between(au, av, u, v, found)
            found.add(middle)
            between(u, v, bu, bv, found)
        }

        private fun triangle(a: Int, b: Int, c: Int) {
            indices.add(a)
            indices.add(b)
            indices.add(c)
        }

        private val rim = Ints()

        /**
         * Two triangles, or, beside finer quads, a fan round the middle through
         * every corner on the edges: the edge is then the same edge from both
         * sides, and there is no gap to see through.
         */
        private fun draw(leaf: Leaf) {
            val u = leaf.u
            val v = leaf.v
            val side = leaf.side
            val nw = corner(u, v)
            val sw = corner(u, v + side)
            val se = corner(u + side, v + side)
            val ne = corner(u + side, v)
            rim.size = 0
            rim.add(nw)
            between(u, v, u, v + side, rim)
            rim.add(sw)
            between(u, v + side, u + side, v + side, rim)
            rim.add(se)
            between(u + side, v + side, u + side, v, rim)
            rim.add(ne)
            between(u + side, v, u, v, rim)
            if (rim.size <= 4) {
                triangle(nw, se, ne)
                triangle(nw, sw, se)
                return
            }
            stitched += 1
            val half = side / 2
            val middle = add(u + half, v + half, field.height(x(u + half), z(v + half)))
            for (index in 0 until rim.size) triangle(middle, rim.values[index], rim.values[if (index + 1 == rim.size) 0 else index + 1])
        }
    }
}
