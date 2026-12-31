package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2289: what an anchors file says of a station's landmark, what GameCoreC is told of it, and its rails on the drawn ones. */
class RegionalLandmarkAnchorsStationTest {
    private val square = "[[-50,-20.5],[50,-20.5],[50,20],[-50,20]]"

    private fun anchor(name: String, station: String?) =
        """{"baseHeight":0,"latitude":35,"longitude":135.5,"name":"$name"${station?.let { ""","stationSuppression":$it""" } ?: ""}}"""

    private fun read(station: String?): RegionalLandmarkAnchor = parseRegionalLandmarkAnchors("[${anchor("a", station)}]").single()

    private val kyoto = """{"footprint":$square,"keepsBelow":1.2,"maxRailAboveGround":15,"platformReach":12,"railHeight":11.5,"sink":2.5,"suppressesPlatforms":"elevated"}"""

    @Test
    fun aStationsLandmark_isReadWhole() {
        assertEquals(
            StationLandmark(StationLandmark.Platforms.ELEVATED, 11.5f, 1.2f, 15f, 12f, 2.5f, listOf(-50f, -20.5f, 50f, -20.5f, 50f, 20f, -50f, 20f)),
            read(kyoto).station,
        )
        val plain = read("""{"footprint":$square,"keepsBelow":0,"platformReach":0,"sink":0,"suppressesPlatforms":"none"}""").station!!
        assertNull(plain.railHeight)
        assertNull(plain.maxRailAboveGround)
        assertEquals(StationLandmark.Platforms.NONE, plain.platforms)
    }

    /** A pack from before, another landmark, or a part that is not whole: the landmark stands all the same, as it did. */
    @Test
    fun anAnchorWithoutIt_orWithABrokenOne_staysALandmark() {
        val broken = listOf(
            null, "null", "[]", "{}", "\"all\"",
            """{"footprint":$square,"suppressesPlatforms":"some"}""",
            """{"suppressesPlatforms":"all"}""",
            """{"footprint":[[0,0],[1,1]],"suppressesPlatforms":"all"}""",
            """{"footprint":[[0,0],[1,1],[2]],"suppressesPlatforms":"all"}""",
            """{"footprint":[[0,0],[1,1],[2,"x"]],"suppressesPlatforms":"all"}""",
            """{"footprint":$square,"railHeight":"high","suppressesPlatforms":"all"}""",
            """{"footprint":$square,"railHeight":-1,"suppressesPlatforms":"all"}""",
        )
        for (station in broken) assertEquals("$station", RegionalLandmarkAnchor("a", 35.0, 135.5, 0f), read(station))
    }

    @Test
    fun whatGameCoreIsTold_isTheHeadersLayout() {
        val anchors = parseRegionalLandmarkAnchors(
            "[${anchor("kyoto", kyoto)},${anchor("tower", null)},${anchor("aso", """{"footprint":$square,"suppressesPlatforms":"all"}""")}]",
        )
        val corners = doubleArrayOf(-50.0, -20.5, 50.0, -20.5, 50.0, 20.0, -50.0, 20.0)
        assertArrayEquals(
            doubleArrayOf(35.0, 135.5, 0.0, 2.5, 1.0, 11.5, 15.0, 12.0, 4.0) + corners +
                doubleArrayOf(35.0, 135.5, 0.0, 0.0, 2.0, Double.NaN, Double.NaN, 0.0, 4.0) + corners,
            StationLandmark.pack(anchors), 1e-6,
        )
        assertEquals(0, StationLandmark.pack(anchors.filter { it.station == null }).size)
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        assertTrue(header.contains("#define RG_SUPPRESSED_STATION_HEAD ${StationLandmark.HEAD}\n"))
        for (kind in StationLandmark.Platforms.entries) assertTrue(header.contains("#define RG_SUPPRESS_PLATFORMS_${kind.name} ${kind.code}\n"))
    }

    private val hakata = StationLandmark(StationLandmark.Platforms.NONE, 11.1f, 2.5f, null, 0f, 2.5f, emptyList())

    /** iOS's `stood`: what it keeps as it was, what is under its rails squeezed, what is over them moved as much. */
    @Test
    fun itsRails_goOnTheDrawnOnes() {
        // Its floor at 6 m, so its foot at 3.5; the drawn rails at 12.6, 9.1 over that.
        val fit = StationRailFit.of(hakata, floor = 6f, rails = 12.6f)!!
        assertEquals(9.1f, fit.drawn, 1e-5f)
        assertEquals("its foot", -2.5f, fit.height(-2.5f), 0f)
        assertEquals("its floor", 0f, fit.height(0f), 0f)
        assertEquals("its rails", 12.6f - 6f, fit.height(11.1f - 2.5f), 1e-5f)
        assertEquals("its roof", 30f - 2f, fit.height(30f), 1e-4f)
        // Raised rather than lowered, and never folded over itself.
        val raised = StationRailFit.of(hakata, floor = 6f, rails = 20f)!!
        var last = Float.NEGATIVE_INFINITY
        for (step in -25..400) for (one in listOf(fit, raised)) if (one === raised) {
            val y = one.height(step / 10f)
            assertTrue("$step", y > last)
            last = y
        }
    }

    @Test
    fun withNoRailsThere_itStandsAsItWasBuilt() {
        assertNull(StationRailFit.of(null, 6f, 12f))
        assertNull(StationRailFit.of(hakata.copy(railHeight = null), 6f, 12f))
        assertNull(StationRailFit.of(hakata, 6f, null))
        assertNull(StationRailFit.of(hakata, 6f, Float.NaN))
        assertNull("already on them", StationRailFit.of(hakata.copy(sink = 0f, railHeight = 8f), 6f, 14f))
        assertNull("under what it keeps", StationRailFit.of(hakata, 6f, 5f))
    }

    @Test
    fun theMeshRead_isLeftAlone() {
        val heights = floatArrayOf(-2.5f, 8.6f, 20f)
        val stride = Scene3DAsset.VERTEX_STRIDE_BYTES
        val vertices = ByteBuffer.allocateDirect(3 * stride).order(ByteOrder.nativeOrder())
        for (at in 0 until 3 * stride) vertices.put(at, at.toByte())
        heights.forEachIndexed { vertex, y -> vertices.putFloat(vertex * stride + 4, y) }
        val indices = ByteBuffer.allocateDirect(12).order(ByteOrder.nativeOrder())
        val mesh = PackedMesh3D("a", 3, 3, -1f, -2.5f, -1f, 1f, 20f, 1f, vertices, indices)
        val fitted = StationRailFit.of(hakata, 6f, 12.6f)!!.fitted(mesh)
        assertNotSame(vertices, fitted.vertices)
        for (vertex in 0 until 3) {
            assertEquals(heights[vertex], vertices.getFloat(vertex * stride + 4), 0f)
            for (at in 0 until stride) if (at !in 4..7) assertEquals(vertices.get(vertex * stride + at), fitted.vertices.get(vertex * stride + at))
        }
        assertEquals(6.6f, fitted.vertices.getFloat(stride + 4), 1e-5f)
        assertEquals(18f, fitted.maxY, 1e-4f)
        assertEquals(-2.5f, fitted.minY, 0f)
        assertEquals(0, fitted.vertices.position())
        assertEquals(3 * stride, fitted.vertices.remaining())
    }

    /** What only a device can run, held by its source. */
    @Test
    fun theMap_tellsTheGameWhatStands_andTheGameBuildsItsLandByIt() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        // Only what is standing, once it stands: a landmark over the budget leaves its station as it was.
        assertTrue(map.indexOf("controller.applyRegionalLandmarks(spots, meshes)") < map.indexOf("latestOnLandmarksDrawn("))
        assertTrue(map.contains("latestOnLandmarksDrawn(spots.map { it.anchor }.filter { it.name in drawn })"))
        assertTrue(StringsAndWiringTestSources.source("GameScreen.kt").contains("onLandmarksDrawn = { landmarks -> session.setDrawnLandmarks(landmarks) }"))
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        // Told the same again, the land is not built again: the map would tell, and be given land, for ever.
        assertTrue(session.contains("if (GameCoreNative.setSuppressedStations(ctx.world, StationLandmark.pack(stations)) == 1) {"))
        // Another world starts with none, as its handle does.
        assertTrue(session.contains("ctx.world = newWorld\n        stationLandmarks = emptyList()"))
        // The same world with a line bought in it, or a train's cars changed, is another handle, told of those still standing before it is drawn.
        val goesOn = session.substringAfter("    private fun goOnIn(").substringBefore("\n    }\n")
        assertTrue(
            goesOn.indexOf("ctx.world = world\n") in 0 until
                goesOn.indexOf("GameCoreNative.setSuppressedStations(ctx.world, StationLandmark.pack(stationLandmarks))"),
        )
        val bought = session.substringAfter("    internal fun acquireRealLines(").substringBefore("\n    }\n")
        assertTrue(bought.indexOf("goOnIn(ctx, bought.world)") in 0 until bought.indexOf("rebuildWorldGeometry(ctx)"))
        assertEquals("every handle there is", 2, Regex("ctx\\.world = ").findAll(session).count())
    }
}
