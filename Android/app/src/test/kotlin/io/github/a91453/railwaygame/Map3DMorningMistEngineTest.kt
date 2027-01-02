package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest
import io.github.a91453.railwaygame.Map3DMorningMistEngine as Engine
import io.github.a91453.railwaygame.Map3DMorningMistSky as Sky
import io.github.a91453.railwaygame.Map3DMorningMistViewMode as ViewMode
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereEngine as AtmosphereEngine
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereKind as AtmosphereKind
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSeason as AtmosphereSeason

/**
 * Decision 2585 (H10): Android 1:1 cross-platform parity tests for
 * [Map3DMorningMistEngine], pinned against the same fixed-seed golden vectors
 * as iOS `Tests/GamePresentationTests/Map3DMorningMistTests.swift` and a
 * SHA-256 source lock on `Sources/GamePresentation/Map3DMorningMist.swift`
 * with zero non-null assertion operators.
 */
class Map3DMorningMistEngineTest {
    private data class MistDayGolden(
        val seed: ULong,
        val year: Long,
        val month: Int,
        val expectedDays: List<Int>,
    )

    private companion object {
        const val SWIFT_SOURCE_PATH = "Sources/GamePresentation/Map3DMorningMist.swift"
        const val SWIFT_SOURCE_RAW_SHA256 =
            "8fe86ca8e342216f3b64d0ffa655f8c1151c768ce88d96ad17671b1324a60df5"
        const val SWIFT_SOURCE_STRIPPED_SHA256 =
            "306dd4a10f0e86adf2f0476abd2e1d1e428bcbc17d5513680026e2a1b2818471"

        val FIXED_SEED_GOLDENS = listOf(
            MistDayGolden(0x0uL, 0L, 3, listOf(3, 12, 14, 20, 22, 28)),
            MistDayGolden(0x0uL, 0L, 4, listOf(10, 14, 21, 23, 26, 30)),
            MistDayGolden(0x0uL, 1L, 3, listOf(2, 4, 8, 18, 23, 27)),
            MistDayGolden(0x0uL, 1L, 4, listOf(6, 10, 18, 19, 21, 30)),
            MistDayGolden(0x0uL, 5L, 3, listOf(1, 2, 3, 9, 15, 24)),
            MistDayGolden(0x0uL, 5L, 4, listOf(4, 7, 12, 17, 22, 30)),
            MistDayGolden(0x2auL, 0L, 3, listOf(5, 12, 14, 20, 24, 27)),
            MistDayGolden(0x2auL, 0L, 4, listOf(2, 5, 6, 9, 10, 14)),
            MistDayGolden(0x2auL, 1L, 3, listOf(3, 8, 10, 11, 13, 19)),
            MistDayGolden(0x2auL, 1L, 4, listOf(6, 12, 17, 23, 26, 29)),
            MistDayGolden(0x13525cduL, 0L, 3, listOf(4, 6, 10, 22, 27, 28)),
            MistDayGolden(0x13525cduL, 0L, 4, listOf(10, 14, 17, 21, 24, 30)),
            MistDayGolden(0xcafebabe12345678uL, 0L, 3, listOf(9, 10, 13, 17, 28, 30)),
            MistDayGolden(0xcafebabe12345678uL, 0L, 4, listOf(2, 6, 10, 13, 17, 29)),
        )

        val FIXED_WEIGHT_GOLDENS = listOf(
            0 to 0, 299 to 0, 300 to 0, 301 to 3, 305 to 74, 310 to 259, 315 to 500,
            320 to 741, 325 to 926, 329 to 997, 330 to 1_000, 360 to 1_000, 450 to 1_000,
            510 to 1_000, 511 to 997, 515 to 926, 520 to 741, 525 to 500, 530 to 259,
            535 to 74, 539 to 3, 540 to 0, 541 to 0, 720 to 0, 1_380 to 0,
        )

        fun sha256Hex(bytes: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    }

    @Test
    fun marchAndAprilHaveExactlySixMistDaysAcrossYearsAndSeeds() {
        val seeds = listOf(0uL, 1uL, 42uL, 20_260_301uL, 0xCAFE_BABE_1234_5678uL, ULong.MAX_VALUE)
        for (seed in seeds) {
            for (year in 0L until 12L) {
                for (month in listOf(3, 4)) {
                    val days = Engine.mistDays(year = year, month = month, seed = seed)
                    val maxDay = if (month == 3) 31 else 30
                    assertEquals("seed=$seed year=$year month=$month", 6, days.size)
                    assertEquals("must be 6 distinct days", 6, days.toSet().size)
                    assertEquals("must be sorted ascending", days.sorted(), days)
                    assertTrue(days.all { it in 1..maxDay })

                    val count = (1..maxDay).count { day ->
                        Engine.isMistDay(year = year, month = month, day = day, seed = seed)
                    }
                    assertEquals("isMistDay count mismatch for year=$year month=$month", 6, count)
                }
            }
        }
    }

    @Test
    fun nonMarchAndAprilMonthsHaveZeroMistDays() {
        val nonMistMonths = listOf(0, 1, 2, 5, 6, 7, 8, 9, 10, 11, 12, 13)
        for (month in nonMistMonths) {
            assertEquals("month=$month", emptyList<Int>(), Engine.mistDays(year = 0L, month = month, seed = 42uL))
            for (day in 1..31) {
                assertFalse(Engine.isMistDay(year = 0L, month = month, day = day, seed = 42uL))
                val state = Engine.evaluate(
                    region = RegionID.HONG_KONG,
                    year = 0L,
                    month = month,
                    day = day,
                    minuteOfDay = 390,
                    sky = Sky.CLEAR,
                    mode = ViewMode.VIEWING,
                    seed = 42uL,
                )
                assertFalse(state.isMistDay)
                assertFalse(state.isActive)
                assertEquals(0, state.intensityPermille)
                assertEquals(0.0, state.intensity, 0.0)
            }
        }
        assertFalse(Engine.isMistDay(year = 0L, month = 3, day = 0, seed = 0uL))
        assertFalse(Engine.isMistDay(year = 0L, month = 3, day = 32, seed = 0uL))
        assertFalse(Engine.isMistDay(year = 0L, month = 4, day = 31, seed = 0uL))
    }

    @Test
    fun fixedSeedGoldensMatchCrossPlatformVectors() {
        for (item in FIXED_SEED_GOLDENS) {
            val actual = Engine.mistDays(year = item.year, month = item.month, seed = item.seed)
            assertEquals("seed=${item.seed} year=${item.year} month=${item.month}", item.expectedDays, actual)
        }
        for ((minute, permille) in FIXED_WEIGHT_GOLDENS) {
            assertEquals("minute=$minute", permille, Engine.timeWeightPermille(minute))
        }
    }

    @Test
    fun onlyHongKongSupportsMorningMist() {
        val nonHkRegions = listOf(
            RegionID.TAIWAN,
            RegionID.FUKUOKA,
            RegionID.JP_KANSAI,
            RegionID.ROVANIEMI,
            RegionID.JP_NAGOYA,
            RegionID.JP_TOKYO,
            RegionID.JP_SANYO,
            RegionID.JP_HOKURIKU,
        )
        assertTrue(Engine.supports(RegionID.HONG_KONG))

        val hkState = Engine.evaluate(
            region = RegionID.HONG_KONG,
            year = 0L,
            month = 3,
            day = 3,
            minuteOfDay = 420,
            sky = Sky.CLEAR,
            mode = ViewMode.VIEWING,
            seed = 0uL,
        )
        assertTrue(hkState.isMistDay)
        assertTrue(hkState.isActive)
        assertEquals(1_000, hkState.intensityPermille)
        assertEquals(1.0, hkState.intensity, 0.0)

        for (region in nonHkRegions) {
            assertFalse(region.rawValue, Engine.supports(region))
            for (month in listOf(3, 4)) {
                for (day in Engine.mistDays(year = 0L, month = month, seed = 0uL)) {
                    val state = Engine.evaluate(
                        region = region,
                        year = 0L,
                        month = month,
                        day = day,
                        minuteOfDay = 420,
                        sky = Sky.CLEAR,
                        mode = ViewMode.VIEWING,
                        seed = 0uL,
                    )
                    assertEquals("${region.rawValue} month=$month day=$day", Map3DMorningMistState.NONE, state)
                    assertEquals(0.0, state.intensity, 0.0)
                }
            }
        }
    }

    @Test
    fun rainThunderstormTyphoonAndNightProduceZeroMist() {
        for (wetSky in listOf(Sky.RAIN, Sky.THUNDERSTORM, Sky.TYPHOON)) {
            val state = Engine.evaluate(
                region = RegionID.HONG_KONG,
                year = 0L,
                month = 3,
                day = 3,
                minuteOfDay = 390,
                sky = wetSky,
                mode = ViewMode.VIEWING,
                seed = 0uL,
            )
            assertTrue(state.isMistDay)
            assertFalse(wetSky.rawValue, state.isActive)
            assertFalse(state.suppressedByMode)
            assertEquals(0, state.intensityPermille)
            assertEquals(0.0, state.intensity, 0.0)
        }

        for (minute in listOf(0, 60, 180, 299, 300, 540, 541, 720, 1_080, 1_350, 1_439)) {
            val state = Engine.evaluate(
                region = RegionID.HONG_KONG,
                year = 0L,
                month = 3,
                day = 3,
                minuteOfDay = minute,
                sky = Sky.CLEAR,
                mode = ViewMode.VIEWING,
                seed = 0uL,
            )
            assertTrue(state.isMistDay)
            assertFalse("minute=$minute", state.isActive)
            assertEquals("minute=$minute", 0, state.intensityPermille)
        }
    }

    @Test
    fun buildAndRouteEditingModesForceZeroWhileViewingFollowPhotoAllowMist() {
        for (mode in listOf(ViewMode.VIEWING, ViewMode.FOLLOW_TRAIN, ViewMode.PHOTO)) {
            assertTrue(mode.rawValue, mode.allowsMist)
            val state = Engine.evaluate(
                region = RegionID.HONG_KONG,
                year = 0L,
                month = 3,
                day = 3,
                minuteOfDay = 390,
                sky = Sky.CLEAR,
                mode = mode,
                seed = 0uL,
            )
            assertTrue(mode.rawValue, state.isActive)
            assertFalse(mode.rawValue, state.suppressedByMode)
            assertEquals(mode.rawValue, 1_000, state.intensityPermille)
            assertEquals(1.0, state.intensity, 0.0)
        }

        for (blockedMode in listOf(ViewMode.TRACK_BUILDING, ViewMode.ROUTE_EDITING)) {
            assertFalse(blockedMode.rawValue, blockedMode.allowsMist)
            val state = Engine.evaluate(
                region = RegionID.HONG_KONG,
                year = 0L,
                month = 3,
                day = 3,
                minuteOfDay = 390,
                sky = Sky.CLEAR,
                mode = blockedMode,
                seed = 0uL,
            )
            assertTrue(state.isMistDay)
            assertFalse(blockedMode.rawValue, state.isActive)
            assertTrue(blockedMode.rawValue, state.suppressedByMode)
            assertEquals(blockedMode.rawValue, 0, state.intensityPermille)
            assertEquals(0.0, state.intensity, 0.0)
        }
    }

    @Test
    fun smoothRampUpPlateauAndFadeOutTransition() {
        var prev = 0
        for (minute in 300..330) {
            val weight = Engine.timeWeightPermille(minute)
            assertTrue("ramp-up must be monotone at minute $minute", weight >= prev)
            prev = weight
        }
        assertEquals(0, Engine.timeWeightPermille(300))
        assertEquals(500, Engine.timeWeightPermille(315))
        assertEquals(1_000, Engine.timeWeightPermille(330))

        for (minute in 330..510) {
            assertEquals("plateau at minute $minute", 1_000, Engine.timeWeightPermille(minute))
        }

        prev = 1_000
        for (offset in 0..30) {
            val fadeWeight = Engine.timeWeightPermille(510 + offset)
            val mirrorRamp = Engine.timeWeightPermille(330 - offset)
            assertTrue("fade-out must be monotone at offset $offset", fadeWeight <= prev)
            assertEquals("fade-out must mirror ramp-up at offset $offset", mirrorRamp, fadeWeight)
            prev = fadeWeight
        }
        assertEquals(500, Engine.timeWeightPermille(525))
        assertEquals(0, Engine.timeWeightPermille(540))

        assertEquals(500, Engine.timeWeightPermille(1_440 + 315))
        assertEquals(500, Engine.timeWeightPermille(-1_440 + 525))

        for (minute in 0 until 1_440) {
            val continuous = Engine.smoothWeight(minute.toDouble())
            val integer = Engine.timeWeightPermille(minute).toDouble() / 1_000.0
            assertEquals("minute=$minute", integer, continuous, 0.0006)
        }
        assertEquals(0.0008148, Engine.smoothWeight(300.5), 0.0001)
        assertEquals(0.0, Engine.smoothWeight(Double.NaN), 0.0)
        assertEquals(0.0, Engine.smoothWeight(Double.POSITIVE_INFINITY), 0.0)
    }

    @Test
    fun atmosphereBridgeBlendsCleanlyAndHoldsAllDecision1516Guards() {
        for (minute in 0 until 1_440) {
            val result = Engine.evaluateAtmosphere(
                region = RegionID.HONG_KONG,
                year = 0L,
                month = 3,
                day = 3,
                minuteOfDay = minute,
                sky = Sky.CLEAR,
                mode = ViewMode.VIEWING,
                seed = 0uL,
            )
            val sample = result.atmosphere
            assertNotNull("minute=$minute", sample)
            if (sample != null) {
                assertEquals("minute=$minute", emptyList<String>(), AtmosphereEngine.validate(sample))
                val clear = AtmosphereEngine.sample(AtmosphereKind.CLEAR, AtmosphereSeason.SPRING, minute)
                val mist = AtmosphereEngine.sample(AtmosphereKind.MORNING_MIST, AtmosphereSeason.SPRING, minute)
                when (result.state.intensityPermille) {
                    0 -> {
                        assertEquals("minute=$minute", AtmosphereKind.CLEAR, sample.weather)
                        assertEquals("minute=$minute", clear, sample)
                    }
                    1_000 -> {
                        assertEquals("minute=$minute", AtmosphereKind.MORNING_MIST, sample.weather)
                        assertEquals("minute=$minute", mist, sample)
                    }
                    else -> {
                        assertEquals("minute=$minute", AtmosphereKind.MORNING_MIST, sample.weather)
                        assertNotNull(clear)
                        assertNotNull(mist)
                        if (clear != null && mist != null) {
                            val minFog = minOf(clear.fogStartMeters, mist.fogStartMeters)
                            val maxFog = maxOf(clear.fogStartMeters, mist.fogStartMeters)
                            assertTrue("minute=$minute", sample.fogStartMeters in minFog..maxFog)
                            val minOp = minOf(clear.maxFogOpacityPermille, mist.maxFogOpacityPermille)
                            val maxOp = maxOf(clear.maxFogOpacityPermille, mist.maxFogOpacityPermille)
                            assertTrue("minute=$minute", sample.maxFogOpacityPermille in minOp..maxOp)
                        }
                    }
                }
            }
        }

        val buildResult = Engine.evaluateAtmosphere(
            region = RegionID.HONG_KONG,
            year = 0L,
            month = 3,
            day = 3,
            minuteOfDay = 390,
            sky = Sky.CLEAR,
            mode = ViewMode.TRACK_BUILDING,
            seed = 0uL,
        )
        assertTrue(buildResult.state.suppressedByMode)
        assertEquals(0, buildResult.state.intensityPermille)
        assertEquals(
            AtmosphereEngine.sample(AtmosphereKind.CLEAR, AtmosphereSeason.SPRING, 390),
            buildResult.atmosphere,
        )

        val rainResult = Engine.evaluateAtmosphere(
            region = RegionID.HONG_KONG,
            year = 0L,
            month = 3,
            day = 3,
            minuteOfDay = 390,
            sky = Sky.RAIN,
            mode = ViewMode.VIEWING,
            seed = 0uL,
        )
        assertFalse(rainResult.state.isActive)
        assertEquals(
            AtmosphereEngine.sample(AtmosphereKind.LIGHT_RAIN, AtmosphereSeason.SPRING, 390),
            rainResult.atmosphere,
        )
    }

    @Test
    fun gameSecondsConvenienceMatchesCalendarDate() {
        val day = GameCalendar.day(year = 0L, month = 3, day = 3)
        val gameSeconds = day * 86_400L + 390L * 60L
        assertTrue(Engine.isMistDay(gameDay = day, seed = 0uL))
        val state = Engine.evaluateAtGameSeconds(
            region = RegionID.HONG_KONG,
            gameSeconds = gameSeconds,
            sky = Sky.CLEAR,
            mode = ViewMode.FOLLOW_TRAIN,
            seed = 0uL,
        )
        assertTrue(state.isActive)
        assertEquals(1_000, state.intensityPermille)
    }

    @Test
    fun swiftSourceLockAndPureKotlinHygieneHold() {
        val swiftFile = StringsAndWiringTestSources.repositoryFile(SWIFT_SOURCE_PATH)
        val rawBytes = swiftFile.readBytes()
        assertEquals(
            "Map3DMorningMist.swift changed; port changes to Map3DMorningMistEngine.kt and update SHA-256 lock",
            SWIFT_SOURCE_RAW_SHA256,
            sha256Hex(rawBytes),
        )
        val stripped = rawBytes.toString(Charsets.UTF_8)
            .replace(Regex("//.*"), "")
            .replace(Regex("\\s+"), "")
            .toByteArray(Charsets.UTF_8)
        assertEquals(SWIFT_SOURCE_STRIPPED_SHA256, sha256Hex(stripped))

        // Engine file must stay pure Kotlin (no Android framework imports or non-null assertions).
        val kotlinSource = StringsAndWiringTestSources.source("Map3DMorningMistEngine.kt")
        val nonNullBang = "!" + "!"
        assertFalse("Map3DMorningMistEngine.kt must not import android.*", kotlinSource.contains("import android."))
        assertFalse("Map3DMorningMistEngine.kt must not use non-null assertion operator", kotlinSource.contains(nonNullBang))
    }
}
