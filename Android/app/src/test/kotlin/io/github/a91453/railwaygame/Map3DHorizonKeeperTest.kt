package io.github.a91453.railwaygame

import java.io.File
import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sqrt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.Map3DHorizonRingsEngine as Rings
import io.github.a91453.railwaygame.Map3DHorizonTriple as Triple3

/** Decision 2371: when the mountains round the 3D map are worked out again, what of them is drawn, and the heights the app carries for it. */
class Map3DHorizonKeeperTest {
    private val built = StringsAndWiringTestSources.mainDir().absoluteFile.parentFile!!.parentFile!!.resolve("build/generated/horizon")

    private fun packed(region: String): Map3DHeightFile {
        val file = built.resolve(Map3DHorizonLand.assetPath(region))
        assertTrue("$region: made by the build's horizonHeights", file.isFile)
        return Map3DHeightFile.of(ByteBuffer.wrap(file.readBytes()))
    }

    private val projection = Map3DHorizonProjection(22.2932198, 114.168548, 0.0, 0.0)
    private val hongKong by lazy { Map3DHorizonLand(packed("hongKong"), projection) }

    private fun view(x: Double = 0.0, y: Double = 60.0, z: Double = 0.0, place: Double = 7_500.0, top: Double = 10.0) = Map3DHorizonView(x, y, z, place, top)

    private fun look(fog: Double = 0.9, fogFar: Double = 1.0, sun: Map3DHorizonAir.Sun? = null, beacons: List<Map3DHorizonBeacon> = emptyList()) =
        Map3DHorizonLook(Map3DHorizonAir(Triple3(fog, fog, fog), fogFar, Rings.ridgeColour(Rings.Region.HONG_KONG, 0.0), sun), beacons)

    // region The heights the app carries

    @Test fun theHeightsPackedAreTheOnesTheFileGives() {
        val whole = Map3DHeightFile.of(ByteBuffer.wrap(StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks/hongkong/heights.dat").readBytes()))
        val small = packed("hongKong")
        assertEquals(1, whole.stored)
        assertEquals(Map3DHorizonWindow.SIDE, small.stored)
        assertEquals(listOf(whole.north, whole.west, whole.cellDegrees), listOf(small.north, small.west, small.cellDegrees))
        assertEquals(whole.rows to whole.columns, small.rows to small.columns)
        // In the middle, half over the file's edge and off it altogether.
        val away = (whole.rows * whole.cellDegrees * 111_000) / 2
        for ((x, z) in listOf(0.0 to 0.0, 9_000.0 to -4_000.0, 0.0 to away, 2e6 to 0.0)) {
            val one = Map3DHorizonWindow.of(whole, projection, x, z)
            val other = Map3DHorizonWindow.of(small, projection, x, z)
            assertEquals("$x $z", one == null, other == null)
            if (one == null || other == null) continue
            assertArrayEquals("$x $z", one.maxima, other.maxima)
            val a = Rings.build(one, x, 60.0, z)
            val b = Rings.build(other, x, 60.0, z)
            assertEquals("$x $z", a?.columns, b?.columns)
        }
        assertTrue("a whole number of squares only", runCatching { small.blockMaxima(0..1, 0..1, side = 6) }.isFailure)
    }

    @Test fun everyMapHasItsHeights() {
        for ((region, latitude, longitude) in listOf(
            Triple("taiwan", 25.0478, 121.517), Triple("hongKong", 22.2932, 114.1685), Triple("fukuoka", 33.5898, 130.4207),
            Triple("jp-kansai", 34.7025, 135.4959), Triple("rovaniemi", 66.5039, 25.7294),
        )) {
            val here = Map3DHorizonProjection(latitude, longitude, 0.0, 0.0)
            val window = checkNotNull(Map3DHorizonWindow.of(packed(region), here, 0.0, 0.0)) { region }
            assertTrue(region, checkNotNull(Rings.build(window, 0.0, 60.0, 0.0)).hasLand)
        }
        assertEquals("one for each map, and no more", 5, built.resolve("horizon").listFiles()!!.count { it.extension == "bin" })
    }

    @Test fun aFileOutOfShapeIsRefused() {
        val good = built.resolve(Map3DHorizonLand.assetPath("hongKong")).readBytes()
        fun refused(change: (ByteArray) -> ByteArray) = runCatching { Map3DHeightFile.of(ByteBuffer.wrap(change(good.copyOf()))) }.isFailure
        assertFalse(refused { it })
        assertTrue("no squares", refused { it.also { b -> b[6] = 0 } })
        assertTrue("another version", refused { it.also { b -> b[4] = 2 } })
        assertTrue("cut short", refused { it.copyOf(it.size - 1) })
        assertTrue("empty", refused { ByteArray(0) })
    }

    // endregion
    // region When they are worked out

    private fun Map3DHorizonKeeper.does(view: Map3DHorizonView, seconds: Double, look: Map3DHorizonLook = look()): Map3DHorizonKeeper.Job? =
        job(view, seconds) { look }?.also { assertTrue(finished(it.run())) }

    @Test fun nothingRunsWhileAllStandsStill() {
        val keeper = Map3DHorizonKeeper()
        assertNull("no map", keeper.job(view(), 0.0) { error("not asked") })
        keeper.show(hongKong)
        assertNull("not in the picture", keeper.job(view(top = -2.5), 0.0) { error("not asked") })
        assertNull("nowhere", keeper.job(view(x = Double.NaN), 0.0) { error("not asked") })
        val first = checkNotNull(keeper.job(view(), 0.0) { look() })
        assertFalse(first.onlyPaints)
        assertNull("one at a time", keeper.job(view(x = 5_000.0), 0.0) { error("not asked") })
        val made = first.run()
        assertNotNull(made.vertices)
        assertTrue(keeper.finished(made))
        assertTrue(keeper.holdsAny)
        assertNull("the light is not looked at yet", keeper.job(view(), 0.05) { error("not asked") })
        var asked = 0
        assertNull("the light is the same", keeper.job(view(), 1.0) { asked += 1; look() })
        assertEquals(1, asked)
        // Another light: another coat on the same rings.
        val coat = checkNotNull(keeper.does(view(), 2.0, look(fog = 0.8)))
        assertTrue(coat.onlyPaints)
        assertSame(made.rings, coat.rings)
    }

    @Test fun theEyeMovesOn() {
        val keeper = Map3DHorizonKeeper().apply { show(hongKong) }
        keeper.does(view(), 0.0)
        assertNull(keeper.does(view(x = 790.0), 0.01))
        val on = checkNotNull(keeper.does(view(x = 810.0), 0.02))
        assertFalse(on.onlyPaints)
        assertNotNull("the window still does", on.window)
        assertNotNull("up", keeper.does(view(x = 810.0, y = 270.0), 0.03))
        assertNotNull("the built land reaches further", keeper.does(view(x = 810.0, y = 270.0, place = 9_000.0), 0.04))
        val far = checkNotNull(keeper.does(view(x = 10_100.0, y = 270.0), 0.05))
        assertNull("read again", far.window)
        // Off the file: looked for once, and not again until the eye has gone on.
        val off = checkNotNull(keeper.does(view(x = 3e6), 1.0))
        assertNull(off.window)
        assertNull(keeper.does(view(x = 3e6), 2.0))
        assertNotNull(keeper.does(view(x = 3.02e6), 3.0))
    }

    @Test fun workOfAnotherMapIsNotTaken() {
        val keeper = Map3DHorizonKeeper().apply { show(hongKong) }
        val late = checkNotNull(keeper.job(view(), 0.0) { look() }).run()
        keeper.letGo()
        assertFalse(keeper.finished(late))
        assertFalse(keeper.holdsAny)
        val again = checkNotNull(keeper.job(view(), 0.0) { look() }).run()
        keeper.show(null)
        assertFalse(keeper.finished(again))
        assertNull(keeper.job(view(), 1.0) { look() })
    }

    @Test fun theLightThatMatters() {
        val base = look()
        assertFalse(base.differs(look()))
        assertFalse(base.differs(look(fog = 0.9 + 0.5 / 255)))
        assertTrue(base.differs(look(fog = 0.9 + 1.5 / 255)))
        assertTrue(base.differs(look(fogFar = 0.95)))
        assertTrue("not a number", base.differs(look(fog = Double.NaN)))
        val sun = Map3DHorizonAir.Sun(Triple3(1.0, 0.0, 0.0), Triple3(1.0, 0.8, 0.6))
        assertTrue(base.differs(look(sun = sun)))
        assertFalse(look(sun = sun).differs(look(sun = sun)))
        assertTrue(look(sun = sun).differs(look(sun = sun.copy(direction = Triple3(0.999, 0.045, 0.0)))))
        val tower = Map3DHorizonBeacon(3.14, 5_000.0, 0.3)
        assertTrue(base.differs(look(beacons = listOf(tower))))
        assertFalse("round the back", look(beacons = listOf(tower)).differs(look(beacons = listOf(tower.copy(azimuth = tower.azimuth - 2 * PI)))))
        assertTrue(look(beacons = listOf(tower)).differs(look(beacons = listOf(tower.copy(azimuth = 3.0)))))
    }

    @Test fun theFramesLightIsWhatTheyArePaintedIn() {
        val l = FloatArray(40)
        l[1] = 1f
        for (at in 4..6) l[at] = 0.9f
        for (at in 8..10) l[at] = 0.6f
        for (at in 24..26) l[at] = 1f
        val land = Map3DSkylineBeaconsEngine.Land(0.0, 0.0, Map3DEdgeFade.BUILT_REACH, 2_600f, 6_200f, 1f, 0.92f)
        val eye = SpeedSense3D.Eye(0.0, 60.0, 0.0, 0.0, 60.0, -100.0)
        fun tower(z: Double) = Map3DSkylineBeaconsEngine.Placed("taipei101", 0.0, z, 0f, 508f, 6_000, Triple3(0.4, 0.6, 0.6))
        fun of(vararg placed: Map3DSkylineBeaconsEngine.Placed) =
            Map3DHorizonLook.of(l, Triple3(0.8, 0.85, 0.9), 1f, Rings.Region.TAIWAN, placed.toList(), land, eye)
        assertNull("no sun up", of().air.sun)
        assertEquals("no landmark", emptyList<Map3DHorizonBeacon>(), of().beacons)
        val seen = of(tower(-5_000.0), tower(-13_000.0), tower(0.0)).beacons.single()
        assertEquals("north", 0.0, seen.azimuth, 1e-6)
        assertEquals(5_000.0, seen.distance, 10.0)
        assertTrue("${seen.luma}", seen.luma in 0.1..0.9)
        l[28] = 0.5f
        l[29] = 0.4f
        l[30] = 0.25f
        val sun = checkNotNull(of().air.sun)
        assertEquals("half shown, half the fog's", (0.8 + 1.0) / 2, sun.colour.x, 1e-6)
    }

    // endregion
    // region Where they stand

    @Test fun theyStandClearOfTheBuiltLandsCorners() {
        assertEquals(Map3DEdgeFade.BUILT_REACH * sqrt(2.0), Map3DHorizonView.LAND_REACH, 1e-6)
        val eye = SpeedSense3D.Eye(1_000.0, 200.0, 0.0, 900.0, 180.0, 0.0)
        val seen = Map3DHorizonView.of(eye, 45.0, 0.5, 0.0, 0.0, landX = 0.0, landZ = 0.0)
        assertEquals(1_000 + Map3DHorizonView.LAND_REACH + Rings.BUILT_MARGIN, seen.placeMinimum, 1e-6)
        val keeper = Map3DHorizonKeeper().apply { show(hongKong) }
        val made = checkNotNull(keeper.job(seen, 0.0) { look() }).run()
        val vertices = checkNotNull(made.vertices)
        // As far as the eye may go before they are worked out again, no curtain stands on the land.
        var nearest = Double.POSITIVE_INFINITY
        for (vertex in 0 until Rings.VERTEX_COUNT) {
            nearest = minOf(nearest, hypot(vertices.getFloat(vertex * 36).toDouble(), vertices.getFloat(vertex * 36 + 8).toDouble()))
        }
        assertTrue("$nearest", nearest >= seen.placeMinimum + Rings.RING_SLACK - 1)
        assertTrue(Rings.FURTHEST_PLACE < Rings.FAR_PLANE)
    }

    @Test fun theHighestTheCameraLooks() {
        fun top(pitch: Double, aspect: Double = 1.0, shiftY: Double = 0.0): Double {
            val down = Math.toRadians(pitch)
            val eye = SpeedSense3D.Eye(0.0, 0.0, 0.0, 0.0, -kotlin.math.sin(down) * 100, -kotlin.math.cos(down) * 100)
            return Map3DHorizonView.topRay(eye, 40.0, aspect, 0.0, shiftY)
        }
        assertEquals("level: half the lens up", 20.0, top(0.0), 1e-9)
        assertEquals(-10.0, top(30.0, aspect = 0.01), 0.01)
        assertEquals("a wide picture's corners look nearer the horizon when it looks down", true, top(50.0, aspect = 2.0) > top(50.0, aspect = 0.5))
        assertTrue("the picture moved up shows less sky", top(0.0, shiftY = 0.5) < 20.0)
        val nowhere = SpeedSense3D.Eye(0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
        assertTrue(Map3DHorizonView.topRay(nowhere, 40.0, 1.0, 0.0, 0.0).isNaN())
        assertFalse(view(top = Double.NaN).showsMountains)
    }

    // endregion
    // region What is drawn

    private val rings by lazy { checkNotNull(Rings.build(checkNotNull(Map3DHorizonWindow.of(hongKong.grid, projection, 0.0, 0.0)), 0.0, 60.0, 0.0, 8_300.0)) }

    @Test fun theVerticesAreTheMaterials() {
        val look = look()
        val made = Map3DHorizonMesh.vertices(rings, look)
        assertTrue(made.isDirect)
        assertEquals(Rings.VERTEX_COUNT * Scene3DAsset.VERTEX_STRIDE_BYTES, made.remaining())
        val plain = rings.vertices(look.air, look.beacons)
        for (vertex in 0 until Rings.VERTEX_COUNT) {
            val at = vertex * Scene3DAsset.VERTEX_STRIDE_BYTES
            for (axis in 0..2) assertEquals(plain.positions[vertex * 3 + axis], made.getFloat(at + axis * 4), 0f)
            assertEquals("a mountain's mark", 253, made.get(at + Scene3DAsset.VERTEX_ALPHA_AT).toInt() and 0xFF)
            assertEquals("no surface of its own", 0, made.getInt(at + 32))
            assertEquals("an upright frame", Short.MAX_VALUE, made.getShort(at + 18))
            // The ridge and the shoulder are the engine's, as iOS's.
            if (vertex % 3 != 2) assertEquals(plain.colours[vertex], made.getInt(at + 20))
        }
    }

    /** From high over the haze a curtain's foot is the fog's own colour, so it does not end in a line; from the ground it is its own. */
    @Test fun theFootMeltsIntoTheFog() {
        val window = checkNotNull(Map3DHorizonWindow.of(hongKong.grid, projection, 0.0, 0.0))
        val look = look(fog = 0.8)
        fun furthest(eyeY: Double): Int {
            val high = checkNotNull(Rings.build(window, 0.0, eyeY, 0.0, 8_300.0))
            val made = Map3DHorizonMesh.vertices(high, look)
            // The nearest ring, whose foot is seen the furthest under the horizon.
            return (0..Rings.SEGMENTS).maxOf { column -> abs((made.get((column * 3 + 2) * 36 + 20).toInt() and 0xFF) - 204) }
        }
        assertTrue("${furthest(1_500.0)}", furthest(1_500.0) <= 1)
        assertTrue("${furthest(20.0)}", furthest(20.0) > 20)
    }

    @Test fun everyFaceIsTurnedToTheEye() {
        val made = Map3DHorizonMesh.vertices(rings, look())
        val indices = Map3DHorizonMesh.indices()
        assertEquals(Rings.TRIANGLE_COUNT * 3 * 4, indices.remaining())
        var seen = 0
        for (triangle in 0 until Rings.TRIANGLE_COUNT) {
            val p = List(3) { corner ->
                val at = indices.getInt((triangle * 3 + corner) * 4)
                assertTrue(at in 0 until Rings.VERTEX_COUNT)
                DoubleArray(3) { axis -> made.getFloat(at * 36 + axis * 4) - if (axis == 1) rings.eyeY else 0.0 }
            }
            fun side(corner: Int, axis: Int) = p[corner][axis] - p[0][axis]
            val n = doubleArrayOf(
                side(1, 1) * side(2, 2) - side(1, 2) * side(2, 1), side(1, 2) * side(2, 0) - side(1, 0) * side(2, 2),
                side(1, 0) * side(2, 1) - side(1, 1) * side(2, 0),
            )
            val size = sqrt(n.sumOf { it * it })
            if (size < 1) continue
            seen += 1
            // Counter-clockwise from the eye: its front, which Filament keeps, looks at it.
            assertTrue("$triangle", (0..2).sumOf { n[it] * -p[0][it] } / size > 0)
        }
        assertTrue("$seen", seen > Rings.TRIANGLE_COUNT / 2)
    }

    @Test fun theMapDrawsThem() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        for (line in listOf(
            "controller.showMountains(withContext(Dispatchers.IO) { Map3DHorizonLand.load(context.assets, presetRegion, landmarkFrame) })",
            "if (mountains?.isDrawn == true) Map3DHorizonRingsEngine.FAR_PLANE else Map3DShaderContract.CAMERA_FAR",
            "initMaterialInstance(rough = 1f, metal = 0f, refl = 0f, of = air)",
            "Executors.newSingleThreadExecutor",
            "mountainWork?.shutdownNow()",
        )) assertTrue(line, line in map)
        val mesh = map.substringAfter("private fun makeMountains(): Mountains? {").substringBefore("return made")
        for (line in listOf(".fog(false)", ".castShadows(false)", ".receiveShadows(false)", ".culling(false)")) assertTrue(line, line in mesh)
        assertEquals(40_000.0, Rings.FAR_PLANE, 0.0)
        val gradle = StringsAndWiringTestSources.repositoryFile("Android/app/build.gradle.kts").readText()
        assertTrue(Regex("""dependsOn\([^)]*\bhorizonHeights\b""").containsMatchIn(gradle))
        assertTrue("assets.directories.add(horizonAssets.path)" in gradle)
    }

    // endregion
}
