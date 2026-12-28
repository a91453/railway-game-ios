package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStreetLifeEngine.REGIONAL_KINDS
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import io.github.a91453.railwaygame.StreetVehicleMeshes.Shape
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.sqrt

/** Decision 2343: the regions' own lorries and taxis, beside what iOS's `Map3DRegionalVehicles` made (`street_life_ios.txt`, `M` and `P`). */
class StreetRegionalVehiclesTest {
    private val ios = checkNotNull(javaClass.classLoader?.getResource("street_life_ios.txt")).readText().trim().lines().map { it.split(" ") }
    private val meshes: StreetVehicleMeshes by lazy {
        val build = StringsAndWiringTestSources.mainDir().absoluteFile.parentFile!!.parentFile!!.resolve("build/generated/streetVehicles")
        checkNotNull(StreetVehicleMeshes.decode(build.resolve(StreetVehicleMeshes.ASSET).readBytes()))
    }
    private val lorries = REGIONAL_KINDS.filter { it >= SpecialKind.HEAVY_TRUCK_TAIWAN }

    /** Metres, length by width by height. */
    private val sizes = mapOf(
        SpecialKind.JAPAN_TAXI to listOf(4.64f, 1.78f, 1.58f), SpecialKind.FINLAND_TAXI to listOf(4.63f, 1.78f, 1.63f),
        SpecialKind.HEAVY_TRUCK_TAIWAN to listOf(9f, 2.5f, 3.3f), SpecialKind.HEAVY_TRUCK_JAPAN to listOf(8.2f, 2.35f, 3.35f),
        SpecialKind.HEAVY_TRUCK_HONG_KONG to listOf(10f, 2.5f, 3.75f), SpecialKind.HEAVY_TRUCK_FINLAND to listOf(12f, 2.55f, 4.1f),
    )

    /** A drawn triangle, x ahead, y up, z right. */
    private class Triangle(val points: List<FloatArray>, val colour: Int, val isLamp: Boolean) {
        private val normal = run {
            val (a, b, c) = points
            val u = FloatArray(3) { b[it] - a[it] }
            val v = FloatArray(3) { c[it] - a[it] }
            floatArrayOf(u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        }
        private val size = sqrt(normal[0] * normal[0] + normal[1] * normal[1] + normal[2] * normal[2])
        val area = size / 2
        fun middle(axis: Int) = points.sumOf { it[axis].toDouble() } / 3
        private fun out(p: FloatArray) = (0..2).sumOf { (normal[it] / size * (p[it] - points[0][it])).toDouble() }

        /** Whether it lies in [other]'s plane, facing alike, and overlaps it by more than a sliver. */
        fun covers(other: Triangle): Boolean {
            if ((0..2).sumOf { (normal[it] / size * other.normal[it] / other.size).toDouble() } <= 0.999 || abs(out(other.points[0])) >= 0.002) return false
            for ((first, second) in listOf(this to other, other to this)) for (at in 0..2) {
                val a = first.points[at]
                val b = first.points[(at + 1) % 3]
                val edge = FloatArray(3) { b[it] - a[it] }
                val n = first.normal
                val across = floatArrayOf(edge[1] * n[2] - edge[2] * n[1], edge[2] * n[0] - edge[0] * n[2], edge[0] * n[1] - edge[1] * n[0])
                val length = sqrt(across[0] * across[0] + across[1] * across[1] + across[2] * across[2])
                if (second.points.all { p -> (0..2).sumOf { ((p[it] - a[it]) * across[it] / length).toDouble() } > -0.002 }) return false
            }
            return true
        }
    }

    private val own = 0x00010203

    private fun mesh(kind: SpecialKind, isFar: Boolean) = meshes.mesh(Map3DStreetLifeEngine.mesh(kind, isFar), own)

    private fun triangles(mesh: PackedMesh3D): List<Triangle> = List(mesh.indexCount / 3) { triangle ->
        val at = IntArray(3) { mesh.indices.getInt((triangle * 3 + it) * 4) * 36 }
        Triangle(at.map { from -> FloatArray(3) { mesh.vertices.getFloat(from + it * 4) } }, mesh.vertices.getInt(at[0] + 20), mesh.vertices.get(at[0] + 32).toInt() == 4)
    }

    @Test
    fun theyAreAsBigAsTheySay_onTheirWheels_andFewTriangles() {
        assertEquals(sizes.keys.toList(), REGIONAL_KINDS)
        for ((kind, size) in sizes) {
            assertEquals(size[0], kind.length, 0f)
            val count = listOf(false, true).map { isFar ->
                val mesh = mesh(kind, isFar)
                val name = mesh.name
                assertEquals(name, size[0], mesh.maxX - mesh.minX, 0.02f)
                assertEquals(name, size[1], mesh.maxZ - mesh.minZ, 0.02f)
                assertEquals(name, size[2], mesh.maxY, 0.02f)
                assertEquals(name, 0f, mesh.minY, 0.01f)
                assertEquals(name, 0f, mesh.minX + mesh.maxX, 0.03f)
                assertEquals(name, 0f, mesh.minZ + mesh.maxZ, 0.01f)
                val triangles = triangles(mesh)
                assertEquals("$name: none was without an area", meshes.triangles(Map3DStreetLifeEngine.mesh(kind, isFar)), triangles.size)
                for (triangle in triangles) {
                    assertTrue(name, triangle.area > 1e-6f)
                    assertTrue(name, triangle.points.all { point -> point.all(Float::isFinite) })
                }
                assertTrue("$name takes a paint", triangles.any { it.colour == own or (0xFF shl 24) })
                val lamps = triangles.filter { it.isLamp }
                assertTrue("$name headlamps", lamps.any { it.middle(0) > size[0] * 0.35 })
                assertTrue("$name tail lamps", lamps.any { it.middle(0) < -size[0] * 0.35 })
                triangles.size
            }
            assertTrue("$kind $count", count[1] * 2 < count[0] && count[1] <= 160 && count[0] <= if (kind in lorries) 420 else 1_334)
        }
        // None is as many as the heaviest bus the streets had.
        assertTrue(REGIONAL_KINDS.all { mesh(it, false).indexCount < meshes.mesh(Map3DStreetLifeEngine.mesh(StreetModel.COACH_BUS), 0).indexCount })
    }

    @Test
    fun theirMeshesAreIOSs() {
        val rows = ios.filter { it[0] == "M" }
        assertEquals(REGIONAL_KINDS.size * 2, rows.size)
        for (row in rows) {
            val mesh = meshes.mesh(StreetVehicleMeshes.NAMES.indexOf(row[1]), own)
            assertEquals(row[1], row[2].toInt(), mesh.indexCount / 3)
            // iOS's y is to the left, its z up.
            val box = listOf(mesh.minX, -mesh.maxZ, mesh.minY, mesh.maxX, -mesh.minZ, mesh.maxY)
            for ((told, made) in row.drop(3).zip(box)) assertEquals(row[1], told.toFloat(), made, 0.0006f)
            // By paint: how many, their area, and where they are.
            val made = triangles(mesh).groupBy { (if (it.colour == own or (0xFF shl 24)) "own" else Integer.toHexString(it.colour)) to "${it.isLamp}" }
            val paints = ios.filter { it[0] == "P" && it[1] == row[1] }
            assertEquals(row[1], paints.map { it[2] to it[3] }.toSet(), made.keys)
            for (paint in paints) {
                val faces = made.getValue(paint[2] to paint[3])
                val told = paint.joinToString(" ")
                assertEquals(told, paint[4].toInt(), faces.size)
                val sums = listOf(faces.sumOf { it.area.toDouble() }, faces.sumOf { it.middle(0) * it.area }, -faces.sumOf { it.middle(2) * it.area }, faces.sumOf { it.middle(1) * it.area })
                for ((ios, sum) in paint.drop(5).zip(sums)) assertEquals(told, ios.toDouble(), sum, 0.005)
            }
        }
    }

    /** Each piece's every edge is another face's the other way round, and its faces look out of it. */
    @Test
    fun everyPieceIsClosedWithItsFacesOut() {
        val nothing = Shape("", IntArray(0), BooleanArray(0), FloatArray(0), IntArray(0))
        for (kind in REGIONAL_KINDS) for (isFar in listOf(false, true)) {
            // A taxi's own pieces alone: the saloon is the packed one.
            val shape = StreetRegionalVehicles.shape(kind, isFar, saloon = nothing)
            assertTrue(shape.faces.withIndex().all { (at, value) -> value in 0 until if (at % 4 == 3) shape.paints.size else shape.points.size / 3 })
            val faces = shape.faces.toList().chunked(4) { it.take(3) }
            val edges = faces.flatMap { (a, b, c) -> listOf(a to b, b to c, c to a) }
            assertEquals("${shape.name}: once each", edges.size, edges.toSet().size)
            assertTrue("${shape.name} is closed", edges.toSet().let { all -> all.all { (a, b) -> b to a in all } })
            val piece = IntArray(shape.points.size / 3) { it }
            fun root(at: Int): Int = if (piece[at] == at) at else root(piece[at])
            for ((a, b) in edges) piece[root(a)] = root(b)
            fun point(at: Int, axis: Int) = shape.points[at * 3 + axis].toDouble()
            for ((first, own) in faces.groupBy { root(it[0]) }) {
                val volume = own.sumOf { corners ->
                    val (u, v, w) = corners.map { corner -> List(3) { point(corner, it) - point(first, it) } }
                    u[0] * (v[1] * w[2] - v[2] * w[1]) + u[1] * (v[2] * w[0] - v[0] * w[2]) + u[2] * (v[0] * w[1] - v[1] * w[0])
                }
                assertTrue("${shape.name} faces out: $volume", volume > 0)
            }
        }
    }

    /** Two colours in one plane would flicker. */
    @Test
    fun noTwoColoursShareAPlane() {
        for (kind in lorries) for (isFar in listOf(false, true)) {
            val triangles = triangles(mesh(kind, isFar))
            for ((at, a) in triangles.withIndex()) for (b in triangles.drop(at + 1)) {
                if (a.colour != b.colour) assertTrue("$kind $isFar", !a.covers(b))
            }
        }
    }

    @Test
    fun theTaxisHaveTheirSigns() {
        for (isFar in listOf(false, true)) {
            val lamp = triangles(mesh(SpecialKind.JAPAN_TAXI, isFar)).filter { it.isLamp && it.middle(1) > 1.5 }
            assertTrue("the lit lamp on its roof", lamp.isNotEmpty())
            val light = triangles(mesh(SpecialKind.FINLAND_TAXI, isFar)).filter { it.colour == StreetRegionalVehicles.TAKSI_YELLOW }
            assertTrue("the yellow light", light.isNotEmpty() && light.all { it.isLamp && it.middle(1) > 1.38 })
        }
        val japan = triangles(mesh(SpecialKind.JAPAN_TAXI, false))
        val letters = triangles(mesh(SpecialKind.FINLAND_TAXI, false)).filter { it.colour == StreetRegionalVehicles.TAKSI_LETTERS && it.middle(1) > 1.44 }
        for (end in listOf(1, -1)) {
            val plate = japan.filter { it.colour == StreetRegionalVehicles.COMMERCIAL_PLATE && it.middle(0) * end > 0 }.flatMap { it.points }
            // 33 cm by 16.5 cm, as Japan's plates are.
            assertEquals(0.33f, plate.maxOf { it[2] } - plate.minOf { it[2] }, 0.001f)
            assertEquals(0.165f, plate.maxOf { it[1] } - plate.minOf { it[1] }, 0.001f)
            // T on the reader's left: the car's right (+z) for one in front of it, its left for one behind.
            val face = letters.filter { it.middle(0) * end > 0 }
            assertTrue("T, end $end", face.any { it.middle(2) * end > 0.2 })
            assertTrue("I, end $end", face.any { it.middle(2) * end < -0.24 })
        }
    }
}
