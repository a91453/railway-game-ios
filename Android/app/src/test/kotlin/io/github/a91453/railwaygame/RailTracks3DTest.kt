package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1972: the rails and bridges read back from the drawn land, and the post that stands beside them. */
class RailTracks3DTest {
    private class Mesh {
        val vertices = ArrayList<FloatArray>()
        val colours = ArrayList<Int>()

        fun square(colour: Int, vararg corners: FloatArray) {
            for (corner in corners) {
                vertices += corner
                colours += (colour shr 16 and 0xFF) or (colour and 0xFF00) or (colour and 0xFF shl 16) or (0xFF shl 24)
            }
        }

        /** `Scene3DMesh.addBeam`: its top, its right side and its left. */
        fun beam(ax: Float, az: Float, bx: Float, bz: Float, top: Float, bottom: Float, half: Float, topColour: Int, sideColour: Int) {
            val length = hypot(bx - ax, bz - az)
            val rx = -(bz - az) / length * half
            val rz = (bx - ax) / length * half
            fun at(x: Float, y: Float, z: Float) = floatArrayOf(x, y, z)
            square(topColour, at(ax - rx, top, az - rz), at(ax + rx, top, az + rz), at(bx + rx, top, bz + rz), at(bx - rx, top, bz - rz))
            square(sideColour, at(ax + rx, bottom, az + rz), at(bx + rx, bottom, bz + rz), at(bx + rx, top, bz + rz), at(ax + rx, top, az + rz))
            square(sideColour, at(bx - rx, bottom, bz - rz), at(ax - rx, bottom, az - rz), at(ax - rx, top, az - rz), at(bx - rx, top, bz - rz))
        }

        fun track(points: List<Pair<Float, Float>>, y: Float = 10f, onBridge: Boolean = false) {
            for ((a, b) in points.zipWithNext()) {
                val length = hypot(b.first - a.first, b.second - a.second)
                val rx = -(b.second - a.second) / length * 0.72f
                val rz = (b.first - a.first) / length * 0.72f
                if (onBridge) beam(a.first, a.second, b.first, b.second, y - 0.15f, y - 1.95f, 2.8f, 0x7A746B, RailTracks3D.STEEL_HEX)
                for (side in listOf(-1, 1)) {
                    beam(
                        a.first + rx * side, a.second + rz * side, b.first + rx * side, b.second + rz * side,
                        y, y - 0.16f, 0.1f, RailTracks3D.RAIL_TOP_HEX, 0x5B5F66,
                    )
                }
            }
        }

        fun read(): RailTracks3D {
            val data = ByteBuffer.allocateDirect(vertices.size * 36).order(ByteOrder.nativeOrder())
            for ((at, vertex) in vertices.withIndex()) {
                for (axis in 0..2) data.putFloat(at * 36 + axis * 4, vertex[axis])
                data.putInt(at * 36 + 20, colours[at])
            }
            return RailTracks3D.of(data, vertices.size)
        }
    }

    private fun straight(z: Float, from: Int = 0, to: Int = 600) = (from..to step 24).map { it.toFloat() to z }

    @Test
    fun theTrackIsFound_fromBesideItsMiddle_eitherWay() {
        val rails = Mesh().apply { square(1, floatArrayOf(0f, 0f, 0f)); track(straight(5f)) }.read()
        assertEquals(50, rails.railCount)
        assertEquals(0, rails.deckCount)
        for (yaw in listOf(0.0, Math.PI)) {
            val at = rails.trackAt(TrackPoint(100.0, 10.3, 5.4, yaw))!!
            assertEquals(5.0, at.z, 1e-3)
            assertEquals(100.0, at.x, 1e-3)
            assertEquals(10.0, at.y, 1e-3)
            assertEquals(yaw, at.yaw, 1e-6)
        }
        assertNull("another level", rails.trackAt(TrackPoint(100.0, 18.0, 5.0, 0.0)))
        assertNull("across it", rails.trackAt(TrackPoint(100.0, 10.0, 5.0, 1.5)))
        assertNull(rails.trackAt(TrackPoint(100.0, 10.0, 30.0, 0.0)))
        assertNull(rails.trackAt(TrackPoint(Double.NaN, 10.0, 5.0, 0.0)))
        assertNull(Mesh().read().trackAt(TrackPoint(0.0, 0.0, 0.0, 0.0)))
    }

    @Test
    fun theWayFollowsACurve_andEndsAtThePortal() {
        val curve = (0..40).map { it * 20 / 600f }.map { 600 * sin(it) to 600 - 600 * cos(it) }
        val rails = Mesh().apply { track(curve) }.read()
        val posts = OpticalFlow3D().step(TrackPoint(0.0, 10.0, 0.0, 0.0), 40f, false, rails)
        assertEquals(12, posts.size)
        for (post in posts) assertEquals(2.7, abs(hypot(post.x, post.z - 600) - 600), 0.15)
        val short = Mesh().apply { track(straight(0f, to = 120)) }.read()
        assertEquals(4, OpticalFlow3D().step(TrackPoint(1.0, 10.0, 0.0, 0.0), 40f, false, short).size)
    }

    @Test
    fun postsStandOutsideTheOutermostTrack_andNotBesideAPlatform() {
        val rails = Mesh().apply { for (z in listOf(0f, 4f, 8f)) track(straight(z)) }.read()
        val posts = rails.postsAt(TrackPoint(300.0, 10.0, 0.0, 0.0))!!
        assertEquals(2.7, posts.left, 0.01)
        assertEquals(10.7, posts.right, 0.01)
        rails.stations = listOf(StationPlace("S", 0.0, 0.0, false, sceneX = 340f, sceneZ = 0f))
        assertNull(rails.postsAt(TrackPoint(300.0, 10.0, 0.0, 0.0)))
        assertNotNull(rails.postsAt(TrackPoint(200.0, 10.0, 0.0, 0.0)))
    }

    @Test
    fun aSteelBridge_isKnownByItsDeck_andItsPostsStandOnTheParapet() {
        val rails = Mesh().apply { track(straight(0f, to = 240)); track(straight(0f, 240, 480), onBridge = true) }.read()
        assertFalse(rails.isOnBridge(TrackPoint(100.0, 10.0, 0.0, 0.0)))
        assertTrue(rails.isOnBridge(TrackPoint(300.0, 10.0, 0.0, 0.0)))
        assertFalse("a train passing under it", rails.isOnBridge(TrackPoint(300.0, 3.0, 0.0, 0.0)))
        assertTrue(rails.postsAt(TrackPoint(300.0, 10.0, 0.0, 0.0))!!.top > 0.75f)
        assertFalse("no land known", rails.isElevated(TrackPoint(300.0, 10.0, 0.0, 0.0)))
    }

    /**
     * Decision 2349: a canted curve of 300 m in pieces of 2 to 5 m, its rails turned
     * about the inner one: the track's middle is found all along it, joints on its
     * outer side too, at the inner rail's height.
     */
    @Test
    fun aCantedCurve_isFoundAllAlong_atItsInnerRailsHeight() {
        val sine = 0.105f / 1.12f
        val radius = 300f
        val angles = generateSequence(0f to 0) { (at, n) -> at + (2 + n % 4) / radius to n + 1 }.takeWhile { it.first < 1f }.map { it.first }.toList()
        val rails = Mesh().apply {
            // A left curve: its middle at (0, −300), so the right rail is the outer one.
            for ((a, b) in angles.zipWithNext()) for (rail in listOf(-0.72f, 0.72f)) {
                val along = floatArrayOf(kotlin.math.cos((a + b) / 2), -sin((a + b) / 2))
                fun corner(angle: Float, across: Float): FloatArray {
                    val x = radius * sin(angle) - along[1] * (rail + across)
                    val z = radius * (cos(angle) - 1) + along[0] * (rail + across)
                    return floatArrayOf(x, 10f + (rail + across + 0.72f) * sine, z)
                }
                square(RailTracks3D.RAIL_TOP_HEX, corner(a, -0.1f), corner(a, 0.1f), corner(b, 0.1f), corner(b, -0.1f))
            }
        }.read()
        assertEquals((angles.size - 1) * 2, rails.railCount)
        var angle = 0.02f
        while (angle < angles.last() - 0.02f) {
            val found = rails.trackAt(TrackPoint(radius * sin(angle).toDouble(), 10.0, radius * (cos(angle) - 1.0), -angle.toDouble()))
            assertNotNull("no gap at $angle", found)
            assertEquals(10.0, found!!.y, 1e-3)
            angle += 0.05f / radius
        }
        assertNotNull(rails.ahead(TrackPoint(1.0, 10.0, 0.0, 0.0), 250.0))
    }

    @Test
    fun theColours_areGameCoresOwn() {
        val scene = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        assertTrue(scene.contains("static let railTop = rgb(0x%06X)".format(RailTracks3D.RAIL_TOP_HEX)))
        assertTrue(scene.contains("static let steel = rgb(0x%06X)".format(RailTracks3D.STEEL_HEX)))
        assertTrue(scene.contains("(ay - gA > ${RailTracks3D.ELEVATED_METRES})"))
        assertTrue(scene.contains("return r | (g << 8) | (b << 16) | 0xFF00_0000"))
    }

    @Test
    fun thePost_isAClosedBoxAMetreHigh_everyFaceOutward() {
        val mesh = FlowPostMesh.build()
        assertEquals(mesh.vertexCount * 36, mesh.vertices.remaining())
        assertEquals(mesh.indexCount * 4, mesh.indices.remaining())
        assertTrue(mesh.indexCount / 3 * SpeedSense3D.MOST_FLOW_ANCHORS <= 300)
        fun at(vertex: Int) = FloatArray(3) { mesh.vertices.getFloat(vertex * 36 + it * 4) }
        for (triangle in 0 until mesh.indexCount / 3) {
            val index = IntArray(3) { mesh.indices.getInt((triangle * 3 + it) * 4) }
            val (a, b, c) = index.map(::at)
            val e = FloatArray(3) { b[it] - a[it] }
            val f = FloatArray(3) { c[it] - a[it] }
            val across = floatArrayOf(e[1] * f[2] - e[2] * f[1], e[2] * f[0] - e[0] * f[2], e[0] * f[1] - e[1] * f[0])
            val size = hypot(hypot(across[0], across[1]), across[2])
            // The normal its tangent frame gives: (0, 0, 1) turned by the quaternion.
            val q = FloatArray(4) { mesh.vertices.getShort(index[0] * 36 + 12 + it * 2) / 32_767f }
            val normal = floatArrayOf(2 * (q[0] * q[2] + q[3] * q[1]), 2 * (q[1] * q[2] - q[3] * q[0]), 1 - 2 * (q[0] * q[0] + q[1] * q[1]))
            val middle = FloatArray(3) { (a[it] + b[it] + c[it]) / 3 - if (it == 1) 0.5f else 0f }
            for (axis in 0..2) assertEquals("triangle $triangle", across[axis] / size, normal[axis], 1e-3f)
            assertTrue((0..2).sumOf { (across[it] * middle[it]).toDouble() } > 0)
        }
    }
}
