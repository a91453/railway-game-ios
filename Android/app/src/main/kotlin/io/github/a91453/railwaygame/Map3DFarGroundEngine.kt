package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.Point2D
import io.github.a91453.railwaygame.Map3DRoadBedEngine.CHUNK_SIZE
import io.github.a91453.railwaygame.Map3DRoadBedEngine.ChunkKey
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Color
import io.github.a91453.railwaygame.Map3DRoadBedEngine.LAND_CELL_LENGTH
import io.github.a91453.railwaygame.Map3DRoadBedEngine.METRE
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Mesh
import io.github.a91453.railwaygame.Map3DRoadBedEngine.SwiftMath
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Trenches
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vec3
import io.github.a91453.railwaygame.Map3DRoadBedEngine.Vertex

/**
 * Decision 2362 (Android 1:1 port of `Sources/GamePresentation/Map3DFarGround.swift`, decision 2348, and
 * of the levels of `Map3DFarDetail.swift` that say when it is drawn): the ground, simple, from afar.
 *
 * On a real map the ground is cut along every road's bed, the track's trenches, the stations' stairs and
 * the landmarks' terraces: some 2,300 triangles a chunk where the 64 m squares alone are 128. From
 * [GROUND_SWAP_LEVEL] out a chunk draws its squares whole instead, at the same corners in the same colours
 * and lit the same, with a skirt round it. Where the ground was cut the corners go down under what lies in
 * the cut.
 *
 * Pure rules: x east, y up, z south, metres. Nothing draws it yet.
 */
internal object Map3DFarGroundEngine {
    // region The mesh

    /** How far under the lowest thing drawn in a cut the simple ground passes, metres. */
    const val CLEARANCE: Float = 0.3f

    /** How far under the edge of a chunk's simple ground its skirt lies, and how far in and out of the edge it reaches, metres. */
    const val SKIRT: Float = 8f

    /** What a 64 m square of ground is drawn as (`Map3DPalette.GroundKind`). */
    enum class GroundKind(val colour: UInt) {
        PLAIN(Color.rgb(0xECEEF6u)),
        YARD(Color.rgb(0xDEEACFu)),
        PAVED(Color.rgb(0xE4E3DFu)),
        FOREST(Color.rgb(0xD4E8DAu)),
        FIELD(Map3DRealGroundEngine.COLOR_FARM),
        MEADOW(Map3DRealGroundEngine.COLOR_GRASS),
        BARE_GROUND(Color.rgb(0xE4E3DFu)),
        MARSH(Map3DRealGroundEngine.COLOR_WETLAND),
    }

    /** Exact port of `Map3DPalette.ground(mixing:)`: the mean of the squares' colours. */
    fun mixed(kinds: List<GroundKind>): UInt {
        if (kinds.isEmpty()) return GroundKind.PLAIN.colour
        val count = kinds.size.toUInt()
        fun channel(shift: Int): UInt {
            var sum = 0u
            for (kind in kinds) sum += (kind.colour shr shift) and 0xFFu
            return ((sum + count / 2u) / count) shl shift
        }
        return channel(0) or channel(8) or channel(16) or 0xFF00_0000u
    }

    /** The colours of the ground's corners: [kinds], the 64 m squares that are not plain ground. */
    data class GroundTints(val kinds: Map<ChunkKey, GroundKind> = emptyMap()) {
        /** A corner's colour: its four squares' run together. */
        fun corner(row: Int, column: Int): UInt {
            if (kinds.isEmpty()) return GroundKind.PLAIN.colour
            return mixed(
                listOf(row - 1 to column - 1, row - 1 to column, row to column - 1, row to column).map { (r, c) ->
                    kinds[ChunkKey(column = c, row = r)] ?: GroundKind.PLAIN
                },
            )
        }
    }

    /** All that the ground is cut by. Only the track's cuts have a tunnel's bank in them, which fills the cut again. */
    data class Cuts(
        val track: Trenches = Trenches.EMPTY,
        val roadGrade: Trenches = Trenches.EMPTY,
        val roadBed: Trenches = Trenches.EMPTY,
        val stationExits: Trenches = Trenches.EMPTY,
        val terraces: Trenches = Trenches.EMPTY,
    )

    /** How far the two triangles of a square go down: the south-west one (corners a, b, c), then the north-east one (a, c, d). */
    data class Drop(val southWest: Float, val northEast: Float)

    /**
     * What the ground was laid from (`FarGroundState` and `Map3DScene.Builder`). [groundCorner] is the
     * ground's height at the 64 m grid's corner (row, column); [rows] and [columns] the squares laid,
     * `null` on a made-up map; [indexCounts] how many of each chunk's first indices are its ground.
     */
    class Builder(
        private val originX: Double = 0.0,
        private val originY: Double = 0.0,
        private val rows: IntRange?,
        private val columns: IntRange?,
        private val indexCounts: Map<ChunkKey, Int>,
        cuts: Cuts = Cuts(),
        private val tints: GroundTints = GroundTints(),
        private val groundCorner: (row: Int, column: Int) -> Float,
    ) {
        private val all = listOf(cuts.track, cuts.roadGrade, cuts.roadBed, cuts.stationExits, cuts.terraces)
        private val drops = LinkedHashMap<ChunkKey, Drop>()

        /** Exact port of `farGroundDrop(row:column:)`: how far the square's two triangles lie over what is drawn in the cuts through them, [CLEARANCE] with it; 0 where nothing is cut. */
        fun drop(row: Int, column: Int): Drop = drops.getOrPut(ChunkKey(column, row)) {
            val west = gridLine(column, originX)
            val east = gridLine(column + 1, originX)
            val north = gridLine(row, originY)
            val south = gridLine(row + 1, originY)
            val a = groundCorner(row, column)
            val b = groundCorner(row + 1, column)
            val c = groundCorner(row + 1, column + 1)
            val d = groundCorner(row, column + 1)
            var southWest = 0f
            var northEast = 0f
            for ((list, trenches) in all.withIndex()) {
                if (trenches.isEmpty) continue
                for (index in trenches.piecesInBox(west, north, east, south)) {
                    // A tunnel's bank fills the cut round it, over the tunnel.
                    if (list == 0 && index in trenches.borePieces) continue
                    val whole = trenches.pieces[index].ring.map { Point2D(it.x, it.z) }
                    val ring = Map3DRealGroundEngine.clipX(Map3DRealGroundEngine.clipZ(whole, north, south), west, east)
                    if (ring.size < 3) continue
                    val floor = trenches.floors[index]
                    fun under(p: Point2D, plane: Float): Float = plane - floor.height(p.x.toFloat(), p.z.toFloat()) + CLEARANCE
                    for (p in Map3DRealGroundEngine.clipDiagonal(ring, west, north, 1.0)) {
                        val fx = ((p.x - west) / (east - west)).toFloat()
                        val fy = ((p.z - north) / (south - north)).toFloat()
                        southWest = SwiftMath.max(southWest, under(p, a + fx * (c - b) + fy * (b - a)))
                    }
                    for (p in Map3DRealGroundEngine.clipDiagonal(ring, west, north, -1.0)) {
                        val fx = ((p.x - west) / (east - west)).toFloat()
                        val fy = ((p.z - north) / (south - north)).toFloat()
                        northEast = SwiftMath.max(northEast, under(p, a + fx * (d - a) + fy * (c - d)))
                    }
                }
            }
            Drop(southWest, northEast)
        }

        /**
         * Exact port of `farGroundCorner(row:column:)`: the ground's own height, or as far under it as the six
         * triangles that meet there have to go to pass under what is drawn in the cuts through them. By the
         * corner alone, so two chunks beside each other, built together or apart, meet.
         */
        fun corner(row: Int, column: Int): Float {
            val own = drop(row, column)
            val before = drop(row - 1, column - 1)
            var most = own.southWest
            for (each in floatArrayOf(own.northEast, before.southWest, before.northEast, drop(row - 1, column).southWest, drop(row, column - 1).northEast)) {
                most = SwiftMath.max(most, each)
            }
            return groundCorner(row, column) - most
        }

        /** Exact port of `groundCornerNormal(row:column:)`: the ground's smoothed way up at a corner, as the ground near by is lit. */
        fun cornerNormal(row: Int, column: Int): Vec3 {
            val across = (2.0 * LAND_CELL_LENGTH / METRE).toFloat()
            val east = groundCorner(row, column + 1) - groundCorner(row, column - 1)
            val south = groundCorner(row + 1, column) - groundCorner(row - 1, column)
            return Vec3(-east / across, 1f, -south / across).normalized ?: Vec3.UP
        }

        /**
         * Exact port of `farGround(of:)`: chunk [key]'s ground from afar: its 64 m squares whole, two triangles
         * each, and round them a skirt [SKIRT] under it, in the ground's colours. `null` where there is none to
         * draw: a made-up map, or no fewer triangles than the ground as it is and no corner of it went down.
         */
        fun mesh(key: ChunkKey): Mesh? {
            if (rows == null || columns == null) return null
            val indexCount = indexCounts[key] ?: return null
            if (indexCount <= 0) return null
            val myColumns = squares(key.column, columns, originX)
            val myRows = squares(key.row, rows, originY)
            if (myColumns.isEmpty() || myRows.isEmpty()) return null
            val west = myColumns.first()
            val north = myRows.first()
            val wide = myColumns.last() - west + 2
            val tall = myRows.last() - north + 2
            val skirts = 2 * (wide - 1 + tall - 1)
            var lowered = false
            val corners = ArrayList<Vertex>(wide * tall)
            for (row in north until north + tall) {
                for (column in west until west + wide) {
                    val height = corner(row, column)
                    lowered = lowered || height != groundCorner(row, column)
                    val normal = cornerNormal(row, column)
                    corners.add(
                        Vertex(
                            x = gridLine(column, originX).toFloat(), y = height, z = gridLine(row, originY).toFloat(),
                            nx = normal.x, ny = normal.y, nz = normal.z, color = tints.corner(row, column),
                        ),
                    )
                }
            }
            val squares = (wide - 1) * (tall - 1)
            if (!lowered && indexCount / 3 <= 2 * squares + 2 * skirts) return null
            // Round the edge from the north-west corner: down the west side, along the south, up the east and
            // back along the north, as (column, row).
            val edge = (0 until tall - 1).map { 0 to it } +
                (0 until wide - 1).map { it to tall - 1 } +
                (tall - 1 downTo 1).map { wide - 1 to it } +
                (wide - 1 downTo 1).map { it to 0 }
            fun skirt(out: Float): List<Vertex> = edge.map { (column, row) ->
                val vertex = corners[row * wide + column]
                vertex.copy(
                    x = vertex.x + if (column == 0) -out else if (column == wide - 1) out else 0f,
                    y = vertex.y - SKIRT,
                    z = vertex.z + if (row == 0) -out else if (row == tall - 1) out else 0f,
                )
            }
            val mesh = Mesh()
            mesh.vertices.addAll(corners)
            mesh.vertices.addAll(skirt(-SKIRT))
            mesh.vertices.addAll(skirt(SKIRT))
            fun triangles(vararg at: Int) = at.forEach { mesh.indices.add(it.toUInt()) }
            for (row in 0 until tall - 1) {
                for (column in 0 until wide - 1) {
                    val a = row * wide + column
                    val b = a + wide
                    triangles(a, b, b + 1, a, b + 1, a + 1)
                }
            }
            for (place in edge.indices) {
                val next = (place + 1) % edge.size
                val inside = corners.size
                val outside = inside + edge.size
                triangles(inside + place, outside + place, outside + next, inside + place, outside + next, inside + next)
            }
            return mesh
        }

        /** The rows or columns of [laid] whose middle is in chunk number [chunk], as the ground's are. */
        private fun squares(chunk: Int, laid: IntRange, origin: Double): List<Int> {
            val side = CHUNK_SIZE.toDouble()
            val around = SwiftMath.floorInt((origin + chunk.toDouble() * side * METRE) / LAND_CELL_LENGTH)
            val across = SwiftMath.ceilInt(side * METRE / LAND_CELL_LENGTH) + 1
            return (around - 1..around + across).filter {
                val middle = (gridLine(it, origin).toFloat() + gridLine(it + 1, origin).toFloat()) * 0.5f
                it in laid && SwiftMath.floorFloatToInt(middle / CHUNK_SIZE) == chunk
            }
        }
    }

    /** The scene's x (or z) of the world's 64 m grid line [index] (`Map3DScene.Builder.gridLine`). */
    fun gridLine(index: Int, origin: Double): Double = (index.toDouble() * LAND_CELL_LENGTH - origin) / METRE

    // endregion

    // region The distance (Map3DFarDetail)

    /** The size classes: the last is everything from 362 m and what is always drawn. */
    const val RANKS: Int = 18

    /** From this distance out the smallest things are left out. */
    const val FROM: Float = 2_000f

    /** Metres of the smallest thing drawn for each metre the camera is past [FROM]. */
    const val SLOPE: Float = 0.0034f

    /** And metres of it just past [FROM]. */
    const val AT_FROM: Float = 0.35f

    /** The largest thing left out at all, metres (`Map3DFarDetail.most`). */
    const val MOST: Float = 32f

    /** The first level drawn past [FROM] (`Map3DFarDetail.first`, decision 2526). */
    const val FIRST: Int = 2

    /** How near a level's end the last frame's level is kept, either way. */
    const val MARGIN: Float = 1.03f

    /** The smallest size of each class, metres: 1, 1.41, 2, … 362. */
    val SIZES: List<Float> = List(RANKS) { rank ->
        var size = 1f
        repeat(rank) { size *= 1.414_213_5f }
        size
    }

    /** The level a camera at [distance] draws. */
    fun level(distance: Float): Int {
        if (!(distance > FROM)) return 0
        val size = SwiftMath.min(MOST, AT_FROM + (distance - FROM) * SLOPE)
        val found = SIZES.indexOfFirst { it * 1.000_01f >= size }
        return maxOf(FIRST, if (found < 0) RANKS - 1 else found)
    }

    /**
     * The level at [distance] when the last frame drew [was]: the same within [MARGIN] of where it would change;
     * but up to [FROM] always 0, and past it never under [FIRST].
     */
    fun level(distance: Float, was: Int): Int =
        if (!(distance > FROM)) 0 else maxOf(FIRST, minOf(maxOf(was, level(distance / MARGIN)), level(distance * MARGIN)))

    /** The level from which a chunk's ground is drawn simple: the first a camera coming nearer leaves before it can lean. */
    val GROUND_SWAP_LEVEL: Int = (1 until RANKS).firstOrNull {
        (FROM + (SIZES[it - 1] - AT_FROM) / SLOPE) / MARGIN >= Map3DFollowEngine.Camera.LEAN_GONE_FROM
    } ?: (RANKS - 1)

    /**
     * The ground's part of `Map3DFarDetail.Counts`: of the base mesh's first [base] indices, the first
     * [groundSkip] (its ground cut round the roads) are left out, and [farGround] of the simple ground's are
     * drawn instead. Both 0 where the ground is drawn as it is.
     */
    data class Counts(val base: Int, val groundSkip: Int = 0, val farGround: Int = 0) {
        /** The base mesh's indices drawn. */
        val baseRange: IntRange get() = minOf(groundSkip, base) until base
        val baseTriangles: Int get() = (base - minOf(groundSkip, base) + farGround) / 3
    }

    /**
     * What a chunk draws at [level] by a camera [distance] from what it looks at (`Chunk.farCounts(at:)`, then
     * `Map3DFarDetail.drawn(_:distance:)`): nearer than where the camera can lean no chunk's ground is simple,
     * however far off the chunk is. [ground] and [simple] are how many indices the ground as cut and the
     * simple one have; [simple] is 0 where there is none.
     */
    fun drawn(level: Int, distance: Float, base: Int, ground: Int, simple: Int): Counts =
        if (level >= GROUND_SWAP_LEVEL && simple > 0 && !(distance < Map3DFollowEngine.Camera.LEAN_GONE_FROM)) {
            Counts(base, groundSkip = ground, farGround = simple)
        } else {
            Counts(base)
        }

    // endregion
}
