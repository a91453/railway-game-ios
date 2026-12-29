package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.max
import io.github.a91453.railwaygame.Map3DAdaptiveDrapeEngine as Engine
import io.github.a91453.railwaygame.Map3DAdaptiveDrapeField as Field
import io.github.a91453.railwaygame.Map3DAdaptiveDrapeMesh as Mesh
import io.github.a91453.railwaygame.Map3DDrapeFlatSite as Site
import io.github.a91453.railwaygame.Map3DDrapeGrid as Grid
import io.github.a91453.railwaygame.Map3DDrapeRect as Rect

/**
 * Decision 2373: the finer ground laid over part of the 3D map. The scenes are
 * `Map3DAdaptiveDrapeTests.swift`'s, and `adaptive_drape_ios.txt` is what it
 * writes for them: heights, how each mesh was split, and every vertex.
 */
class Map3DAdaptiveDrapeEngineTest {
    private class Scene(
        val name: String,
        val field: Field,
        val burial: Double = 0.25,
        val sag: Double = 0.5,
        val depth: Int = 4,
        val mask: Map3DDrapeRefineMask? = null,
    ) {
        val mesh: Mesh = Engine.build(field, burial, sag, depth, mask)
    }

    private fun grid(originX: Double = -200.0, originZ: Double = 100.0, height: (row: Int, column: Int) -> Int): Grid =
        checkNotNull(Grid.of(originX, originZ, 53.5, 58.25, 10, 9, ShortArray(90) { height(it / 10, it % 10).toShort() }))

    private fun hill(row: Int, column: Int): Int = if (row < 3) 5 else 5 + (row - 2) * (row - 2) * 4 + column * row * 7 % 13

    private fun ring(vararg places: Int) = DoubleArray(places.size) { places[it].toDouble() }

    private val scenes: List<Scene> by lazy {
        val core = Rect(-60.0, 200.0, 150.0, 430.0)
        val hills = grid(height = ::hill)
        val sites = listOf(
            Site(ring(-20, 300, 40, 290, 50, 340, -10, 350), 40.0, 18.0),
            // An L, left as the map has it.
            Site(ring(90, 220, 140, 220, 140, 240, 110, 240, 110, 270, 90, 270), 25.0, null),
        )
        val river = Site(ring(-60, 380, 150, 400, 150, 415, -60, 395), 15.0, 2.5)
        val sloping = { x: Double, z: Double -> 1 + x / 64 - z / 128 }
        val far = 327_680.0
        val road = doubleArrayOf(far + 80, -far + 90, far + 180, -far + 150, far + 260, -far + 160)
        listOf(
            Scene("flat", Field(grid { _, _ -> 7 }, listOf(core), 60.0) { _, _ -> 7.0 }),
            Scene("slope", Field(hills, listOf(core), 60.0)),
            Scene("based", Field(hills, listOf(core), 60.0, base = sloping), burial = 0.5),
            Scene("sites", Field(hills, listOf(core), 60.0, sites, listOf(river))),
            Scene(
                "masked",
                Field(
                    grid(far, -far) { row, column -> (row * row * 5 + column * 11) % 40 - 9 },
                    listOf(Rect(far + 60, -far + 70, far + 200, -far + 180), Rect(far + 150, -far + 120, far + 300, -far + 330)),
                    45.0,
                ),
                mask = Map3DDrapeRefineMask(listOf(road), 30.0),
            ),
            Scene("capped", Field(hills, listOf(core), 60.0, sites), burial = 0.01, sag = 0.01, depth = 2),
            Scene("off", Field(hills, listOf(core), 60.0, sites, listOf(river), isEnabled = false, base = sloping)),
        )
    }

    private fun digest(indices: IntArray): String {
        var hash = -0x340d631b7bdddcdbL
        for (index in indices) for (byte in 0 until 4) hash = (hash xor (index shr (8 * byte) and 0xFF).toLong()) * 0x100000001B3L
        return "%016x".format(hash)
    }

    // MARK: - The same as iOS's

    @Test
    fun everyHeightQuadAndVertexIsTheOneIosWorksOut() {
        val ios = checkNotNull(javaClass.classLoader?.getResource("adaptive_drape_ios.txt")).readText().trim().lines().map { it.split(" ") }
        var at = 0
        var worst = 0.0
        var compared = 0
        fun compare(told: Double, here: Double) {
            val off = abs(told - here)
            assertTrue("line $at: $told, here $here", off <= 1e-5)
            worst = max(worst, off)
            compared += 1
        }
        for (scene in scenes) {
            val heading = ios[at++]
            assertEquals(listOf("S", scene.name), heading.take(2))
            repeat(heading[2].toInt()) {
                val row = ios[at++]
                assertEquals("H", row[0])
                val x = row[1].toDouble()
                val z = row[2].toDouble()
                compare(row[3].toDouble(), scene.field.weight(x, z))
                compare(row[4].toDouble(), scene.field.height(x, z))
            }
            val told = ios[at++]
            val mesh = scene.mesh
            val stats = mesh.stats
            val here = listOf(
                stats.cells, stats.refinedCells, stats.splits, stats.leaves, stats.stitched, stats.deepest, stats.capped,
                mesh.vertexCount, mesh.triangleCount,
            ).map { it.toString() } + digest(mesh.indices)
            assertEquals("${scene.name}: how it is split and every triangle's corners", told.subList(1, 11), here)
            compare(told[11].toDouble(), stats.worstBurial)
            compare(told[12].toDouble(), stats.worstSag)
            compare(told[13].toDouble(), mesh.originX)
            compare(told[14].toDouble(), mesh.originZ)
            for (vertex in 0 until mesh.vertexCount) {
                val row = ios[at++]
                assertEquals("V", row[0])
                for (axis in 0 until 3) compare(row[1 + axis].toFloat().toDouble(), mesh.positions[vertex * 3 + axis].toDouble())
            }
        }
        assertEquals(ios.size, at)
        assertEquals(7, scenes.size)
        println("Adaptive drape: 7 scenes, ${scenes.sumOf { it.mesh.vertexCount }} vertices, $compared numbers, off iOS's by at most $worst")
    }

    // MARK: - On its own

    /** Each edge has one triangle on either side but at the rim: no gap where fine meets coarse. */
    @Test
    fun noMeshHasAGap() {
        for (scene in scenes.filter { it.name != "masked" }) {
            val mesh = scene.mesh
            val edges = HashSet<Long>()
            for (triangle in mesh.indices.indices step 3) {
                for (side in 0 until 3) {
                    val a = mesh.indices[triangle + side].toLong()
                    val b = mesh.indices[triangle + (side + 1) % 3].toLong()
                    assertTrue(scene.name, edges.add((a shl 32) or b))
                }
            }
            fun place(vertex: Int, axis: Int) = mesh.positions[vertex * 3 + axis]
            val most = listOf(0, 2).associateWith { axis -> (0 until mesh.vertexCount).maxOf { place(it, axis) } }
            for (edge in edges) {
                if ((edge shl 32 or (edge ushr 32)) in edges) continue
                val a = (edge ushr 32).toInt()
                val b = edge.toInt()
                assertTrue("${scene.name}: a gap", listOf(0, 2).any { place(a, it) == place(b, it) && (place(a, it) == 0f || place(a, it) == most[it]) })
            }
        }
    }

    @Test
    fun aSmallPadInsideOneCellIsNotMissed() {
        val pad = Site(ring(-31, 290, -25, 290, -25, 296, -31, 296), 2.0, 20.0)
        val field = Field(grid { _, _ -> 7 }, listOf(Rect(-60.0, 200.0, 150.0, 430.0)), sites = listOf(pad)) { _, _ -> 7.0 }
        val mesh = Engine.build(field, maxDepth = 6)
        assertEquals(6, mesh.stats.deepest)
        assertTrue((0 until mesh.vertexCount).any { mesh.positions[it * 3 + 1] == 20f })
    }

    @Test
    fun whatIsNotSoundDoesNothing() {
        fun made(columns: Int, rows: Int, count: Int, step: Double = 30.0) = Grid.of(0.0, 0.0, step, 30.0, columns, rows, ShortArray(count))
        assertNotNull(made(2, 2, 4))
        assertNull(made(1, 4, 4))
        assertNull(made(0, 0, 0))
        assertNull(made(2, 2, 5))
        assertNull(made(2, 2, 4, 0.0))
        assertNull(made(2, 2, 4, Double.NaN))
        for (ring in listOf(ring(), ring(1, 2), ring(0, 0, 10, 0), ring(0, 0, 10, 0, 10), doubleArrayOf(0.0, 0.0, 10.0, 0.0, Double.NaN, 10.0))) {
            assertFalse(Site(ring, 20.0, 1.0).isSound)
            assertEquals(1.0, Site(ring, 20.0, 1.0).factor(5.0, 0.0), 0.0)
        }
        val hills = grid(height = ::hill)
        assertEquals(0, Engine.build(Field(hills, emptyList())).triangleCount)
        assertEquals(0, Engine.build(Field(hills, listOf(Rect(Double.NaN, 0.0, 1.0, 1.0)))).vertexCount)
        assertEquals(0, Engine.build(Field(hills, listOf(Rect(-60.0, 200.0, 150.0, 430.0))), maxDepth = -3).stats.splits)
        assertTrue(Engine.build(Field(hills, listOf(Rect(-200.0, 100.0, -200.0, 100.0)), 0.0), maxDepth = 99).stats.deepest <= Engine.DEEPEST_ALLOWED)
        // Past the grid's edge, the height at its edge; the rows run south.
        assertEquals(hills.heights[0].toDouble(), hills.height(-9_999.0, -9_999.0), 0.0)
        assertEquals(hills.heights[89].toDouble(), hills.height(9_999.0, 9_999.0), 0.0)
        assertTrue(hills.height(0.0, 500.0) > hills.height(0.0, 100.0))
        assertFalse(Map3DDrapeRefineMask(listOf(ring(), ring(1), ring(1, 2))).refines(1.0, 2.0))
        val mask = Map3DDrapeRefineMask(listOf(ring(-10, -10, -300, -10)))
        assertTrue(mask.refines(-150.0, 130.0) && mask.refines(120.0, -10.0))
        assertFalse(mask.refines(-150.0, 200.0) || mask.refines(200.0, -10.0))
    }
}
