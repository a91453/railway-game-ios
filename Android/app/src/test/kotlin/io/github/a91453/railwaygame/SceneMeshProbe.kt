package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.floor

/** Decision 2403: what of a 3D mesh lies under or over a place, looked up from its vertices and indices. */
internal class SceneMeshProbe {
    class Triangle(val part: String, val a: Point, val b: Point, val c: Point, val normal: Point, val colour: Int, val surface: Int) {
        /** The side it is drawn from, not of a metre's length. */
        val front: Point get() = (b - a).cross(c - a)

        /** Its height at ([x], [z]), or `null` beside it or standing upright. */
        fun heightAt(x: Float, z: Float): Float? {
            fun cross(p: Point, q: Point) = (q.x - p.x).toDouble() * (z - p.z) - (q.z - p.z).toDouble() * (x - p.x)
            val ab = cross(a, b)
            val bc = cross(b, c)
            val ca = cross(c, a)
            val whole = ab + bc + ca
            if (!(kotlin.math.abs(whole) > 1e-6)) return null
            if (ab / whole < -1e-9 || bc / whole < -1e-9 || ca / whole < -1e-9) return null
            return ((a.y * bc + b.y * ca + c.y * ab) / whole).toFloat()
        }

        /** Its size seen from above, square metres. */
        val area: Double get() = kotlin.math.abs((b.x - a.x).toDouble() * (c.z - a.z) - (b.z - a.z).toDouble() * (c.x - a.x)) / 2
    }

    val triangles = ArrayList<Triangle>()
    private val cells = HashMap<Pair<Int, Int>, ArrayList<Triangle>>()

    fun add(part: String, mesh: PackedMesh3D?) {
        if (mesh != null) add(part, mesh.vertices, mesh.indices, 0 until mesh.indexCount)
    }

    fun add(part: String, vertices: ByteBuffer, indices: ByteBuffer, range: IntRange) {
        val data = vertices.duplicate().order(ByteOrder.nativeOrder())
        val order = indices.duplicate().order(ByteOrder.nativeOrder())
        fun point(at: Int) = Point(data.getFloat(at), data.getFloat(at + 4), data.getFloat(at + 8))
        for (first in range step 3) {
            val at = List(3) { order.getInt((first + it) * 4) * 36 }
            val (x, y, z, w) = List(4) { data.getShort(at[0] + 12 + it * 2) / 32767f }
            val triangle = Triangle(
                part, point(at[0]), point(at[1]), point(at[2]),
                // The quaternion turning (0, 0, 1).
                Point(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y)),
                data.getInt(at[0] + 20), data.get(at[0] + 32).toInt(),
            )
            triangles += triangle
            val points = listOf(triangle.a, triangle.b, triangle.c)
            for (column in cell(points.minOf { it.x })..cell(points.maxOf { it.x })) {
                for (row in cell(points.minOf { it.z })..cell(points.maxOf { it.z })) cells.getOrPut(column to row) { ArrayList() } += triangle
            }
        }
    }

    /** What is seen looking straight down at ([x], [z]), highest first: only what faces up. */
    fun under(x: Float, z: Float): List<Pair<Float, Triangle>> =
        cells[cell(x) to cell(z)].orEmpty().filter { it.front.y > 0f }.mapNotNull { each -> each.heightAt(x, z)?.let { it to each } }.sortedByDescending { it.first }

    private fun cell(value: Float) = floor(value / 60f).toInt()
}
