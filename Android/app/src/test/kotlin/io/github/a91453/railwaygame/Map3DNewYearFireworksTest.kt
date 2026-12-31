package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DNewYearFireworks.Beat
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.hypot
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2014: when the New Year fireworks go up, where, every spark's way and share, and the late, soft booms. */
class Map3DNewYearFireworksTest {
    private val engine = Map3DNewYearFireworks
    private val floats = Map3DNewYearFireworks.SPARK_FLOATS
    private val taipei = ZoneId.of("Asia/Taipei")
    private val zones = listOf(taipei, ZoneId.of("Asia/Tokyo"), ZoneId.of("Europe/Helsinki"), ZoneId.of("America/Los_Angeles"), ZoneId.of("Pacific/Kiritimati"))
    private val night = FireworkConditions(festiveDecorationsEnabled = true, reduceMotion = false, isNight = true)

    private fun at(text: String, zone: ZoneId = taipei): Long = LocalDateTime.parse(text).atZone(zone).toInstant().toEpochMilli()
    private fun mode(text: String, conditions: FireworkConditions = night, zone: ZoneId = taipei) = engine.mode(at(text, zone), zone, conditions)

    /** The world's clock at [month]/[day] of game year [year], [hour]:[minute]. */
    private fun game(year: Long, month: Int, day: Int, hour: Int, minute: Int = 0): Long =
        GameHolidayCalendar.day(year, month, day) * 86_400L + hour * 3_600L + minute * 60L

    private val anchors = mapOf(
        CameraMapRegion.TAIWAN to Triple("taiwan", 250_477_000L, 1_215_170_000L),
        CameraMapRegion.HONG_KONG to Triple("hongKong", 222_850_160L, 1_141_583_660L),
        CameraMapRegion.KANSAI to Triple("kansai", 347_024_960L, 1_354_953_782L),
        CameraMapRegion.KYUSHU to Triple("fukuoka", 335_895_973L, 1_304_203_736L),
        CameraMapRegion.ROVANIEMI to Triple("rovaniemi", 664_980_450L, 257_052_740L),
    )

    private fun frame(map: CameraMapRegion): SceneGeoFrame {
        val (id, latitude, longitude) = anchors.getValue(map)
        return SceneGeoFrame.of(WorldRegionInfo(id, false, true, 640_000, 640_000, latitude, longitude, 0, 0), emptyList())!!
    }

    private fun stages(map: CameraMapRegion, ground: Double = 6.0) = engine.stages(map, frame(map), 0.0) { _, _ -> ground }

    private val everyStage = anchors.keys.flatMap { stages(it) }
    private val tower = everyStage.first { it.show == FireworkShow.TAIPEI_101 }
    private val dadaocheng = everyStage.first { it.show == FireworkShow.DADAOCHENG }
    private val harbour = everyStage.first { it.show == FireworkShow.VICTORIA_HARBOUR }
    private val rovaniemi = everyStage.first { it.show == FireworkShow.KEMIJOKI }

    private fun FireworkStage.eye(metres: Double) = centre.copy(x = centre.x + metres)

    /** The salvo of [beat] next after midnight of the New Year. */
    private val firstSalvo = at("2027-01-01T00:00:00") / engine.GALA_EVERY
    private fun salvoOf(beat: Beat): Long = (firstSalvo until firstSalvo + 4).first { engine.beat(it) == beat }

    private class Spark(val x: Double, val y: Double, val z: Double, val size: Float, val rgb: List<Float>, val light: Float)

    private fun draw(
        mode: FireworkMode, stages: List<FireworkStage>, eye: FireworkPoint, now: Long,
        tier: Map3DRideTier? = null, buffer: FloatArray = FloatArray(engine.MOST_SPARKS * floats),
        newYear: Long? = null,
    ): List<Spark> {
        val count = engine.write(mode, stages, eye, now, tier, buffer, newYear)
        return (0 until count).map {
            val i = it * floats
            Spark(buffer[i].toDouble(), buffer[i + 1].toDouble(), buffer[i + 2].toDouble(), buffer[i + 3], listOf(buffer[i + 4], buffer[i + 5], buffer[i + 6]), buffer[i + 7])
        }
    }

    /** The first shell of [pattern] in the gala over [stage]. */
    private fun shell(stage: FireworkStage, pattern: FireworkPattern): FireworkShell =
        (firstSalvo..firstSalvo + 400).asSequence().flatMap { engine.salvo(FireworkMode.GALA, stage, it) }.first { it.pattern == pattern }

    /** The sparks of [shell] alone at [age] ms after its bloom, told by a scene where it is the only one drawn at [stage]. */
    private fun sparksOf(shell: FireworkShell, stage: FireworkStage, age: Long): List<Spark> {
        val now = shell.bloomMillis + age
        val all = engine.shells(FireworkMode.GALA, stage, now)
        val drawn = draw(FireworkMode.GALA, listOf(stage), stage.eye(1_000.0), now)
        var from = 0
        for (other in all) {
            val number = if (other.seed == shell.seed) drawn.size else 0
            if (number > 0) {
                val after = all.drop(all.indexOf(other) + 1).sumOf { count(it, now) }
                return drawn.subList(from, drawn.size - after)
            }
            from += count(other, now)
        }
        error("not in the air")
    }

    private fun count(shell: FireworkShell, now: Long): Int {
        val age = now - shell.bloomMillis
        return when {
            age < 0 -> ((age + engine.RISE_MILLIS) / 40).toInt().coerceAtMost(7) + 1
            shell.pattern == FireworkPattern.WILLOW -> 48 * ((age / 160).toInt().coerceAtMost(3) + 1)
            shell.pattern == FireworkPattern.TOWER_CASCADE -> 24 * ((age / 100).toInt().coerceAtMost(7) + 1)
            else -> 192
        }
    }

    // region When

    @Test fun theDays_byTheDevicesOwnClock_inEveryZone() {
        val moments = mapOf(
            "2026-12-25T23:59:59" to FireworkMode.OFF,
            "2026-12-26T00:00:00" to FireworkMode.SURPRISE,
            "2026-12-31T17:59:59" to FireworkMode.SURPRISE,
            "2026-12-31T18:00:00" to FireworkMode.GALA,
            "2027-01-01T00:00:00" to FireworkMode.GALA,
            "2027-01-01T23:59:59" to FireworkMode.GALA,
            "2027-01-02T00:00:00" to FireworkMode.SURPRISE,
            "2027-01-06T23:59:59" to FireworkMode.SURPRISE,
            "2027-01-07T00:00:00" to FireworkMode.OFF,
        )
        for (zone in zones) for ((time, expected) in moments) assertEquals("$time in $zone", expected, mode(time, zone = zone))
    }

    @Test fun theRestOfTheYear_thereAreNone() {
        for (month in 1..12) for (day in listOf(1, 8, 25, 28)) {
            if (month == 1 && day == 1 || month == 12 && day == 28) continue
            assertEquals("$month/$day", FireworkMode.OFF, engine.mode(at("2027-%02d-%02dT21:00:00".format(month, day)), taipei, night))
        }
    }

    @Test fun theGalaComes_everyYear() {
        for (year in 2026..2040) assertEquals(FireworkMode.GALA, mode("$year-12-31T23:00:00"))
    }

    @Test fun switchedOff_orWithReduceMotion_noneAtAll() {
        for (time in listOf("2026-12-31T23:00:00", "2026-12-28T21:00:00")) {
            assertNotEquals(FireworkMode.OFF, mode(time))
            assertEquals(FireworkMode.OFF, mode(time, night.copy(festiveDecorationsEnabled = false)))
            assertEquals(FireworkMode.OFF, mode(time, night.copy(reduceMotion = true)))
        }
        val inGame = night.copy(gameSeconds = game(0, 12, 31, 22), photoNight = true)
        assertEquals(FireworkMode.OFF, mode("2026-07-01T12:00:00", inGame.copy(festiveDecorationsEnabled = false)))
        assertEquals(FireworkMode.OFF, mode("2026-07-01T12:00:00", inGame.copy(reduceMotion = true)))
    }

    @Test fun byDay_none_butInAPhotoOfTheNight() {
        val day = night.copy(isNight = false)
        for ((time, expected) in mapOf("2026-12-31T23:00:00" to FireworkMode.GALA, "2027-01-03T12:00:00" to FireworkMode.SURPRISE)) {
            assertEquals(FireworkMode.OFF, mode(time, day))
            assertEquals(expected, mode(time, day.copy(photoNight = true)))
        }
        assertEquals("a photo makes no New Year of a summer's day", FireworkMode.OFF, mode("2026-07-01T12:00:00", day.copy(photoNight = true)))
    }

    @Test fun theWorldsOwnNewYear_from20To2_onAnyDayOfTheDevice() {
        fun inGame(seconds: Long) = mode("2026-07-01T12:00:00", night.copy(gameSeconds = seconds))
        for (year in listOf(0L, 1L, 2L, 14L)) {
            assertEquals(FireworkMode.OFF, inGame(game(year, 12, 31, 19, 59)))
            assertEquals(FireworkMode.GALA, inGame(game(year, 12, 31, 20)))
            assertEquals(FireworkMode.GALA, inGame(game(year, 12, 31, 23, 59)))
            assertEquals(FireworkMode.GALA, inGame(game(year + 1, 1, 1, 0)))
            assertEquals(FireworkMode.GALA, inGame(game(year + 1, 1, 1, 1, 59)))
            assertEquals(FireworkMode.OFF, inGame(game(year + 1, 1, 1, 2)))
        }
        assertEquals("the day a new game begins", FireworkMode.GALA, inGame(0L))
        for ((month, day) in listOf(12 to 30, 12 to 1, 1 to 31, 1 to 2, 7 to 31, 7 to 1)) for (hour in listOf(0, 1, 20, 23)) {
            assertEquals("$month/$day $hour:00", FireworkMode.OFF, inGame(game(1, month, day, hour)))
        }
        assertEquals(FireworkMode.OFF, mode("2026-07-01T12:00:00", night.copy(gameSeconds = game(0, 12, 31, 22), isNight = false)))
        assertEquals("the gala over a surprise's day", FireworkMode.GALA, mode("2026-12-28T12:00:00", night.copy(gameSeconds = game(0, 12, 31, 22))))
        assertEquals("the device's days, whatever the world's", FireworkMode.GALA, mode("2026-12-31T23:00:00", night.copy(gameSeconds = game(0, 7, 1, 22))))
    }

    @Test fun itIsNight_onceTheMapDrawsItsFullNight() {
        assertFalse(engine.isNight(0f))
        assertFalse(engine.isNight(0.59f))
        assertTrue(engine.isNight(0.6f))
        assertTrue(engine.isNight(1f))
        assertFalse(engine.isNight(Float.NaN))
    }

    // endregion
    // region Where

    @Test fun thePlaces_areTheOnesDecided() {
        val expected = mapOf(
            FireworkShow.TAIPEI_101 to listOf(25.03396 to 121.56447),
            FireworkShow.DADAOCHENG to listOf(25.0568 to 121.5078),
            FireworkShow.TAMSUI_RIVER_MOUTH to listOf(25.1825 to 121.4105),
            FireworkShow.KAOHSIUNG_HARBOUR to listOf(22.6175 to 120.2815),
            FireworkShow.KAOHSIUNG_DREAM_MALL to listOf(22.5951 to 120.3069),
            FireworkShow.KAOHSIUNG_EDA to listOf(22.7301 to 120.4063),
            FireworkShow.TAICHUNG_THEATRE to listOf(24.1631 to 120.6403),
            FireworkShow.TAICHUNG_CENTRAL_PARK to listOf(24.1866 to 120.6540),
            FireworkShow.TAINAN_YONGHUA to listOf(22.9917 to 120.1849),
            FireworkShow.SUN_MOON_LAKE to listOf(23.8647 to 120.9136, 23.8482 to 120.9317),
            FireworkShow.HUALIEN_COAST to listOf(23.9739 to 121.6175),
            FireworkShow.VICTORIA_HARBOUR to listOf(22.2895 to 114.1685, 22.2885 to 114.1810),
            FireworkShow.LANTAU_PENNYS_BAY to listOf(22.3130 to 114.0413),
            FireworkShow.KOBE_PORT to listOf(34.6795 to 135.1885),
            FireworkShow.TEMPOZAN to listOf(34.6545 to 135.4280),
            FireworkShow.OSAKA_SAKURAJIMA to listOf(34.6654 to 135.4323),
            FireworkShow.KYOTO_TOWER_SOUTH to listOf(34.9858 to 135.7590),
            FireworkShow.MOMOCHIHAMA to listOf(33.5960 to 130.3515),
            FireworkShow.KANMON_STRAIT to listOf(33.9540 to 130.9610),
            FireworkShow.NAGASAKI_PORT to listOf(32.7425 to 129.8685),
            FireworkShow.HUIS_TEN_BOSCH to listOf(33.0863 to 129.7875),
            FireworkShow.KEMIJOKI to listOf(66.5018 to 25.7365),
            FireworkShow.ARCTIC_CIRCLE to listOf(66.5436 to 25.8472),
        )
        assertEquals(expected, FireworkShow.entries.associateWith { show -> show.places.map { it.latitude to it.longitude } })
    }

    @Test fun eachMap_hasItsOwnShows_byTheGamesRegionIds() {
        fun number(id: String) = stages(CameraMapRegion.of(id)).size
        assertEquals(listOf(11, 2, 4, 4, 2), listOf("taiwan", "hongKong", "kansai", "kyushu", "rovaniemi").map(::number))
        assertEquals(4, number("jp-kansai"))
        assertEquals(4, number("fukuoka"))
        for (stage in everyStage) {
            val frame = frame(stage.show.map)
            assertEquals(stage.show.places.size, stage.points.size)
            for ((place, point) in stage.show.places.zip(stage.points)) {
                assertEquals(place.latitude, frame.latitude(point.z), 1e-7)
                assertEquals(place.longitude, frame.longitude(point.x), 1e-7)
            }
        }
    }

    @Test fun aMapWithNoPlaceOnTheEarth_hasNone() {
        assertEquals(emptyList<FireworkStage>(), engine.stages(CameraMapRegion.TAIWAN, null, 0.0) { _, _ -> 0.0 })
        assertEquals(emptyList<FireworkStage>(), engine.stages(CameraMapRegion.GENERIC, frame(CameraMapRegion.TAIWAN), 0.0) { _, _ -> 0.0 })
    }

    @Test fun theyStandOnTheGround_orOnTheOneGivenWhereItIsNotKnown() {
        fun heights(ground: Double) = engine.stages(CameraMapRegion.TAIWAN, frame(CameraMapRegion.TAIWAN), 9.0) { _, _ -> ground }
            .flatMap { stage -> stage.points.map { it.y } + listOfNotNull(stage.tower?.y) }.toSet()
        assertEquals(setOf(33.0), heights(33.0))
        assertEquals(setOf(9.0), heights(Double.NaN))
        assertEquals("the middle of the sky", 33.0 + 190.0, stages(CameraMapRegion.HONG_KONG, 33.0).first { it.show == FireworkShow.VICTORIA_HARBOUR }.centre.y, 1e-9)
    }

    /** Decision 1899: 25.7 m east and 30.8 m south of (25.0339463, 121.5645551), where the drawn tower's spire is. */
    @Test fun theJetsStandOnTheDrawnTowersAxis_andOnlyTaipei101HasThem() {
        val frame = frame(CameraMapRegion.TAIWAN)
        assertEquals(frame.sceneX(121.5645551) + 25.7, tower.tower!!.x, 0.5)
        assertEquals(frame.sceneZ(25.0339463) + 30.8, tower.tower.z, 0.5)
        assertEquals(listOf(FireworkShow.TAIPEI_101), FireworkShow.entries.filter { it.tower != null })
    }

    @Test fun inTheGala_everyShowWithin12km_plays() {
        fun playing(metres: Double) = engine.playing(FireworkMode.GALA, listOf(harbour), harbour.eye(metres)).size
        assertEquals(listOf(1, 1, 0), listOf(0.0, 12_000.0, 12_000.5).map(::playing))
        val between = FireworkPoint((tower.centre.x + dadaocheng.centre.x) / 2, 300.0, (tower.centre.z + dadaocheng.centre.z) / 2)
        assertEquals(listOf(FireworkShow.TAIPEI_101, FireworkShow.DADAOCHENG), engine.playing(FireworkMode.GALA, stages(CameraMapRegion.TAIWAN), between).map { it.show })
        assertEquals("height counts too", 0, engine.playing(FireworkMode.GALA, listOf(harbour), harbour.centre.copy(y = harbour.centre.y + 12_001)).size)
    }

    @Test fun aSurprise_isTheNearestWithin4500m_alone() {
        fun playing(metres: Double) = engine.playing(FireworkMode.SURPRISE, listOf(harbour), harbour.eye(metres)).size
        assertEquals(listOf(1, 1, 0), listOf(0.0, 4_500.0, 4_500.5).map(::playing))
        for ((near, far) in listOf(tower to dadaocheng, dadaocheng to tower)) {
            val eye = FireworkPoint(near.centre.x * 0.6 + far.centre.x * 0.4, 200.0, near.centre.z * 0.6 + far.centre.z * 0.4)
            assertTrue("both near enough", far.centre.distanceTo(eye) < 4_500)
            assertEquals(listOf(near.show), engine.playing(FireworkMode.SURPRISE, listOf(tower, dadaocheng), eye).map { it.show })
        }
    }

    // endregion
    // region The salvos

    @Test fun aSalvo_every8To12Seconds_andASurprise_every45To60() {
        for ((mode, shortest, longest) in listOf(Triple(FireworkMode.GALA, 8_000L, 12_000L), Triple(FireworkMode.SURPRISE, 45_000L, 60_000L))) {
            for (stage in everyStage) {
                val gaps = (0L until 1_000L).map { firstSalvo + it }.zipWithNext { a, b -> engine.salvoStart(mode, stage.show, b) - engine.salvoStart(mode, stage.show, a) }
                assertTrue("${stage.show} ${gaps.min()}", gaps.min() >= shortest)
                assertTrue("${stage.show} ${gaps.max()}", gaps.max() <= longest)
                assertTrue("no metronome", gaps.min() < shortest + 1_000 && gaps.max() > longest - 1_000)
            }
        }
    }

    @Test fun shellsASalvo_twoToFourInTheGala_oneOrTwoAsASurprise() {
        for (stage in everyStage) {
            fun numbers(mode: FireworkMode) = (firstSalvo until firstSalvo + 200).map { engine.salvo(mode, stage, it).size }.toSet()
            assertEquals(setOf(2, 3, 4), numbers(FireworkMode.GALA))
            assertEquals(setOf(1, 2), numbers(FireworkMode.SURPRISE))
            assertEquals(setOf(0), numbers(FireworkMode.OFF))
        }
    }

    @Test fun theRhythm_oneAlone_leftAndRight_allAtOnce_thenABreath() {
        fun launches(beat: Beat) = engine.salvo(FireworkMode.GALA, harbour, salvoOf(beat)).map { it.launchMillis - engine.salvoStart(FireworkMode.GALA, harbour.show, salvoOf(beat)) }
        val overture = launches(Beat.OVERTURE)
        assertEquals(2, overture.size)
        assertTrue("one alone first", overture[1] - overture[0] >= 1_900)
        val stagger = launches(Beat.STAGGER)
        assertEquals(3, stagger.size)
        for ((a, b) in stagger.zipWithNext()) assertTrue("$a, $b", b - a in 500..900)
        val climax = launches(Beat.CLIMAX)
        assertEquals(4, climax.size)
        assertTrue("together", climax.max() - climax.min() <= 510)
        assertEquals(2, launches(Beat.BREATH).size)
        assertEquals("one after the other, round and round", listOf(Beat.OVERTURE, Beat.STAGGER, Beat.CLIMAX, Beat.BREATH, Beat.OVERTURE), (0L..4L).map { engine.beat(salvoOf(Beat.OVERTURE) + it) })
        assertTrue("golden willows in the breath", engine.salvo(FireworkMode.GALA, harbour, salvoOf(Beat.BREATH)).all { it.pattern == FireworkPattern.WILLOW })
    }

    @Test fun atMidnight_theClimax() {
        for (zone in zones + ZoneId.of("Asia/Kolkata")) {
            val midnight = at("2027-01-01T00:00:00", zone)
            assertEquals(0L, midnight % engine.GALA_EVERY)
            assertEquals("$zone", Beat.CLIMAX, engine.beat(midnight / engine.GALA_EVERY))
            assertTrue(abs(engine.salvoStart(FireworkMode.GALA, tower.show, midnight / engine.GALA_EVERY) - midnight) <= 1_000)
        }
    }

    @Test fun aSalvoIsOver_beforeTheNextBegins_soFourShellsAreTheMost() {
        for (stage in everyStage) for (salvo in firstSalvo until firstSalvo + 400) {
            val start = engine.salvoStart(FireworkMode.GALA, stage.show, salvo)
            for (shell in engine.salvo(FireworkMode.GALA, stage, salvo)) {
                assertTrue(shell.launchMillis >= start && shell.endMillis <= start + 8_000)
            }
        }
        val now = at("2027-01-01T00:00:00")
        for (step in 0 until 6_000) assertTrue(engine.shells(FireworkMode.GALA, tower, now + step * 100L).size <= 4)
    }

    @Test fun everyShell_isInTheAirForItsWholeLife_andNotAMomentLonger() {
        for (mode in listOf(FireworkMode.GALA, FireworkMode.SURPRISE)) for (stage in listOf(tower, harbour)) {
            for (salvo in firstSalvo until firstSalvo + 60) for (shell in engine.salvo(mode, stage, salvo)) {
                fun up(now: Long) = engine.shells(mode, stage, now).any { it.seed == shell.seed }
                assertFalse(up(shell.launchMillis - 1))
                assertTrue(up(shell.launchMillis))
                assertTrue(up(shell.bloomMillis))
                assertTrue(up(shell.endMillis - 1))
                assertFalse(up(shell.endMillis))
            }
        }
    }

    @Test fun shellsOpen_120To260mUp_allOverThatHeight() {
        val heights = everyStage.flatMap { stage ->
            (firstSalvo until firstSalvo + 200).flatMap { engine.salvo(FireworkMode.GALA, stage, it) }
                .filter { it.pattern != FireworkPattern.TOWER_CASCADE }
                .onEach { assertEquals(6.0, it.foot.y, 0.0) }.map { it.bloom.y - it.foot.y }
        }
        assertTrue("${heights.min()}", heights.min() in 120.0..125.0)
        assertTrue("${heights.max()}", heights.max() in 255.0..260.0)
    }

    @Test fun shellsGoUp_leftAndRightOfTheirPlace_inTurn() {
        for (salvo in firstSalvo until firstSalvo + 200) {
            val shells = engine.salvo(FireworkMode.GALA, rovaniemi, salvo)
            val place = rovaniemi.points.single()
            for ((a, b) in shells.zipWithNext()) {
                val dot = (a.foot.x - place.x) * (b.foot.x - place.x) + (a.foot.z - place.z) * (b.foot.z - place.z)
                assertTrue("opposite sides", dot < 0)
            }
            for (shell in shells) assertTrue(hypot(shell.foot.x - place.x, shell.foot.z - place.z) in 40.0..100.0)
        }
    }

    @Test fun overVictoriaHarbour_theTwoBargesAnswerEachOther() {
        for (salvo in firstSalvo until firstSalvo + 100) for (shell in engine.salvo(FireworkMode.GALA, harbour, salvo)) {
            val nearest = harbour.points.withIndex().minBy { it.value.distanceTo(shell.foot) }
            assertEquals(shell.index % 2, nearest.index)
            assertTrue(nearest.value.distanceTo(shell.foot) <= 100)
        }
        assertEquals("about 1.3 km apart", 1_290.0, harbour.points[0].distanceTo(harbour.points[1]), 15.0)
    }

    @Test fun theTowersJets_openEverySalvoAtTaipei101_andNowhereElse() {
        for (mode in listOf(FireworkMode.GALA, FireworkMode.SURPRISE)) for (salvo in firstSalvo until firstSalvo + 100) {
            for (stage in everyStage) for (shell in engine.salvo(mode, stage, salvo)) {
                assertEquals(stage === tower && shell.index == 0, shell.pattern == FireworkPattern.TOWER_CASCADE)
                if (shell.pattern == FireworkPattern.TOWER_CASCADE) assertEquals("no way up", shell.launchMillis, shell.bloomMillis)
                else assertEquals(1_500L, shell.bloomMillis - shell.launchMillis)
            }
        }
    }

    @Test fun everyPattern_andEveryColourOfTheShow_isSeen() {
        for (stage in everyStage) {
            val shells = (firstSalvo until firstSalvo + 200).flatMap { engine.salvo(FireworkMode.GALA, stage, it) }
            val patterns = FireworkPattern.entries.toSet() - if (stage === tower) emptySet() else setOf(FireworkPattern.TOWER_CASCADE)
            assertEquals(patterns, shells.map { it.pattern }.toSet())
            assertEquals(stage.show.colours.toSet(), shells.filter { it.pattern != FireworkPattern.WILLOW }.map { it.first }.toSet())
            assertEquals(setOf(FireworkColour.GOLD), shells.filter { it.pattern == FireworkPattern.WILLOW }.map { it.first }.toSet())
            assertTrue(shells.filter { it.pattern != FireworkPattern.WILLOW }.all { it.first != it.second })
        }
    }

    @Test fun twoShows_doNotKeepTheSameTime_norTheSameColours() {
        fun course(stage: FireworkStage) = (firstSalvo until firstSalvo + 20).map { salvo ->
            engine.salvoStart(FireworkMode.GALA, stage.show, salvo) to engine.salvo(FireworkMode.GALA, stage, salvo).map { it.pattern to it.first }
        }
        assertEquals(everyStage.size, everyStage.map(::course).toSet().size)
    }

    // endregion
    // region Midnight (decision 2419)

    private val newYear = at("2027-01-01T00:00:00")

    @Test fun theNewYear_isTheDevicesOwnMidnight_knownNearItOnly() {
        for (zone in zones) {
            val midnight = at("2027-01-01T00:00:00", zone)
            for (after in listOf(-60_000L, -15_000L, -1L, 0L, 59_999L, 120_000L)) assertEquals("$zone $after", midnight, engine.newYear(midnight + after, zone))
            for (after in listOf(-60_001L, 120_001L, 86_400_000L)) assertNull("$zone $after", engine.newYear(midnight + after, zone))
        }
        for (wild in listOf(Long.MIN_VALUE, Long.MAX_VALUE)) assertNull("$wild", engine.newYear(wild, taipei))
        assertNull("another month's midnight", engine.newYear(at("2027-02-01T00:00:00"), taipei))
    }

    /** 23:59:45 as any evening, 23:59:55 an empty sky, 00:00:15 the finale, 00:01:30 as any evening again. */
    @Test fun aHushBeforeMidnight_theFinaleForAMinute_thenAsBefore() {
        for (stage in everyStage) {
            fun up(from: Long, until: Long, newYear: Long?) =
                (from until until step 100L).map { engine.shells(FireworkMode.GALA, stage, this.newYear + it, newYear).map { shell -> shell.seed } }
            assertTrue("${stage.show} the evening goes on", up(-40_000L, -10_000L, newYear).any { it.isNotEmpty() })
            for ((now, kept) in up(-40_000L, -10_000L, null).zip(up(-40_000L, -10_000L, newYear))) assertTrue(now.containsAll(kept))
            assertTrue("${stage.show} the hush", up(-10_000L, 0L, newYear).all { it.isEmpty() })
            assertTrue("${stage.show} at the stroke", up(0L, 100L, newYear).single().size == 3)
            assertTrue("${stage.show} never dark", up(0L, 54_000L, newYear).all { it.isNotEmpty() })
            val usual = up(60_000L + 12_000L, 120_000L, null)
            assertEquals("${stage.show} as before", usual, up(60_000L + 12_000L, 120_000L, newYear))
            assertTrue(usual.any { it.isNotEmpty() })
            // Denser than any evening's minute, and over when it is.
            val finale = engine.finale(stage, newYear)
            val evening = (firstSalvo until firstSalvo + 6).sumOf { engine.salvo(FireworkMode.GALA, stage, it).size }
            assertTrue("${stage.show} ${finale.size} to $evening", finale.size >= evening * 3)
            assertTrue(finale.all { it.launchMillis >= newYear && it.endMillis <= newYear + engine.FINALE_MILLIS })
            assertEquals(finale.size, finale.map { it.seed }.toSet().size)
        }
    }

    @Test fun theFinalesGreatWillows_openHighOverTheOthers() {
        for (stage in everyStage) {
            val finale = engine.finale(stage, newYear)
            val (crowns, others) = finale.partition { it.scale > 1 }
            assertEquals(4, crowns.size)
            assertTrue(crowns.all { it.pattern == FireworkPattern.WILLOW })
            assertEquals("the first at the stroke", newYear, crowns.first().launchMillis)
            val high = others.filter { it.pattern != FireworkPattern.TOWER_CASCADE }.maxOf { it.bloom.y }
            assertTrue(crowns.all { it.bloom.y > high + 50 })
            assertEquals(stage === tower, others.any { it.pattern == FireworkPattern.TOWER_CASCADE })
        }
    }

    /** From before the hush to after the finale, with the shows there are within sight of one another. */
    @Test fun theFinale_keepsToTheBudget_andUsesIt() {
        val taiwan = stages(CameraMapRegion.TAIWAN)
        val kaohsiung = taiwan.filter { it.show.name.startsWith("KAOHSIUNG") }
        val osaka = stages(CameraMapRegion.KANSAI).filter { it.show == FireworkShow.TEMPOZAN || it.show == FireworkShow.OSAKA_SAKURAJIMA }
        for (stages in listOf(listOf(tower), listOf(tower, dadaocheng), listOf(harbour), osaka, kaohsiung)) for (away in listOf(800.0, 5_000.0, 7_000.0)) {
            fun most(tier: Map3DRideTier?) = (-15_000L until 90_000L step 50L).maxOf { draw(FireworkMode.GALA, stages, stages[0].eye(away), newYear + it, tier, newYear = newYear).size }
            val name = "${stages.map { it.show }} from $away m"
            val full = most(null)
            assertTrue("$name $full", full in 300..768)
            assertTrue(name, most(Map3DRideTier.LIGHT) in 150..384)
        }
        for (stage in everyStage) for (step in 0 until 1_200) {
            val shares = engine.shells(FireworkMode.GALA, stage, newYear + step * 50L, newYear).sumOf { if (it.scale > 1) 2L else 1L }
            assertTrue("${stage.show} $shares at ${step * 50L}", shares <= engine.FINALE_SHARES)
        }
    }

    @Test fun aShowFarOff_hasFewerSparks_onlyBesideANearerOne() {
        val now = shell(tower, FireworkPattern.TOWER_CASCADE).bloomMillis + 900
        val eye = tower.eye(9_000.0)
        val alone = draw(FireworkMode.GALA, listOf(tower), eye, now).size
        assertEquals("alone as many as near by", draw(FireworkMode.GALA, listOf(tower), tower.eye(900.0), now).size, alone)
        val near = FireworkStage(FireworkShow.DADAOCHENG, listOf(eye), null)
        val both = draw(FireworkMode.GALA, listOf(near, tower), eye, now).size - draw(FireworkMode.GALA, listOf(near), eye, now).size
        assertTrue("$both of $alone", both < alone / 2)
    }

    @Test fun theFinalesBooms_areEachGivenOnce() {
        val eye = harbour.eye(300.0)
        val expected = engine.finale(harbour, newYear).map { it.bloomMillis }.sorted()
        val heard = (newYear - 10_000L until newYear + engine.FINALE_MILLIS step 17L).flatMap {
            engine.booms(FireworkMode.GALA, listOf(harbour), eye, it, it + 17, newYear)
        }.map { it.bloomMillis }
        assertEquals(expected, heard.sorted())
    }

    // endregion
    // region The sparks

    @Test fun off_nothingIsWritten_andNothingHeard() {
        val now = shell(harbour, FireworkPattern.PEONY).bloomMillis
        val buffer = FloatArray(engine.MOST_SPARKS * floats) { 7f }
        assertEquals(0, engine.write(FireworkMode.OFF, everyStage, harbour.centre, now, null, buffer))
        assertTrue(buffer.all { it == 7f })
        assertEquals(emptyList<FireworkStage>(), engine.playing(FireworkMode.OFF, everyStage, harbour.centre))
        assertEquals(emptyList<FireworkBoomCue>(), engine.booms(FireworkMode.OFF, everyStage, harbour.centre, now - 1, now))
    }

    @Test fun fartherThan12km_noSparks() {
        val now = shell(harbour, FireworkPattern.PEONY).bloomMillis + 100
        assertTrue(draw(FireworkMode.GALA, listOf(harbour), harbour.eye(11_999.0), now).isNotEmpty())
        assertEquals(0, draw(FireworkMode.GALA, listOf(harbour), harbour.eye(12_001.0), now).size)
        assertEquals("an eye that is no number", 0, draw(FireworkMode.GALA, listOf(harbour), FireworkPoint(Double.NaN, 0.0, 0.0), now).size)
    }

    @Test fun neverMoreThan768_norThan384OnLight_andTheClimaxTakesThemAll() {
        val now = at("2027-01-01T00:00:00")
        val both = listOf(tower, dadaocheng)
        val between = FireworkPoint((tower.centre.x + dadaocheng.centre.x) / 2, 300.0, (tower.centre.z + dadaocheng.centre.z) / 2)
        for ((stages, eye) in listOf(listOf(tower) to tower.eye(900.0), both to between, listOf(harbour) to harbour.eye(900.0))) {
            fun most(tier: Map3DRideTier?) = (0 until 4_000).maxOf { draw(FireworkMode.GALA, stages, eye, now + it * 50L, tier).size }
            for (tier in listOf(null, Map3DRideTier.STANDARD, Map3DRideTier.HIGH, Map3DRideTier.ULTRA)) assertTrue(most(tier) in 700..768)
            assertTrue(most(Map3DRideTier.LIGHT) in 350..384)
        }
        assertEquals(768, engine.mostSparks(null))
        assertEquals(384, engine.mostSparks(Map3DRideTier.LIGHT))
    }

    @Test fun aSmallerBuffer_isNeverOverrun() {
        val now = shell(harbour, FireworkPattern.PEONY).bloomMillis + 100
        for (room in listOf(0, 1, 3, 4, 17, 100, 383)) for (extra in listOf(0, 5)) for (step in 0 until 400) {
            assertTrue(draw(FireworkMode.GALA, listOf(harbour), harbour.eye(500.0), now + step * 25L, null, FloatArray(room * floats + extra)).size <= room)
        }
    }

    @Test fun aSparksPlace_colour_andLight_areAlwaysWhole() {
        val now = at("2027-01-01T00:00:00")
        for (stage in everyStage) for (step in 0 until 800) for (spark in draw(FireworkMode.GALA, listOf(stage), stage.eye(800.0), now + step * 50L)) {
            assertTrue(spark.x.isFinite() && spark.y.isFinite() && spark.z.isFinite())
            assertTrue("over the ground: ${spark.y}", spark.y >= 6.0)
            assertTrue(spark.light in 0f..1f)
            assertTrue(spark.rgb.all { it in 0f..1f })
            assertTrue(spark.size >= 2.4f)
        }
    }

    @Test fun onceOpen_noSparkComesNearTheGround() {
        for (pattern in FireworkPattern.entries) for (salvo in firstSalvo until firstSalvo + 80) for (shell in engine.salvo(FireworkMode.GALA, tower, salvo)) {
            if (shell.pattern != pattern) continue
            for (age in listOf(0L, 500L, 1_500L, pattern.lifeMillis - 1)) {
                val lowest = sparksOf(shell, tower, age).minOf { it.y } - shell.foot.y
                assertTrue("$pattern $lowest", lowest >= if (pattern == FireworkPattern.TOWER_CASCADE) 120.0 else 25.0)
            }
        }
    }

    @Test fun aShellClimbs_fromTheGroundToItsBloom_slowing() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        fun head(age: Long) = sparksOf(shell, rovaniemi, age - engine.RISE_MILLIS).first()
        assertEquals(shell.foot.y, head(0).y, 1e-3)
        val heights = (0L..1_499L step 100).map { head(it).y }
        val steps = heights.zipWithNext { a, b -> b - a }
        assertTrue(steps.all { it > 0 })
        assertTrue("slower and slower", steps.zipWithNext().all { (a, b) -> b < a })
        assertEquals(shell.bloom.y, head(1_499).y, 0.1)
        val tail = sparksOf(shell, rovaniemi, -500)
        assertEquals(8, tail.size)
        assertTrue("the tail under it, dimmer", tail.zipWithNext().all { (a, b) -> b.y < a.y && b.light < a.light })
    }

    @Test fun aPeony_isABall_roundItsBloom() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        val sparks = sparksOf(shell, rovaniemi, 1_000)
        assertEquals(192, sparks.size)
        // Fallen some metres since: measured round its own middle.
        val middle = FireworkPoint(sparks.map { it.x }.average(), sparks.map { it.y }.average(), sparks.map { it.z }.average())
        assertEquals(shell.bloom.x, middle.x, 1.5)
        assertEquals(shell.bloom.z, middle.z, 1.5)
        assertEquals(shell.bloom.y - 3.2, middle.y, 1.5)
        for (spark in sparks) assertTrue(FireworkPoint(spark.x, spark.y, spark.z).distanceTo(middle) in 45.0..60.0)
        for (octant in 0 until 8) {
            val number = sparks.count { ((it.x > middle.x) == (octant and 1 == 0)) && ((it.y > middle.y) == (octant and 2 == 0)) && ((it.z > middle.z) == (octant and 4 == 0)) }
            assertTrue("$number of 192 in one eighth", number in 18..30)
        }
        assertEquals("a quarter in the second colour", 48, sparks.count { it.rgb == listOf(shell.second.red, shell.second.green, shell.second.blue) })
        assertEquals("all from one point", 0.0, sparksOf(shell, rovaniemi, 0).maxOf { FireworkPoint(it.x, it.y, it.z).distanceTo(shell.bloom) }, 0.01)
    }

    @Test fun aWillow_hangsLongest_fallsFarthest_andHasTails() {
        val shell = shell(rovaniemi, FireworkPattern.WILLOW)
        assertEquals("48 branches", 48, sparksOf(shell, rovaniemi, 100).size)
        val sparks = sparksOf(shell, rovaniemi, 1_500)
        assertEquals(192, sparks.size)
        for (branch in 0 until 48) {
            val tail = (0 until 4).map { sparks[branch + it * 48] }
            assertTrue("dimmer down the tail", tail.zipWithNext().all { (a, b) -> b.light < a.light })
            val out = tail.map { hypot(it.x - shell.bloom.x, it.z - shell.bloom.z) }
            assertTrue("the tail where it came from", out.zipWithNext().all { (a, b) -> b < a })
        }
        assertEquals(FireworkPattern.WILLOW, FireworkPattern.entries.maxBy { it.lifeMillis })
        fun height(age: Long) = sparksOf(shell, rovaniemi, age).take(48).map { it.y }.average()
        assertTrue("comes down more than 20 m", height(700) - height(4_100) > 20)
        assertTrue("slowly: under 9 m/s", height(3_000) - height(4_000) < 9.0)
        assertTrue(sparks.all { it.rgb == listOf(FireworkColour.GOLD.red, FireworkColour.GOLD.green, FireworkColour.GOLD.blue) })
    }

    @Test fun aRing_isTwoFlatCircles_oneInTheOther_tilted() {
        val shell = shell(rovaniemi, FireworkPattern.RING)
        val sparks = sparksOf(shell, rovaniemi, 1_000)
        assertEquals(192, sparks.size)
        val radii = listOf(sparks.take(120), sparks.drop(120)).map { circle ->
            val middle = FireworkPoint(circle.map { it.x }.average(), circle.map { it.y }.average(), circle.map { it.z }.average())
            assertEquals(shell.bloom.x, middle.x, 0.01)
            assertEquals(shell.bloom.z, middle.z, 0.01)
            val far = circle.map { FireworkPoint(it.x, it.y, it.z).distanceTo(middle) }
            assertEquals("round", far.min(), far.max(), 0.01)
            val rise = circle.maxOf { it.y } - middle.y
            assertTrue("tilted 20 to 70 degrees", rise / far.max() in 0.34..0.94)
            // Flat: every point lies on the plane of the first and the one a quarter round.
            val a = circle[0]
            val b = circle[circle.size / 4]
            val nx = (a.y - middle.y) * (b.z - middle.z) - (a.z - middle.z) * (b.y - middle.y)
            val ny = (a.z - middle.z) * (b.x - middle.x) - (a.x - middle.x) * (b.z - middle.z)
            val nz = (a.x - middle.x) * (b.y - middle.y) - (a.y - middle.y) * (b.x - middle.x)
            val length = FireworkPoint(nx, ny, nz).distanceTo(FireworkPoint(0.0, 0.0, 0.0))
            for (spark in circle) assertEquals(0.0, ((spark.x - middle.x) * nx + (spark.y - middle.y) * ny + (spark.z - middle.z) * nz) / length, 0.05)
            far.average()
        }
        assertEquals(0.55, radii[1] / radii[0], 0.001)
        assertNotEquals(sparks.first().rgb, sparks.last().rgb)
    }

    @Test fun theTowersJets_lightFloorByFloor_from180To510m_onEverySide() {
        val shell = shell(tower, FireworkPattern.TOWER_CASCADE)
        val axis = tower.tower!!
        assertEquals(axis.x, shell.bloom.x, 0.0)
        assertEquals(axis.z, shell.bloom.z, 0.0)
        assertEquals("heard from the middle of them", axis.y + 345, shell.bloom.y, 0.0)
        for (jet in 0 until 8) {
            val sparks = sparksOf(shell, tower, jet * 100L)
            assertEquals("jet $jet alight", 24 * (jet + 1), sparks.size)
            val newest = sparks.takeLast(24)
            for (spark in newest) assertEquals(180.0 + 330.0 * jet / 7, spark.y - axis.y, 0.01)
            // Outside the tower's body, whose sections reach some 30 m out below 390 m.
            val out = newest.map { hypot(it.x - axis.x, it.z - axis.z) }
            assertTrue("jet $jet ${out.min()}", out.min() >= if (jet <= 4) 32.0 else 5.0)
            assertTrue(out.max() <= if (jet == 7) 6.01 else 36.01)
            for (side in 0 until 4) {
                val number = newest.count { (it.x > axis.x) == (side and 1 == 0) && (it.z > axis.z) == (side and 2 == 0) }
                assertTrue("jet $jet side $side: $number", number in 4..8)
            }
        }
        val late = sparksOf(shell, tower, 3_000)
        assertTrue("like water: down some 40 m", 180.0 - (late.minOf { it.y } - axis.y) in 30.0..50.0)
        assertTrue("and out", late.take(24).minOf { hypot(it.x - axis.x, it.z - axis.z) } > 60)
        assertEquals(2, late.map { it.rgb }.toSet().size)
    }

    @Test fun noOtherBloom_touchesTheTower() {
        val axis = tower.tower!!
        for (salvo in firstSalvo until firstSalvo + 200) for (shell in engine.salvo(FireworkMode.GALA, tower, salvo)) {
            if (shell.pattern == FireworkPattern.TOWER_CASCADE) continue
            assertTrue(hypot(shell.bloom.x - axis.x, shell.bloom.z - axis.z) - shell.pattern.reach > 60)
        }
    }

    @Test fun sparksGoOut_andOnlyEverDim() {
        for (pattern in FireworkPattern.entries) {
            val shell = shell(tower, pattern)
            val lights = (0L until pattern.lifeMillis step 50).map { sparksOf(shell, tower, it).first().light }
            assertEquals(1f, lights.first(), 0f)
            assertTrue("$pattern flickers", lights.zipWithNext().all { (a, b) -> b <= a })
            assertEquals("still bright half way", 1f, sparksOf(shell, tower, pattern.lifeMillis / 2 - 1).first().light, 0f)
            assertTrue("$pattern ends with a jump", sparksOf(shell, tower, pattern.lifeMillis - 1).maxOf { it.light } < 0.001f)
        }
    }

    @Test fun sparksFlyOut_fastFirst_thenHang() {
        for (pattern in listOf(FireworkPattern.PEONY, FireworkPattern.RING, FireworkPattern.WILLOW)) {
            val shell = shell(rovaniemi, pattern)
            fun out(age: Long) = sparksOf(shell, rovaniemi, age).take(48).maxOf { hypot(it.x - shell.bloom.x, it.z - shell.bloom.z) }
            assertTrue(out(300) > 0.4 * out(2_000))
            assertTrue(out(2_000) <= pattern.reach + 0.01)
            assertTrue(out(1_000) < out(2_000) && out(2_000) < 1.2 * out(1_000))
        }
    }

    @Test fun farOff_aSparkIsDrawnLarger_soItStaysSeen() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        fun size(metres: Double) = draw(FireworkMode.GALA, listOf(rovaniemi), rovaniemi.eye(metres), shell.bloomMillis + 200).first().size
        assertEquals(2.4f, size(500.0), 0f)
        assertEquals(6.05f, size(5_500.0), 0.15f)
    }

    @Test fun aShowComingIntoSight_changesTheShares_nothingElseDoes() {
        val now = shell(dadaocheng, FireworkPattern.PEONY)
        val alone = draw(FireworkMode.GALA, listOf(dadaocheng), dadaocheng.eye(1_000.0), now.bloomMillis + 200).size
        val eye = FireworkPoint(dadaocheng.centre.x * 0.6 + tower.centre.x * 0.4, 200.0, dadaocheng.centre.z * 0.6 + tower.centre.z * 0.4)
        val shells = engine.shells(FireworkMode.GALA, dadaocheng, now.bloomMillis + 200).size
        assertTrue(alone <= 192 * shells)
        val both = draw(FireworkMode.GALA, listOf(dadaocheng, tower), eye, now.bloomMillis + 200)
        val place = dadaocheng.points.single()
        assertTrue(both.count { hypot(it.x - place.x, it.z - place.z) < 400 } <= 96 * shells)
    }

    // endregion
    // region The same every time

    @Test fun theSameMoment_givesTheSameSparks_bitForBit() {
        val now = at("2026-12-31T23:59:50")
        val again = everyStage.map { it.show }.associateWith { show -> stages(show.map).first { it.show == show } }
        for (stage in everyStage) for (step in 0 until 300) {
            val one = FloatArray(engine.MOST_SPARKS * floats)
            val two = FloatArray(engine.MOST_SPARKS * floats)
            val eye = stage.eye(700.0)
            val count = engine.write(FireworkMode.GALA, listOf(stage), eye, now + step * 77L, null, one)
            assertEquals(count, engine.write(FireworkMode.GALA, listOf(again.getValue(stage.show)), eye, now + step * 77L, null, two))
            assertArrayEquals(one.map { it.toRawBits() }.toIntArray(), two.map { it.toRawBits() }.toIntArray())
            assertEquals(engine.booms(FireworkMode.GALA, listOf(stage), eye, now, now + step * 77L), engine.booms(FireworkMode.GALA, listOf(stage), eye, now, now + step * 77L))
        }
    }

    /** Pinned, so another machine, a new compiler or a changed number shows. Points of whole metres: the engine's own sums only. */
    @Test fun theNewYearsFirstMinute_isPinned() {
        val now = at("2027-01-01T00:00:00")
        val foot = FireworkPoint(100.0, 6.0, -200.0)
        val stages = listOf(FireworkStage(FireworkShow.TAIPEI_101, listOf(foot), foot), FireworkStage(FireworkShow.DADAOCHENG, listOf(FireworkPoint(-3_000.0, 5.0, 0.0)), null))
        val buffer = FloatArray(engine.MOST_SPARKS * floats)
        var digest = 17L
        for (step in 0 until 600) {
            val count = engine.write(FireworkMode.GALA, stages, FireworkPoint(0.0, 150.0, 900.0), now + step * 100L, null, buffer)
            digest = digest * 31 + count
            for (index in 0 until count * floats) digest = digest * 31 + buffer[index].toRawBits()
        }
        assertEquals(PINNED, digest)
    }

    // endregion
    // region The sound

    private fun boom(shell: FireworkShell, stage: FireworkStage, metres: Double) =
        engine.booms(FireworkMode.GALA, listOf(stage), shell.bloom.copy(x = shell.bloom.x + metres), shell.bloomMillis - 1, shell.bloomMillis)
            .firstOrNull { it.bloomMillis == shell.bloomMillis }

    @Test fun theBoom_comesLaterByTheSpeedOfSound() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        assertEquals(1.0, boom(shell, rovaniemi, 343.0)!!.delaySeconds, 1e-9)
        assertEquals(2_400.0 / 343.0, boom(shell, rovaniemi, 2_400.0)!!.delaySeconds, 1e-9)
        assertEquals(0.0, boom(shell, rovaniemi, 0.0)!!.delaySeconds, 1e-9)
    }

    @Test fun theBoom_isHeardTo2500m_andNoFarther() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        assertEquals(2_500.0 / 343.0, boom(shell, rovaniemi, 2_499.999)!!.delaySeconds, 1e-4)
        assertNull(boom(shell, rovaniemi, 2_500.01))
        assertTrue("still seen", engine.playing(FireworkMode.GALA, listOf(rovaniemi), rovaniemi.eye(2_600.0)).isNotEmpty())
    }

    @Test fun theBoom_isSofterWithDistance_neverLoud() {
        val shell = shell(rovaniemi, FireworkPattern.PEONY)
        val gains = (0..24).map { boom(shell, rovaniemi, it * 100.0)!!.gain }
        assertTrue(gains.zipWithNext().all { (a, b) -> b < a })
        assertEquals(0.6f, gains[0], 1e-6f)
        assertEquals("half as loud at 400 m", 0.3f, gains[4], 1e-6f)
        assertTrue(gains.last() in 0.05f..0.1f)
    }

    @Test fun askedFrameByFrame_eachBoomIsGivenOnce() {
        for (mode in listOf(FireworkMode.GALA, FireworkMode.SURPRISE)) for (stage in listOf(tower, harbour)) {
            val from = at("2027-01-01T00:00:00")
            val until = from + 600_000L
            val eye = stage.eye(300.0)
            val expected = (from / 60_000 * 60_000 / if (mode == FireworkMode.GALA) 10_000L else 52_500L).let { first ->
                (first - 2..first + 70).flatMap { engine.salvo(mode, stage, it) }.map { it.bloomMillis }.filter { it > from && it <= until }.sorted()
            }
            val heard = ArrayList<Long>()
            var last = from
            while (last < until) {
                val now = minOf(until, last + 17)
                heard += engine.booms(mode, listOf(stage), eye, last, now).map { it.bloomMillis }
                last = now
            }
            assertTrue(expected.size > 10)
            assertEquals(expected, heard.sorted())
        }
    }

    @Test fun backAfterAWhile_noBarrageOfOldBooms_andNoneForAClockSetBack() {
        val now = shell(tower, FireworkPattern.TOWER_CASCADE).bloomMillis + 500
        val eye = tower.eye(300.0)
        val back = engine.booms(FireworkMode.GALA, listOf(tower), eye, now - 3_600_000L, now)
        assertTrue(back.isNotEmpty())
        assertTrue(back.all { it.bloomMillis > now - 1_000 })
        assertEquals(engine.booms(FireworkMode.GALA, listOf(tower), eye, now - 1_000, now), back)
        assertEquals(emptyList<FireworkBoomCue>(), engine.booms(FireworkMode.GALA, listOf(tower), eye, now, now))
        assertEquals(emptyList<FireworkBoomCue>(), engine.booms(FireworkMode.GALA, listOf(tower), eye, now + 5_000, now))
    }

    @Test fun booms_comeInTheOrderTheyAreHeard() {
        // A second's climax over two barges: the near one is heard before the far one that opened first.
        val eye = harbour.points[1].copy(y = 100.0)
        val heard = (firstSalvo until firstSalvo + 80).filter { engine.beat(it) == Beat.CLIMAX }.map { salvo ->
            val last = engine.salvo(FireworkMode.GALA, harbour, salvo).maxOf { it.bloomMillis }
            engine.booms(FireworkMode.GALA, listOf(harbour), eye, last - 900, last)
        }
        for (cues in heard) {
            assertEquals(4, cues.size)
            val arrivals = cues.map { it.bloomMillis + it.delaySeconds * 1_000 }
            assertEquals(arrivals.sorted(), arrivals)
            assertNotEquals("not simply as they opened", cues.map { it.bloomMillis }.sorted(), cues.map { it.bloomMillis })
        }
    }

    // endregion

    private companion object {
        const val PINNED = 2289624029239622850L
    }
}
