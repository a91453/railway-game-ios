package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.floor

/**
 * Decision 1918: the ground's height in the built land, read back from the mesh
 * GameCoreC made (nothing is worked out twice), for [Map3DTilt.clearPitchDeg].
 * The mesh starts with the terrain: `Scene3DBuilder.addTerrain`'s squares, west
 * to east in rows from north to south, four corners each.
 */
internal class TerrainHeights3D private constructor(
    val minX: Float,
    val minZ: Float,
    private val heights: FloatArray,
) {
    val maxX: Double get() = minX + CELLS * CELL_METRES.toDouble()
    val maxZ: Double get() = minZ + CELLS * CELL_METRES.toDouble()

    /** Decision 2403: the first vertex, in the mesh, of the square that ([x], [z]) is in, or of the nearest. */
    fun cellVertex(x: Float, z: Float): Int {
        val column = floor((x - minX) / CELL_METRES).toInt().coerceIn(0, CELLS - 1)
        val row = floor((z - minZ) / CELL_METRES).toInt().coerceIn(0, CELLS - 1)
        return (row * CELLS + column) * 4
    }

    /** The ground's height at scene ([x], [z]), in metres; not a number outside the built land. */
    fun heightAt(x: Double, z: Double): Double {
        val column = (x - minX) / CELL_METRES
        val row = (z - minZ) / CELL_METRES
        if (!(column >= 0.0 && column <= CELLS && row >= 0.0 && row <= CELLS)) return Double.NaN
        val c = floor(column).toInt().coerceAtMost(CELLS - 1)
        val r = floor(row).toInt().coerceAtMost(CELLS - 1)
        val across = column - c
        val down = row - r
        val northWest = heights[r * CORNERS + c].toDouble()
        val southEast = heights[(r + 1) * CORNERS + c + 1].toDouble()
        // Decision 1938: on the triangle that is drawn. A square is two, cut from its
        // north-west corner to its south-east one; its four corners averaged lie
        // under the drawn ground wherever that cut is a ridge.
        return if (down >= across) {
            val southWest = heights[(r + 1) * CORNERS + c]
            northWest + (southWest - northWest) * down + (southEast - southWest) * across
        } else {
            val northEast = heights[r * CORNERS + c + 1]
            northWest + (northEast - northWest) * across + (southEast - northEast) * down
        }
    }

    companion object {
        /** `addTerrain`'s `step` and `halfCells`. */
        const val CELL_METRES = 120f
        const val HALF_CELLS = 42

        private const val CELLS = HALF_CELLS * 2
        private const val CORNERS = CELLS + 1
        private const val VERTEX_BYTES = 36

        /** How many of the mesh's first vertices are that terrain's. */
        const val VERTEX_COUNT = CELLS * CELLS * 4

        /**
         * The heights in the mesh of [vertexCount] packed vertices; `null` when it
         * does not start with that terrain, and the camera is then held off no ground.
         */
        fun of(vertices: ByteBuffer, vertexCount: Int): TerrainHeights3D? {
            val needed = VERTEX_COUNT
            val data = vertices.duplicate().order(ByteOrder.nativeOrder())
            if (vertexCount < needed || data.limit() < needed * VERTEX_BYTES) return null
            val minX = data.getFloat(0)
            val minZ = data.getFloat(8)
            val heights = FloatArray(CORNERS * CORNERS)
            for (row in 0 until CELLS) {
                for (column in 0 until CELLS) {
                    for (corner in 0 until 4) {
                        // North-west, south-west, south-east, north-east.
                        val c = column + if (corner >= 2) 1 else 0
                        val r = row + if (corner == 1 || corner == 2) 1 else 0
                        val at = ((row * CELLS + column) * 4 + corner) * VERTEX_BYTES
                        val y = data.getFloat(at + 4)
                        val isInPlace = abs(data.getFloat(at) - (minX + c * CELL_METRES)) < 1f &&
                            abs(data.getFloat(at + 8) - (minZ + r * CELL_METRES)) < 1f
                        if (!isInPlace || !y.isFinite()) return null
                        heights[r * CORNERS + c] = y
                    }
                }
            }
            return TerrainHeights3D(minX, minZ, heights)
        }
    }
}
