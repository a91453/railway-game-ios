package io.github.a91453.railwaygame

import java.security.MessageDigest
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2223: the opening's ten seconds of fireworks, which use the New Year's (decision 2014) and leave them as they were. */
class OpeningFireworksTest {
    private val taipei = ZoneId.of("Asia/Taipei")
    private fun at(text: String): Long = LocalDateTime.parse(text).atZone(taipei).toInstant().toEpochMilli()
    private val noon = at("2027-01-15T12:00:00")
    private val floats = Map3DNewYearFireworks.SPARK_FLOATS
    private val room = FloatArray(Map3DNewYearFireworks.MOST_SPARKS * floats)

    /** 1 km from what it looks at, half of it up. */
    private val eye = FireworkPoint(0.0, 606.0, 800.0)
    private val target = FireworkPoint(0.0, 6.0, 0.0)
    private fun celebration(eye: FireworkPoint = this.eye, target: FireworkPoint = this.target, ground: Double = 6.0) =
        FireworkCelebration.beginning(noon, eye, target, 6.0) { _, _ -> ground }

    // region The show

    @Test
    fun elevenShells_asIosHasThem_allOutWithinTenSeconds() {
        val show = celebration()
        assertEquals(1.0, show.scale, 1e-9)
        assertEquals(11, show.shells.size)
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DOpeningShow.swift")
        val hash = MessageDigest.getInstance("SHA-256").digest(swift.readBytes()).joinToString("") { "%02x".format(it) }
        assertEquals("Map3DOpeningShow.swift changed", "c063cd1c09b61ee252e1594b417b5d344ee5e62954b51f74a997685b89714b1d", hash)
        val row = Regex("""\(\.(\w+), ([\d.]+), ([\d.]+), (-?\d+), (-?\d+), (\d+), \((\w+), (\w+)\)\)""")
        val rows = row.findAll(swift.readText()).map { it.groupValues.drop(1) }.toList()
        assertEquals(11, rows.size)
        for ((shell, ios) in show.shells.zip(rows)) {
            assertEquals(ios[0], shell.pattern.name.lowercase())
            // iOS's second willow goes up at 4.8 s; here a tenth earlier, as it hangs longer.
            val waits = (ios[1].toDouble() * 1_000).toLong().let { if (it == 4_800L) 4_700L else it }
            assertEquals(waits, shell.launchMillis - noon)
            assertEquals((ios[2].toDouble() * 1_000).toLong(), shell.bloomMillis - shell.launchMillis)
            assertEquals(ios[3].toDouble(), shell.bloom.x, 1e-9)
            assertEquals(ios[4].toDouble(), shell.bloom.z, 1e-9)
            assertEquals(ios[5].toDouble() + 6, shell.bloom.y, 1e-9)
            assertEquals(listOf(ios[6], ios[7]), listOf(shell.first, shell.second).map { it.name.lowercase() })
            val radius = minOf(ios[5].toDouble() / 2, 115.0) * if (ios[0] == "willow") 0.85 else 1.0
            assertEquals(radius, shell.pattern.reach * shell.scale, 1e-9)
            assertTrue("$ios", shell.endMillis <= noon + FireworkCelebration.MILLIS)
        }
        assertEquals("to the last tenth", noon + 10_000, show.shells.maxOf { it.endMillis })
        assertEquals(FireworkCelebration.MOST_SHELLS, (0 until 10_000L step 20).maxOf { show.shellsAt(noon + it).size })
        assertEquals("each its own", 11, show.shells.map { it.seed }.toSet().size)
    }

    @Test
    fun itBeginsAndEnds_andAClockPutBackEndsItToo() {
        val show = celebration()
        assertFalse(show.isOver(noon))
        assertFalse(show.isOver(noon + 9_999))
        assertTrue(show.isOver(noon + 10_000))
        assertTrue(show.isOver(noon - 1))
        assertEquals(0, Map3DNewYearFireworks.writeCelebration(show, eye, noon + 10_000, 1f, null, room))
    }

    @Test
    fun itFillsTheSameShareOfThePicture_andBesideATrainGoesUpAhead() {
        assertEquals(3.0, celebration(FireworkPoint(0.0, 1_806.0, 2_400.0)).scale, 1e-9)
        val low = celebration(FireworkPoint(0.0, 106.0, 10.0))
        assertEquals(FireworkCelebration.LEAST_SCALE, low.scale, 1e-9)
        assertEquals("looked down on from close by, still where it looks", 0.0, low.base.z, 1e-9)
        val ride = celebration(FireworkPoint(100.0, 16.0, 30.0), FireworkPoint(0.0, 8.0, 30.0), ground = 9.0)
        assertEquals(FireworkCelebration.AHEAD_SCALE, ride.scale, 0.0)
        assertEquals(FireworkPoint(100.0 - 450, 9.0, 30.0), ride.base)
        assertEquals("no ground known", 6.0, celebration(ground = Double.NaN).base.y, 0.0)
    }

    @Test
    fun everySparkIsWhereItShouldBe_andNoFrameIsMoreThanItsBudget() {
        for (tier in listOf(null, Map3DRideTier.LIGHT)) for (from in listOf(eye, FireworkPoint(0.0, 106.0, 10.0), FireworkPoint(0.0, 12_006.0, 16_000.0))) {
            val show = celebration(from)
            var most = 0
            for (after in 0 until 10_000L step 40) {
                val count = Map3DNewYearFireworks.writeCelebration(show, from, noon + after, 0f, tier, room)
                assertTrue(count <= Map3DNewYearFireworks.mostSparks(tier))
                most = maxOf(most, count)
                for (spark in 0 until count) {
                    val x = room[spark * floats] - show.base.x
                    val y = room[spark * floats + 1] - show.base.y
                    val z = room[spark * floats + 2] - show.base.z
                    assertTrue("$x $y $z", sqrt(x * x + z * z) <= 230 * show.scale && y in -1.0 * show.scale..370.0 * show.scale)
                    assertTrue(room[spark * floats + 7] in 0f..0.9001f)
                }
            }
            assertTrue("$tier $most", most > Map3DNewYearFireworks.mostSparks(tier) / 2)
        }
    }

    @Test
    fun byDay_itIsATenthDimmer_andTheSparksAreAsLargeAsTheShow() {
        fun first(lights: Float) = Map3DNewYearFireworks.writeCelebration(celebration(), eye, noon + 1_200, lights, null, room).let { room.copyOf(it * floats) }
        val day = first(0f)
        val night = first(1f)
        assertEquals(day.size, night.size)
        for (at in 7 until day.size step floats) assertEquals(night[at] * 0.9f, day[at], 1e-6f)
        assertEquals(0.0, Map3DNewYearFireworks.darkness(Float.NaN), 0.0)
        assertEquals(0.0, Map3DNewYearFireworks.darkness(0.35f), 0.0)
        assertEquals(1.0, Map3DNewYearFireworks.darkness(0.6f), 0.0)
        assertEquals(0.5, Map3DNewYearFireworks.darkness(0.475f), 1e-6)
        // From 100 m the show is small, and so is each spark.
        val near = FireworkPoint(0.0, 106.0, 10.0)
        Map3DNewYearFireworks.writeCelebration(celebration(near), near, noon + 1_200, 0f, null, room)
        assertEquals(Map3DNewYearFireworks.SPARK_SIZE * 0.15, room[3].toDouble(), 1e-6)
    }

    /**
     * The hash of ten minutes of New Year sparks as decision 2014's own code wrote them:
     * the tower's alone, as it was then (decision 2419 lets the shows 6 to 12 km off play too).
     */
    @Test
    fun theNewYearsSparks_areBitForBitWhatTheyWere() {
        val region = WorldRegionInfo("taiwan", false, true, 640_000, 640_000, 250_477_000L, 1_215_170_000L, 0, 0)
        val stages = Map3DNewYearFireworks.stages(CameraMapRegion.TAIWAN, SceneGeoFrame.of(region, emptyList()), 6.0) { _, _ -> 6.0 }
        val only = stages.filter { it.show == FireworkShow.TAIPEI_101 }
        val tower = only.single().centre
        val digest = MessageDigest.getInstance("SHA-256")
        for (mode in listOf(FireworkMode.GALA, FireworkMode.SURPRISE)) for (after in 0 until 300_000L step 170) {
            val count = Map3DNewYearFireworks.write(mode, only, tower.copy(z = tower.z + 1_200), at("2027-01-01T00:00:00") + after, null, room)
            digest.update(count.toByte())
            for (at in 0 until count * floats) room[at].toRawBits().let { bits -> for (byte in 0..3) digest.update((bits shr 8 * byte).toByte()) }
        }
        assertEquals("ba1e4a1f9454060cad4f1a3349ddddbaf3ebf5c8db149caf8cd33cb325202e55", digest.digest().joinToString("") { "%02x".format(it) })
    }

    // endregion
    // region On the map

    private inner class MapModel(stages: List<FireworkStage> = emptyList(), land: Boolean = true) {
        val told = ArrayList<FireworkBoom?>()
        val request = OpeningShowRequest()
        val show = NewYearFireworkMapShow(zoneNow = { taipei }, takeCelebration = request::take, onBoom = told::add)
            .apply { place(stages, if (land) { _, _ -> 6.0 } else null) }

        fun frame(after: Long, festive: Boolean = true, reduceMotion: Boolean = false, mayDraw: Boolean = true, lights: Float = 0f) = show.step(
            festive, reduceMotion, false, mayDraw, noon + after, (noon + after) / 1_000.0, lights, null,
            SpeedSense3D.Eye(eye.x, eye.y, eye.z, target.x, target.y, target.z), null,
        )

        /** Whether anything is drawn in the seconds [from] to [until]. */
        fun plays(from: Int, until: Int) = (from * 30 until until * 30).count { frame(it * 1_000L / 30) != null } > 0
    }

    @Test
    fun askedFor_itGoesUpByDay_onAMapWithoutNewYearShows_once() {
        val map = MapModel()
        assertFalse("nothing by itself", map.plays(0, 2))
        map.request.ask()
        assertTrue(map.plays(2, 12))
        assertEquals("each shell is heard once", 11, map.told.size)
        assertEquals(11, map.told.map { it!!.triggerTimeSec }.toSet().size)
        assertFalse(map.plays(12, 40))
        assertEquals(11, map.told.size)
    }

    @Test
    fun askedForAgainMeanwhile_theNextOneWaitsForTheFirst() {
        val map = MapModel()
        map.request.ask()
        assertNotNull(map.frame(500))
        map.request.ask()
        assertTrue(map.plays(1, 10))
        assertEquals(11, map.told.size)
        assertTrue(map.plays(10, 21))
        assertEquals(22, map.told.size)
    }

    @Test
    fun withoutDecorations_withReduceMotion_orNoStrengthToSpare_thereAreNone_andNoneIsKeptForLater() {
        for (off in listOf<MapModel.(Long) -> Any?>({ frame(it, festive = false) }, { frame(it, reduceMotion = true) }, { frame(it, mayDraw = false) })) {
            val map = MapModel()
            map.request.ask()
            assertNull(map.off(0))
            assertFalse("not kept", map.plays(1, 12))
            assertEquals(emptyList<FireworkBoom?>(), map.told)
            // Switched off in the middle, the rest does not come back.
            map.request.ask()
            assertTrue(map.plays(12, 15))
            assertNull(map.off(15_000))
            assertFalse(map.plays(16, 22))
            assertNull("what is on its way is not heard", map.told.last())
        }
    }

    @Test
    fun beforeThereIsLand_theRequestWaits_andAnotherMapEndsTheShow() {
        val map = MapModel(land = false)
        map.request.ask()
        assertFalse(map.plays(0, 2))
        map.show.place(emptyList()) { _, _ -> 6.0 }
        assertTrue(map.plays(2, 4))
        val region = WorldRegionInfo("taiwan", false, true, 640_000, 640_000, 250_477_000L, 1_215_170_000L, 0, 0)
        map.show.place(Map3DNewYearFireworks.stages(CameraMapRegion.TAIWAN, SceneGeoFrame.of(region, emptyList()), 6.0) { _, _ -> 6.0 }) { _, _ -> 6.0 }
        assertFalse(map.plays(4, 14))
    }

    @Test
    fun itIsDrawnFromAnyDistance_inABoxFilamentCanCullBy() {
        val far = SpeedSense3D.Eye(0.0, 12_006.0, 16_000.0, 0.0, 6.0, 0.0)
        val show = celebration(FireworkPoint(far.x, far.y, far.z))
        val batch = NewYearFireworkScene3DBatch()
        batch.updateCelebration(show, noon + 1_400, noon / 1_000.0, 0f, far)
        assertTrue("20 km off", batch.indexCount > 1_000)
        assertEquals("too far to hear", 0, batch.cueCount)
        assertTrue(batch.maxX > batch.minX && abs((batch.maxX + batch.minX) / 2) < 200)
    }

    @Test
    fun theMapTakesTheRequest_onTheLandItStandsOn() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue("NewYearFireworkMapShow(takeCelebration = takeOpeningShow, onBoom = onFireworkBoom)" in map)
        assertTrue("takeOpeningShow = { latestTakeOpeningShow?.invoke() == true }," in map)
        assertTrue("land?.let { it::heightAt }," in map)
        assertTrue("takeOpeningShow = openingFestival.show::take," in StringsAndWiringTestSources.source("GameScreen.kt"))
    }

    // endregion
}
