package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2380: what `Android/materials/map3d_vertex.mat` draws at a place on the
 * map does not move when the eye does. Filament gives the shader `wp = user - eye`;
 * the ripples, the road's pools of light and the built land's edge read `userAt`,
 * the place on the map. No test here runs a shader: the same sums are done with the
 * numbers the source holds, beside the old ones that read `wp`.
 */
class Map3DWorldPositionShaderTest {
    private val material by lazy { StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText() }

    private fun number(name: String) =
        Regex("const (?:highp )?float $name = ([\\d.]+);").find(material)!!.groupValues[1].toDouble()

    private val wrap by lazy { number("PATTERN_WRAP") }
    private val poolCut by lazy { number("ROAD_POOL_CUT") }

    private data class At(val x: Double, val z: Double) {
        operator fun minus(o: At) = At(x - o.x, z - o.z)
        operator fun plus(o: At) = At(x + o.x, z + o.z)
    }

    /** GLSL's `mod`: never negative. */
    private fun wrapped(p: At) = At(p.x - wrap * floor(p.x / wrap), p.z - wrap * floor(p.z / wrap))

    private fun fract(x: Float) = x - floor(x)

    private fun hash12(x: Float, y: Float): Float {
        var a = fract(x * 0.1031f)
        var b = fract(y * 0.1031f)
        var c = a
        val more = a * (b + 33.33f) + b * (c + 33.33f) + c * (a + 33.33f)
        a += more
        b += more
        c += more
        return fract((a + b) * c)
    }

    private fun roadPoolAt(at: At): Double {
        val cells = wrap / 24
        val gx = at.x / 24
        val gz = at.z / 24
        var nearest = 1e30
        for (i in 0..1) for (j in 0..1) {
            val cx = floor(gx - 0.5) + i
            val cz = floor(gz - 0.5) + j
            val ownX = (cx - cells * floor(cx / cells)).toFloat()
            val ownZ = (cz - cells * floor(cz / cells)).toFloat()
            val offX = gx - (cx + hash12(ownX + 3.1f, ownZ + 3.1f))
            val offZ = gz - (cz + hash12(ownX + 7.7f, ownZ + 7.7f))
            nearest = min(nearest, offX * offX + offZ * offZ)
        }
        return 0.08 + 1.6 * max(exp(-nearest * 576 / 28) - poolCut, 0.0)
    }

    private class Wave(val x: Double, val z: Double, val k: Double, val amp: Double, val speed: Double, val offset: Double)

    /** The four waves as the source has them. */
    private val waves by lazy {
        val n = "(-?[\\d.]+)"
        Regex("rippleWave\\(bent, vec2\\($n, $n\\), $n, $n, $n \\* t(?: \\+ $n)?, footprint, rippleStep\\)").findAll(material).map { found ->
            val v = found.groupValues.drop(1).map { it.ifEmpty { "0" }.toDouble() }
            Wave(v[0], v[1], v[2], v[3], v[4], v[5])
        }.toList().also { assertEquals(4, it.size) }
    }

    /** `rippleSlope` seen from near, where every wave is kept whole. */
    private fun rippleSlope(p: At, t: Double): At {
        val step = 6.2831853 / wrap
        val bend = floor(0.11 / step + 0.5) * step
        val bent = At(p.x + 2 * sin(p.z * bend + t * 0.03), p.z + 2 * sin(p.x * bend - t * 0.03 + 9))
        var slope = At(0.0, 0.0)
        for (wave in waves) {
            val runX = floor(wave.x * wave.k / step + 0.5) * step
            val runZ = floor(wave.z * wave.k / step + 0.5) * step
            val size = wave.amp * wave.k * cos(runX * bent.x + runZ * bent.z + wave.speed * t + wave.offset)
            slope += At(wave.x * size, wave.z * size)
        }
        return At(slope.x * 0.055, slope.z * 0.055)
    }

    private fun apart(a: At, b: At) = hypot(a.x - b.x, a.z - b.z)

    /** Places near and far from the origin, on both sides of it and of where the patterns repeat. */
    private val squares by lazy {
        listOf(
            At(3.25, 8.5), At(137.25, 402.5), At(-1_203.4, 88.8), At(7_487.9, 100.0), At(7_488.1, 7_487.9),
            At(-7_488.2, -14_976.1), At(20_311.7, -41_007.3), At(301_250.6, -188_402.9),
        ).map { base -> (0 until 49).map { base + At(it % 7 * 3.7, it / 7 * 4.3) } }
    }

    /** From an eye 900 m south of [place]: on 50 m, on 500 m, and over where the patterns repeat. */
    private fun eyes(place: At): List<Pair<At, At>> {
        val eye = place + At(0.0, 900.0)
        // 25 m on this side of the next repeat, and as far on the other.
        val seam = At(wrap * (floor(place.x / wrap) + 1), wrap * (floor(place.z / wrap) + 1))
        return listOf(
            eye to eye + At(50.0, 0.0), eye to eye + At(0.0, -50.0),
            eye to eye + At(500.0, 0.0), eye to eye + At(300.0, -400.0),
            At(seam.x - 25, eye.z) to At(seam.x + 25, eye.z), At(eye.x, seam.z - 25) to At(eye.x, seam.z + 25),
        )
    }

    @Test fun thePoolsAndTheRipplesStayWhereTheyAreWhenTheEyeMoves() {
        var poolNow = 0.0
        var rippleNow = 0.0
        val poolOld = DoubleArray(6)
        val rippleOld = DoubleArray(6)
        for (square in squares) for ((move, pair) in eyes(square[0]).withIndex()) for (user in square) {
            val (from, to) = pair
            // What the shader is given, and the place on the map worked back from it.
            val wpFrom = user - from
            val wpTo = user - to
            poolNow = max(poolNow, abs(roadPoolAt(wrapped(wpFrom + from)) - roadPoolAt(wrapped(wpTo + to))))
            poolOld[move] = max(poolOld[move], abs(roadPoolAt(wrapped(wpFrom)) - roadPoolAt(wrapped(wpTo))))
            for (t in listOf(0.0, 12.5)) {
                rippleNow = max(rippleNow, apart(rippleSlope(wrapped(wpFrom + from), t), rippleSlope(wrapped(wpTo + to), t)))
                rippleOld[move] = max(rippleOld[move], apart(rippleSlope(wrapped(wpFrom), t), rippleSlope(wrapped(wpTo), t)))
            }
        }
        println("Eye moved: pool $poolNow, ripple $rippleNow; as it was, pool ${poolOld.toList()}, ripple ${rippleOld.toList()}")
        assertTrue("$poolNow", poolNow < 1e-5)
        assertTrue("$rippleNow", rippleNow < 1e-5)
        // The sums as they were slid with the eye, whichever way it went.
        for (move in 0 until 6) {
            assertTrue("pool, move $move: ${poolOld[move]}", poolOld[move] > 0.5)
            assertTrue("ripple, move $move: ${rippleOld[move]}", rippleOld[move] > 0.03)
        }
    }

    /** In the shader's own 32 bits the place comes back to within a rounding of the map's size: millimetres here. */
    @Test fun in32BitsThePlaceComesBackToMillimetres() {
        var worst = 0.0
        for (square in squares.filter { max(abs(it[0].x), abs(it[0].z)) < 16_000 }) for ((from, to) in eyes(square[0])) for (eye in listOf(from, to)) for (user in square) {
            fun back(at: Double, eyeAt: Double) = ((at.toFloat() - eyeAt.toFloat()) + eyeAt.toFloat()).toDouble()
            val seen = At(back(user.x, eye.x), back(user.z, eye.z))
            worst = max(worst, apart(seen, user))
            assertEquals(roadPoolAt(wrapped(user)), roadPoolAt(wrapped(seen)), 1e-3)
        }
        assertTrue("$worst", worst < 0.003)
    }

    /** One step over a repeat's edge is one step: no seam in the water or the light. */
    @Test fun thePatternsHaveNoSeamWhereTheyRepeat() {
        for (other in listOf(0.0, 100.0, 3_333.3)) for (edge in listOf(-7_488.0, 0.0, 7_488.0)) {
            for ((a, b) in listOf(At(edge - 1e-4, other) to At(edge + 1e-4, other), At(other, edge - 1e-4) to At(other, edge + 1e-4))) {
                assertEquals("$a", roadPoolAt(wrapped(a)), roadPoolAt(wrapped(b)), 1e-3)
                assertEquals("$a", 0.0, apart(rippleSlope(wrapped(a), 3.0), rippleSlope(wrapped(b), 3.0)), 1e-3)
            }
        }
    }

    @Test fun theBuiltLandsEdgeIsMeasuredFromItsMiddle_notFromTheEye() {
        val middle = At(1_000.0, -800.0)
        val reach = Map3DEdgeFade.BUILT_REACH
        // Far off and looking along the ground, only the place on the land counts.
        fun edge(from: At) = Map3DEdgeFade.amount(max(abs(from.x), abs(from.z)).toFloat(), reach, 6_000f, -0.2f)
        for (share in listOf(0.5, 0.85, 0.9, 0.95, 1.0)) for (side in listOf(-1, 1)) {
            val user = middle + At(side * reach * share, 400.0)
            val west = middle + At(-2_400.0, 0.0)
            val east = middle + At(2_400.0, 0.0)
            val now = listOf(west, east).map { eye -> edge((user - eye) + eye - middle) }
            assertEquals("$share", now[0], now[1], 1e-5f)
            assertEquals("$share", if (share <= 0.8) 0f else if (share == 1.0) 1f else 0.5f, now[0], if (share <= 0.8 || share == 1.0) 1e-5f else 0.4f)
            if (share == 0.9) assertEquals("half way through the fade", 0.5f, now[0], 1e-3f)
        }
        // As it was, one place on the edge was all sky from the west and all land from the east.
        val atTheEdge = middle + At(reach.toDouble(), 0.0)
        assertEquals(1f, edge((atTheEdge - (middle + At(-2_400.0, 0.0))) - middle), 0f)
        assertEquals(0f, edge((atTheEdge - (middle + At(2_400.0, 0.0))) - middle), 0f)
        // And where the land lies far from the map's origin, its very middle was sky.
        val farMiddle = At(20_000.0, -12_000.0)
        val eye = farMiddle + At(0.0, 2_400.0)
        assertEquals(1f, edge((farMiddle - eye) - farMiddle), 0f)
        assertEquals(0f, edge((farMiddle - eye) + eye - farMiddle), 0f)
    }
}
