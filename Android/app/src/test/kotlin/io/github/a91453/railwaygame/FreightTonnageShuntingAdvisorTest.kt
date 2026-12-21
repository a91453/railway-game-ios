package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.FreightTonnageRegistry as R
import io.github.a91453.railwaygame.RailFreightShuntingEngine as Engine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Decision 1728: the freight tonnage and siding estimates, as iOS
 * `FreightTonnageShuntingAdvisorTests` (decisions 1629 and 1655) and
 * `RailFreightTonnageShuntingTests` (decision 1562) pin them. The iOS world
 * scenarios are given here as the plain values the world hands in: the
 * selection rule, the route's steepest grade and slowest posted speed.
 */
class FreightTonnageShuntingAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    private fun advisor(
        region: AdvisorRailRegion,
        type: FreightLeadTrainType? = null,
        cars: Long,
        cargoTons: Long,
        track: FreightTonnageTrack? = null,
    ): FreightTonnageShuntingAdvisor {
        val estimate = FreightTonnageShuntingAdvisor.estimate(region, type, cars, cargoTons, track)
        assertNotNull("$region $cars cars $cargoTons t", estimate)
        return estimate!!
    }

    /** iOS `TestLine` and the world's straight level berths: grade 0 / 1, no posted curve limit. */
    private val levelStraight = FreightTonnageTrack.of(0, 1)

    private fun request(
        corridor: String = "twNorthLinkHeping",
        lead: String = "traR200",
        wagon: String = "twCementHopper",
        count: Long = 30,
        payload: Long = 40,
        weather: FreightTonnageWeather = FreightTonnageWeather.DRY,
        siding: String = "twHepingCementSilo",
        push: Long = 20,
        entry: Long = 12,
    ) = FreightTonnageRequest(corridor, lead, wagon, count, payload, weather, siding, push, entry)

    private fun corridor(id: String) = R.corridors.first { it.id == id }

    private fun locomotive(id: String) = R.locomotives.first { it.id == id }

    private fun catalog(
        locomotives: List<FreightTonnageLocomotive> = R.locomotives,
        wagons: List<FreightTonnageWagon> = R.wagons,
        corridors: List<FreightTonnageCorridor> = R.corridors,
        sidings: List<RailFreightShuntingSiding> = R.sidings,
    ) = FreightTonnageCatalog(locomotives, wagons, corridors, sidings)

    private fun assertRefused(
        request: FreightTonnageRequest,
        expected: RailFreightShuntingError,
        catalog: FreightTonnageCatalog = FreightTonnageCatalog.standard,
    ) {
        try {
            Engine.evaluate(request, catalog)
            fail("expected $expected")
        } catch (refused: RailFreightShuntingException) {
            assertEquals(expected, refused.error)
        }
    }

    private val g = FreightTonnageSourceLevel.GAME_DEFAULT

    // MARK: - The advisor (iOS FreightTonnageShuntingAdvisorTests)

    @Test
    fun passengerAndUnassignedEmptyTrainHaveNoCard() {
        assertFalse(FreightTonnageShuntingAdvisor.shows(assignedLineIsFreight = false, cargoTons = 0))
        assertFalse(FreightTonnageShuntingAdvisor.shows(assignedLineIsFreight = null, cargoTons = 0))
        // A passenger assignment always takes precedence over cargo on board.
        assertFalse(FreightTonnageShuntingAdvisor.shows(assignedLineIsFreight = false, cargoTons = 81))
        assertTrue(FreightTonnageShuntingAdvisor.shows(assignedLineIsFreight = true, cargoTons = 0))
        assertTrue(FreightTonnageShuntingAdvisor.shows(assignedLineIsFreight = null, cargoTons = 81))
    }

    @Test
    fun levelStraightRouteGivesNoGradeAndTheGentlestRadius() {
        assertEquals(FreightTonnageTrack(0, 8_247), levelStraight)
        assertEquals(400L, FreightTonnageTrack.CURVE_HIGHEST_KMH)
        assertEquals(1940L, FreightTonnageTrack.CURVE_KMH_SQUARED_PER_METRE)
        // A creeping 15 km/h limit stays at the engine's radius floor.
        assertEquals(R.CURVE_RADIUS_FLOOR_M, FreightTonnageTrack.of(0, 1, 15).radiusM)
        // Up or down, reduced or not, rounded up; a huge denominator does not overflow.
        assertEquals(24L, FreightTonnageTrack.of(-192, 8_192).gradePermille)
        assertEquals(24L, FreightTonnageTrack.of(3, 128).gradePermille)
        assertEquals(20L, FreightTonnageTrack.of(1, 50).gradePermille)
        assertEquals(1L, FreightTonnageTrack.of(1, Long.MAX_VALUE).gradePermille)
        assertEquals(1_000L, FreightTonnageTrack.of(Long.MAX_VALUE, Long.MAX_VALUE).gradePermille)
    }

    @Test
    fun emptyAndPartLoadedFreightUseCurrentCarsAndCargo() {
        val empty = advisor(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 0, track = levelStraight)
        assertEquals(88L, empty.result.trailingTons)
        assertEquals("Level track, minimum curve allowance", 1L, empty.result.equivalentGradePermille)
        val loaded = advisor(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 81, track = levelStraight)
        assertEquals("Four 22 t wagons with 21 t each after rounding up", 172L, loaded.result.trailingTons)
        assertEquals(268L, loaded.totalTons)
        assertEquals(68L, loaded.result.consistLengthM)
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, loaded.result.verdict)

        // Unassigned: no journey, so the regional profile.
        val detached = advisor(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 81)
        assertEquals(loaded.totalTons, detached.totalTons)
        assertEquals("No journey, use the regional profile", 12L, detached.result.equivalentGradePermille)
    }

    @Test
    fun mapRegionsChooseRegionalStockAndSidings() {
        val maps = listOf(
            Triple(AdvisorRailRegion.TAIWAN, "traR200", "twHepingCementSilo"),
            Triple(AdvisorRailRegion.HONG_KONG, "hkSandboxDiesel", "hkHungHomFreightYard"),
            Triple(AdvisorRailRegion.KANSAI, "jrfEF210", "jpNagoyaFreightTerminal"),
            Triple(AdvisorRailRegion.KYUSHU, "jrfEF210", "jpHiroshimaFreightTerminal"),
            Triple(AdvisorRailRegion.ROVANIEMI, "vrSr3", "fiRovaniemiTimberYard"),
        )
        for ((region, lead, siding) in maps) {
            val estimate = advisor(region, cars = 4, cargoTons = 0, track = levelStraight)
            assertEquals(region, estimate.region)
            assertEquals(lead, estimate.result.leadLocomotiveId)
            assertEquals(siding, estimate.result.sidingId)
        }
        // The Taiwan lead follows the train's type.
        val leads = mapOf(
            FreightLeadTrainType.R100_CHU_KUANG to "traR100",
            FreightLeadTrainType.BLUE_TRAIN to "traR100",
            FreightLeadTrainType.R200_CHU_KUANG to "traR200",
            FreightLeadTrainType.E200_CHU_KUANG to "traE200",
            FreightLeadTrainType.E500_CHU_KUANG to "traE500",
            FreightLeadTrainType.MING_RI to "traE500",
            FreightLeadTrainType.FORMOSA_STAR to "traE500",
            FreightLeadTrainType.ALISHAN to "afrDiesel",
            FreightLeadTrainType.OTHER to "traR200",
        )
        for ((type, lead) in leads) {
            assertEquals(type.name, lead, advisor(AdvisorRailRegion.TAIWAN, type, cars = 1, cargoTons = 0).result.leadLocomotiveId)
        }
    }

    @Test
    fun fullTrainOnSteepRouteNeedsHelperOrIsRejectedWithoutOne() {
        // A climb of 192 / 8192, rounded up to 24‰, on straight track.
        val hill = FreightTonnageTrack.of(192, 8_192)
        assertEquals(24L, hill.gradePermille)
        val estimate = advisor(AdvisorRailRegion.TAIWAN, cars = 16, cargoTons = 640, track = hill)
        assertEquals(25L, estimate.result.equivalentGradePermille)
        assertEquals(FreightTonnageVerdict.REQUIRE_BANKING_HELPER, estimate.result.verdict)
        val rejected = advisor(AdvisorRailRegion.KANSAI, cars = 16, cargoTons = 640, track = hill)
        assertEquals(FreightTonnageVerdict.OVER_RATING_REJECTED, rejected.result.verdict)
        assertEquals(RailFreightShuntingVerdict.NOT_REACHED, rejected.result.shunting)
    }

    @Test
    fun sharpBendReducesRatingOnLevelTrack() {
        // iOS reads a tight cubic's posted limit from the world; any limit of
        // 44 km/h or less stands for a radius under 100 m.
        val track = FreightTonnageTrack.of(0, 1, 40)
        assertEquals(0L, track.gradePermille)
        assertTrue(track.radiusM < 100)
        val estimate = advisor(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 0, track = track)
        assertTrue(estimate.result.equivalentGradePermille > 8)
        assertEquals(FreightTonnageTrack.of(0, 1, 44).radiusM, 99L)
    }

    @Test
    fun referenceRakesAndRefusalBeforeShunting() {
        // Decision 1562 ft-01 to ft-03 exceed the playable 16-car limit.
        val single = advisor(AdvisorRailRegion.TAIWAN, cars = 30, cargoTons = 1_200)
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, single.result.verdict)
        assertEquals(1_949L, single.result.ratedSingleTons)
        assertEquals("The locomotive counts in train weight but not in the rating", 1_956L, single.totalTons)
        val helper = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.E500_CHU_KUANG, cars = 40, cargoTons = 1_600)
        assertEquals(FreightTonnageVerdict.REQUIRE_BANKING_HELPER, helper.result.verdict)
        assertEquals(499L, helper.result.consistLengthM)
        val split = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.E500_CHU_KUANG, cars = 70, cargoTons = 2_800)
        assertEquals(FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED, split.result.verdict)
        assertEquals(2L, split.result.parts)
        assertEquals(439L, split.result.consistLengthM)
        assertEquals(RailFreightShuntingVerdict.CLEAR, split.result.shunting)
        val mountain = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.ALISHAN, cars = 16, cargoTons = 128)
        assertEquals(FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED, mountain.result.verdict)
        assertEquals(2L, mountain.result.parts)
        assertEquals(82L, mountain.result.consistLengthM)
        val rejected = advisor(AdvisorRailRegion.KANSAI, cars = 40, cargoTons = 840)
        assertEquals(FreightTonnageVerdict.OVER_RATING_REJECTED, rejected.result.verdict)
        assertEquals(RailFreightShuntingVerdict.NOT_REACHED, rejected.result.shunting)
        assertNull(rejected.sidingDetails(en))
    }

    @Test
    fun outOfRangeConsistHasNoEstimate() {
        assertNull(FreightTonnageShuntingAdvisor.estimate(AdvisorRailRegion.TAIWAN, cars = 0, cargoTons = 0))
        assertNull(FreightTonnageShuntingAdvisor.estimate(AdvisorRailRegion.TAIWAN, cars = 121, cargoTons = 0))
        assertNull(FreightTonnageShuntingAdvisor.estimate(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = -1))
        // More than a car holds, or a grade beyond the engine's ceiling, is refused.
        assertNull(FreightTonnageShuntingAdvisor.estimate(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 161))
        assertNull(
            FreightTonnageShuntingAdvisor.estimate(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 0, track = FreightTonnageTrack(101, 8_247)),
        )
        assertEquals("No estimate for this consist", FreightTonnageShuntingAdvisor.unavailable(en))
        assertEquals("此編組無法試算", FreightTonnageShuntingAdvisor.unavailable(zh))
        assertEquals("この編成では試算できません", FreightTonnageShuntingAdvisor.unavailable(ja))
    }

    @Test
    fun gameLoadsAreNotClippedToTheModelWagonCapacity() {
        val full = advisor(AdvisorRailRegion.KANSAI, cars = 16, cargoTons = 640)
        assertEquals(944L, full.result.trailingTons)
        val narrow = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.ALISHAN, cars = 1, cargoTons = 40)
        assertEquals(FreightTonnageVerdict.AXLE_LOAD_EXCEEDED, narrow.result.verdict)
        assertEquals(RailFreightShuntingVerdict.NOT_REACHED, narrow.result.shunting)
    }

    @Test
    fun sidingAndCrossingCanRestrictAnOtherwiseHaulableTrain() {
        val long = advisor(AdvisorRailRegion.KANSAI, cars = 27, cargoTons = 567)
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, long.result.verdict)
        assertEquals(RailFreightShuntingVerdict.CONSIST_TOO_LONG_FOR_SIDING, long.result.shunting)
        val timber = advisor(AdvisorRailRegion.ROVANIEMI, cars = 25, cargoTons = 1_000)
        assertEquals(RailFreightShuntingVerdict.CROSSING_CUT_REQUIRED, timber.result.shunting)
        assertEquals(127L, timber.result.crossingOccupancySeconds)
        assertEquals(2L, timber.result.crossingCuts)
        assertTrue(timber.sidingWarning)
    }

    @Test
    fun playerTextInAllThreeLanguages() {
        val card = advisor(AdvisorRailRegion.HONG_KONG, cars = 16, cargoTons = 640)
        assertEquals("One locomotive is enough", card.traction(en))
        assertEquals("單機可牽引", card.traction(zh))
        assertEquals("機関車1両でけん引可能", card.traction(ja))
        assertEquals("専用線に進入可能", card.shunting(ja))
        assertEquals("貨車総重量 1,040 t · 単機のけん引定数 2,007 t", card.tonnage(ja))
        assertTrue(card.summary(zh).contains("列車估算總重 1,140 噸"))
        for (language in AdvisorLanguage.values()) {
            val details = card.sidingDetails(language)
            assertNotNull(details)
            for (value in listOf("16,667 / 20,000", "258", "450", "20", "15 / 25", "10 / 15", "64 / 120")) {
                assertTrue(details, details!!.contains(value))
            }
        }
    }

    @Test
    fun everyLineOfTheCardInEveryLanguage() {
        val card = advisor(AdvisorRailRegion.HONG_KONG, cars = 16, cargoTons = 640)
        assertFalse(card.needsAction)
        assertFalse(card.sidingWarning)
        assertEquals("Freight tonnage and siding assessment", FreightTonnageShuntingAdvisor.title(en))
        assertEquals("貨運牽引噸位與專用線調車評估", FreightTonnageShuntingAdvisor.title(zh))
        assertEquals("貨物列車のけん引定数と専用線の入換判定", FreightTonnageShuntingAdvisor.title(ja))
        assertEquals("Wagons 1,040 t · Single-loco rating 2,007 t", card.tonnage(en))
        assertEquals("Est. train weight 1,140 t · Equivalent ruling grade 10‰", card.summary(en))
        assertEquals("推定列車総重量 1,140 t · 換算勾配 10‰", card.summary(ja))
        assertEquals(
            "Axle load 16,667 / 20,000 kg\nEntry length 258 / 450 m · Reserve 20 m at buffer stop\n" +
                "Propelling 15 / 25 km/h · Yard entry 10 / 15 km/h\nCrossing closure 64 / 120 s",
            card.sidingDetails(en),
        )
        assertEquals(
            "軸重 16,667 / 20,000 公斤\n入線長 258 / 有效長 450 公尺 · 車擋需留 20 公尺\n" +
                "推進 15 / 25 km/h · 進場 10 / 15 km/h\n平交道封閉 64 / 120 秒",
            card.sidingDetails(zh),
        )
        assertEquals(
            "軸重 16,667 / 20,000 kg\n進入時の編成長 258 / 有効長 450 m · 車止めまで 20 m 確保\n" +
                "推進 15 / 25 km/h · 構内進入 10 / 15 km/h\n踏切遮断時間 64 / 120 秒",
            card.sidingDetails(ja),
        )
        assertEquals("Hong Kong · Dry track, regional route and siding estimates only", card.note(en))
        assertEquals("香港 · 依區域預設路線與專用線試算，假設軌面乾燥", card.note(zh))
        assertEquals("香港 · 乾燥したレールと地域の標準路線・専用線での試算", card.note(ja))

        val tracked = advisor(AdvisorRailRegion.ROVANIEMI, cars = 4, cargoTons = 0, track = levelStraight)
        assertEquals("Rovaniemi, Finland · Dry track and simulated siding, estimate only", tracked.note(en))
        assertEquals("芬蘭羅瓦涅米 · 乾軌與模擬專用線，僅供試算", tracked.note(zh))
        assertEquals("フィンランド・ロヴァニエミ · 乾燥したレールと仮想の専用線での試算", tracked.note(ja))
        assertEquals("日本・九州 · 乾燥したレールと地域の標準路線・専用線での試算", advisor(AdvisorRailRegion.KYUSHU, cars = 4, cargoTons = 0).note(ja))
        assertEquals("日本京阪神 · 依區域預設路線與專用線試算，假設軌面乾燥", advisor(AdvisorRailRegion.KANSAI, cars = 4, cargoTons = 0).note(zh))
        assertEquals("台湾 · 乾燥したレールと地域の標準路線・専用線での試算", advisor(AdvisorRailRegion.TAIWAN, cars = 4, cargoTons = 0).note(ja))

        val split = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.E500_CHU_KUANG, cars = 70, cargoTons = 2_800)
        assertTrue(split.needsAction)
        assertEquals("Split into 2 parts at the yard", split.traction(en))
        assertEquals("需於調車場解聯分 2 批", split.traction(zh))
        assertEquals("操車場で2編成に分割", split.traction(ja))
        assertEquals("No level crossing", split.sidingDetails(en)!!.lines().last())
        assertEquals("踏切なし", split.sidingDetails(ja)!!.lines().last())
        val helper = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.E500_CHU_KUANG, cars = 40, cargoTons = 1_600)
        assertEquals("補機の連結が必要", helper.traction(ja))
        val rejected = advisor(AdvisorRailRegion.KANSAI, cars = 40, cargoTons = 840)
        assertEquals("けん引定数を超えるため運転不可", rejected.traction(ja))
        assertEquals("専用線への進入は未判定", rejected.shunting(ja))
        assertEquals("Siding entry not assessed", rejected.shunting(en))
        val axle = advisor(AdvisorRailRegion.TAIWAN, FreightLeadTrainType.ALISHAN, cars = 1, cargoTons = 40)
        assertEquals("Rejected for excess axle load", axle.traction(en))
        assertEquals("軸重制限を超えるため運転不可", axle.traction(ja))
        val long = advisor(AdvisorRailRegion.KANSAI, cars = 27, cargoTons = 567)
        assertEquals("編成が線路有効長を超過", long.shunting(ja))
        val timber = advisor(AdvisorRailRegion.ROVANIEMI, cars = 25, cargoTons = 1_000)
        assertEquals("Crossing requires 2 separate moves", timber.shunting(en))
        assertEquals("平交道需分 2 次推進", timber.shunting(zh))
        assertEquals("踏切では2回に分けて推進", timber.shunting(ja))
    }

    // MARK: - The registry (iOS RailFreightTonnageShuntingTests)

    @Test
    fun constantsMatchStaticValuesAndSources() {
        val byId = R.constants.associateBy { it.id }
        assertEquals(R.constants.size, byId.size)
        val e = FreightTonnageSourceLevel.EXACT_MATH
        val pinned = listOf(
            Triple("gravityMicroNewtonPerTonnePerPermille", R.GRAVITY_MICRO_NEWTON_PER_TONNE_PER_PERMILLE, e),
            Triple("microNewtonPerKiloNewton", R.MICRO_NEWTON_PER_KILO_NEWTON, e),
            Triple("microNewtonPerMilliNewton", R.MICRO_NEWTON_PER_MILLI_NEWTON, e),
            Triple("kilogramsPerTonne", R.KILOGRAMS_PER_TONNE, e),
            Triple("permilleWhole", R.PERMILLE_WHOLE, e),
            Triple("metresPerKilometre", R.METRES_PER_KILOMETRE, e),
            Triple("secondsPerHour", R.SECONDS_PER_HOUR, e),
            Triple("adhesionDryPermille", R.ADHESION_DRY_PERMILLE, e),
            Triple("davisAMilliNewtonPerTonne", R.DAVIS_A_MILLI_NEWTON_PER_TONNE, g),
            Triple("davisBMilliNewtonPerTonnePerKmh", R.DAVIS_B_MILLI_NEWTON_PER_TONNE_PER_KMH, g),
            Triple("davisCMilliNewtonPerTonnePerKmhSquared", R.DAVIS_C_MILLI_NEWTON_PER_TONNE_PER_KMH_SQUARED, g),
            Triple("curveFactorNarrow762", R.CURVE_FACTOR_NARROW_762, g),
            Triple("curveFactorCape1067", R.CURVE_FACTOR_CAPE_1067, g),
            Triple("curveFactorStandard1435", R.CURVE_FACTOR_STANDARD_1435, g),
            Triple("curveFactorBroad1524", R.CURVE_FACTOR_BROAD_1524, g),
            Triple("adhesionTyphoonRainPermille", R.ADHESION_TYPHOON_RAIN_PERMILLE, g),
            Triple("adhesionArcticSnowIcePermille", R.ADHESION_ARCTIC_SNOW_ICE_PERMILLE, g),
            Triple("maxPushShuntSpeedKmh", R.MAX_PUSH_SHUNT_SPEED_KMH, g),
            Triple("maxYardEntrySpeedKmh", R.MAX_YARD_ENTRY_SPEED_KMH, g),
            Triple("crossingOccupancyLimitSeconds", R.CROSSING_OCCUPANCY_LIMIT_SECONDS, g),
            Triple("bufferMarginHazardousM", R.BUFFER_MARGIN_HAZARDOUS_M, g),
            Triple("bufferMarginBulkM", R.BUFFER_MARGIN_BULK_M, g),
            Triple("bufferMarginContainerM", R.BUFFER_MARGIN_CONTAINER_M, g),
            Triple("helperAttachSeconds", R.HELPER_ATTACH_SECONDS, g),
            Triple("helperDetachSeconds", R.HELPER_DETACH_SECONDS, g),
            Triple("splitPartExtraSeconds", R.SPLIT_PART_EXTRA_SECONDS, g),
            Triple("sidingSpotSeconds", R.SIDING_SPOT_SECONDS, g),
            Triple("crossingCutExtraSeconds", R.CROSSING_CUT_EXTRA_SECONDS, g),
            Triple("gradeCeilingPermille", R.GRADE_CEILING_PERMILLE, g),
            Triple("curveRadiusFloorM", R.CURVE_RADIUS_FLOOR_M, g),
            Triple("tractiveEffortCeilingKN", R.TRACTIVE_EFFORT_CEILING_KN, g),
            Triple("wagonCountCeiling", R.WAGON_COUNT_CEILING, g),
            Triple("speedCeilingKmh", R.SPEED_CEILING_KMH, g),
        )
        assertEquals(R.constants.size, pinned.size)
        for ((id, value, source) in pinned) {
            assertEquals(id, value, byId[id]?.value)
            assertEquals(id, source, byId[id]?.source)
        }
        assertEquals(25L, R.MAX_PUSH_SHUNT_SPEED_KMH)
        assertEquals(15L, R.MAX_YARD_ENTRY_SPEED_KMH)
        assertEquals(850L, R.ADHESION_TYPHOON_RAIN_PERMILLE)
    }

    @Test
    fun tablesAreConsistent() {
        for (table in listOf(R.locomotives.map { it.id }, R.wagons.map { it.id }, R.corridors.map { it.id }, R.sidings.map { it.id })) {
            assertEquals(table.size, table.toSet().size)
        }
        assertEquals(10, R.locomotives.size)
        assertEquals(6, R.wagons.size)
        assertEquals(10, R.corridors.size)
        assertEquals(10, R.sidings.size)
        for (corridor in R.corridors) {
            corridor.helperLocomotiveId?.let { helperId ->
                assertEquals(corridor.id, corridor.gauge, R.locomotives.firstOrNull { it.id == helperId }?.gauge)
            }
            assertEquals(g, corridor.source)
        }
        val all = R.locomotives.map { it.source } + R.wagons.map { it.source } + R.sidings.map { it.source }
        assertTrue(all.all { it == g })
        assertEquals(FreightTonnageRegion.values().toSet(), R.corridors.map { it.region }.toSet())
    }

    @Test
    fun twelveScenariosSixteenCasesEachUsedOnce() {
        assertEquals(12, R.standardScenarios.size)
        assertEquals(16, R.standardAuditCases.size)
        val caseIds = R.standardAuditCases.map { it.id }
        assertEquals(16, caseIds.toSet().size)
        assertEquals(caseIds, R.standardScenarios.flatMap { it.caseIds })
        assertEquals(FreightTonnageRegion.values().toSet(), R.standardScenarios.map { it.region }.toSet())
        for (scenario in R.standardScenarios) {
            for (id in scenario.caseIds) {
                val item = R.standardAuditCases.first { it.id == id }
                assertEquals(scenario.id, item.scenarioId)
                assertEquals(id, scenario.region, corridor(item.request.corridorId).region)
                assertTrue(id, item.expectedLine.startsWith("$id "))
            }
        }
    }

    @Test
    fun everyVerdictIsCovered() {
        val results = R.standardAuditCases.map { Engine.evaluate(it.request) }
        assertEquals(FreightTonnageVerdict.values().toSet(), results.map { it.verdict }.toSet())
        assertEquals(
            RailFreightShuntingVerdict.values().toSet() - RailFreightShuntingVerdict.SIDING_AXLE_LOAD_EXCEEDED,
            results.map { it.shunting }.toSet(),
        )
        assertEquals(FreightTonnageWeather.values().toSet(), results.map { it.weather }.toSet())
    }

    @Test
    fun pendingAssumptionsCoverBothLevelsAndTheDecision() {
        val decision = StringsAndWiringTestSources.repositoryFile("docs/decisions/1562.md").readText()
        assertEquals(FreightTonnageSourceLevel.values().toSet(), R.pendingAssumptions.map { it.source }.toSet())
        assertEquals(R.pendingAssumptions.size, R.pendingAssumptions.map { it.id }.toSet().size)
        for (item in R.pendingAssumptions) {
            assertTrue(item.id, decision.contains("`${item.id}`"))
        }
    }

    // MARK: - Exact arithmetic

    @Test
    fun totalMassIsLocomotivePlusTrailing() {
        for (corridor in R.corridors) {
            val grade = Engine.equivalentGradePermille(corridor)
            for (loco in R.locomotives) {
                val train = Engine.maxTrainTons(loco.tractiveEffortKN, grade, corridor.rulingSpeedKmh)
                val rated = Engine.ratedTrailingTons(loco, grade, corridor.rulingSpeedKmh)
                assertEquals(maxOf(0L, train - loco.massTons), rated)
            }
        }
    }

    @Test
    fun gravityTermIsExactPerPermille() {
        for (speed in listOf(10L, 40L, 80L)) {
            for (grade in 0L until R.GRADE_CEILING_PERMILLE) {
                val step = Engine.resistanceMicroNewtonPerTonne(grade + 1, speed) - Engine.resistanceMicroNewtonPerTonne(grade, speed)
                assertEquals(9_806_650L, step)
            }
        }
        assertEquals(12_000L + 4000 + 3200, Engine.basicResistanceMilliNewtonPerTonne(40))
    }

    @Test
    fun equivalentGradeFallsAsCurvesOpenOut() {
        for (gauge in FreightTonnageGauge.values()) {
            var previous = Long.MAX_VALUE
            for (radius in R.CURVE_RADIUS_FLOOR_M..2000L) {
                val value = Engine.curveEquivalentPermille(gauge, radius)
                assertTrue("$gauge $radius", value <= previous)
                assertTrue(value * radius >= Engine.curveFactor(gauge))
                previous = value
            }
        }
        assertEquals(2L, Engine.curveEquivalentPermille(FreightTonnageGauge.CAPE_1067, 400))
        assertEquals(3L, Engine.curveEquivalentPermille(FreightTonnageGauge.CAPE_1067, 300))
        assertEquals(15L, Engine.curveEquivalentPermille(FreightTonnageGauge.NARROW_762, 40))
        try {
            Engine.curveEquivalentPermille(FreightTonnageGauge.CAPE_1067, R.CURVE_RADIUS_FLOOR_M - 1)
            fail("a radius below the floor is refused")
        } catch (refused: RailFreightShuntingException) {
            assertEquals(RailFreightShuntingError.InvalidCorridor("radius 29 below floor"), refused.error)
        }
    }

    @Test
    fun ratingFallsAsTheGradeSteepens() {
        val loco = locomotive("traE500")
        var previous = Long.MAX_VALUE
        for (grade in 0L..R.GRADE_CEILING_PERMILLE) {
            val rated = Engine.ratedTrailingTons(loco, grade, 40)
            assertTrue(rated <= previous)
            previous = rated
        }
        val flat = Engine.ratedTrailingTons(loco, 5, 40)
        val hill = Engine.ratedTrailingTons(loco, 15, 40)
        val mountain = Engine.ratedTrailingTons(loco, 25, 40)
        assertTrue(flat > hill)
        assertTrue(hill > mountain)
    }

    @Test
    fun helperOfTheSameClassMakesExactlyTwice() {
        for (id in listOf("ft-02-northlink-e500-helper", "ft-07-alishan-62-permille-helper", "ft-10-rovaniemi-sr3-double-timber", "ft-15-senohachi-ef210-banker")) {
            val item = R.standardAuditCases.first { it.id == id }
            val result = Engine.evaluate(item.request)
            assertEquals(id, FreightTonnageVerdict.REQUIRE_BANKING_HELPER, result.verdict)
            assertEquals(id, 2 * result.effectiveSingleTons, result.combinedTons)
            assertTrue(id, result.trailingTons > result.effectiveSingleTons)
            assertTrue(id, result.trailingTons <= result.combinedTons)
        }
        val mixed = Engine.evaluate(request())
        val helper = Engine.ratedTrailingTons(locomotive("traE500"), 12, 40)
        assertEquals(mixed.effectiveSingleTons + helper, mixed.combinedTons)
    }

    // MARK: - Adhesion

    @Test
    fun adhesionFloorsAndNeverRaises() {
        assertEquals(1656L, Engine.adhesionAdjusted(1949, 850))
        assertEquals(1645L, Engine.adhesionAdjusted(2057, 800))
        for (tons in listOf(0L, 1L, 63L, 999L, 1949L, 4190L)) {
            assertEquals(tons, Engine.adhesionAdjusted(tons, R.ADHESION_DRY_PERMILLE))
            for (weather in FreightTonnageWeather.values()) {
                val reduced = Engine.adhesionAdjusted(tons, Engine.adhesionPermille(weather))
                assertTrue(reduced <= tons)
                assertTrue(reduced * 1000 <= tons * Engine.adhesionPermille(weather))
            }
        }
    }

    @Test
    fun rainBoundaryTriggersTheHelper() {
        // Dry: 31 wagons (1922 t) within 1949 t, 32 (1984 t) needs the helper.
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, Engine.evaluate(request(count = 31)).verdict)
        assertEquals(FreightTonnageVerdict.REQUIRE_BANKING_HELPER, Engine.evaluate(request(count = 32)).verdict)
        // Typhoon rain: 1656 t; 26 wagons (1612 t) within, 27 (1674 t) needs the helper.
        val rain = FreightTonnageWeather.TYPHOON_RAIN
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, Engine.evaluate(request(count = 26, weather = rain)).verdict)
        val wet = Engine.evaluate(request(count = 27, weather = rain))
        assertEquals(FreightTonnageVerdict.REQUIRE_BANKING_HELPER, wet.verdict)
        assertEquals("traE500", wet.helperLocomotiveId)
        assertEquals(R.HELPER_ATTACH_SECONDS + R.HELPER_DETACH_SECONDS + R.SIDING_SPOT_SECONDS, wet.shuntingWorkSeconds)
    }

    @Test
    fun snowAndIceSplitIntoBalancedParts() {
        val dry = Engine.evaluate(request("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", 40, 66, siding = "fiRovaniemiTimberYard"))
        assertEquals(FreightTonnageVerdict.REQUIRE_BANKING_HELPER, dry.verdict)
        val ice = Engine.evaluate(
            request("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", 40, 66, FreightTonnageWeather.ARCTIC_SNOW_ICE, "fiRovaniemiTimberYard"),
        )
        assertEquals(FreightTonnageVerdict.SPLIT_CONSIST_REQUIRED, ice.verdict)
        assertEquals(2L, ice.parts)
        assertEquals(19L + 20 * 20, ice.consistLengthM)
        assertEquals(420L + 300 + 1800 + 900, ice.shuntingWorkSeconds)
    }

    // MARK: - Axle load and refusal

    @Test
    fun axleLoadBoundaryIsInclusive() {
        // R100: 60 t on 4 axles is exactly 15 t, allowed; a 62 t wagon is 15.5 t, refused.
        assertTrue(Engine.axleWithinLimit(60, 4, 15_000))
        assertFalse(Engine.axleWithinLimit(61, 4, 15_000))
        val heavy = Engine.evaluate(request(corridor = "twLegacyBranch", lead = "traR100", count = 10, siding = "twLegacyBranchYard", push = 15, entry = 10))
        assertEquals(FreightTonnageAxleCheck.WAGON, heavy.axleCheck)
        assertEquals(FreightTonnageVerdict.AXLE_LOAD_EXCEEDED, heavy.verdict)
        assertEquals(RailFreightShuntingVerdict.NOT_REACHED, heavy.shunting)
        val light = Engine.evaluate(request(corridor = "twLegacyBranch", lead = "traR100", count = 10, payload = 38, siding = "twLegacyBranchYard", push = 15, entry = 10))
        assertEquals(FreightTonnageAxleCheck.OK, light.axleCheck)
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, light.verdict)
        assertEquals(RailFreightShuntingVerdict.CLEAR, light.shunting)
        val lead = Engine.evaluate(request(corridor = "twLegacyBranch", lead = "traR200", count = 10, payload = 38, siding = "twLegacyBranchYard", push = 15, entry = 10))
        assertEquals(FreightTonnageAxleCheck.LEAD, lead.axleCheck)
    }

    @Test
    fun flatSingleOverRatingIsRefused() {
        val result = Engine.evaluate(request(corridor = "twWestFlat", lead = "traR100", count = 30, siding = "twWestFlatYard", push = 15, entry = 10))
        assertEquals(FreightTonnageVerdict.OVER_RATING_REJECTED, result.verdict)
        assertEquals(0L, result.parts)
        assertEquals(0L, result.shuntingWorkSeconds)
        assertEquals(
            FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING,
            Engine.evaluate(request(corridor = "twWestFlat", lead = "traR100", count = 27, siding = "twWestFlatYard", push = 15, entry = 10)).verdict,
        )
    }

    @Test
    fun splitRefusedWhenOneWagonOutweighsTheRating() {
        val weak = FreightTonnageLocomotive("weak", FreightTonnageRegion.TAIWAN, FreightTonnageGauge.CAPE_1067, "weak", 40, 4, 12, 12, g)
        val yard = FreightTonnageCorridor("yardOnly", FreightTonnageRegion.TAIWAN, FreightTonnageGauge.CAPE_1067, "yard", 20, 400, 30, 18_000, null, true, g)
        val custom = catalog(locomotives = R.locomotives + weak, corridors = R.corridors + yard)
        val result = Engine.evaluate(request(corridor = "yardOnly", lead = "weak", count = 3), custom)
        assertTrue(result.effectiveSingleTons < 62)
        assertEquals(FreightTonnageVerdict.OVER_RATING_REJECTED, result.verdict)
    }

    // MARK: - The siding gate

    @Test
    fun sidingLengthAndBufferBoundaries() {
        val fits = Engine.evaluate(request("jpTokaidoFreight", "jrfEF210", "jpKoki", 26, 21, siding = "jpNagoyaFreightTerminal", push = 15, entry = 10))
        assertEquals(538L, fits.consistLengthM)
        assertEquals(RailFreightShuntingVerdict.CLEAR, fits.shunting)
        val longer = Engine.evaluate(request("jpTokaidoFreight", "jrfEF210", "jpKoki", 27, 21, siding = "jpNagoyaFreightTerminal", push = 15, entry = 10))
        assertEquals(RailFreightShuntingVerdict.CONSIST_TOO_LONG_FOR_SIDING, longer.shunting)
        val ore = Engine.evaluate(request("fiRovaniemiOre", "vrSr2", "fiOreHopper", 20, 75, siding = "fiOreLoadingSiding", push = 15, entry = 10))
        assertTrue(ore.consistLengthM <= 300)
        assertEquals(RailFreightShuntingVerdict.BUFFER_STOP_MARGIN_SHORT, ore.shunting)
        val shorter = Engine.evaluate(request("fiRovaniemiOre", "vrSr2", "fiOreHopper", 19, 75, siding = "fiOreLoadingSiding", push = 15, entry = 10))
        assertEquals(RailFreightShuntingVerdict.CLEAR, shorter.shunting)
        assertEquals(20L, Engine.bufferMarginM(FreightTonnageCargoClass.HAZARDOUS))
        assertEquals(0L, Engine.bufferMarginM(FreightTonnageCargoClass.CONTAINER))
    }

    @Test
    fun propellingAndYardEntrySpeedCaps() {
        fun shunt(push: Long, entry: Long) =
            Engine.evaluate(request(corridor = "twSuaoPortBranch", count = 24, siding = "twSuaoPortQuay", push = push, entry = entry)).shunting
        assertEquals(RailFreightShuntingVerdict.CLEAR, shunt(25, 15))
        assertEquals(RailFreightShuntingVerdict.PUSH_SPEED_TOO_HIGH, shunt(26, 15))
        assertEquals(RailFreightShuntingVerdict.YARD_ENTRY_SPEED_TOO_HIGH, shunt(25, 16))
    }

    @Test
    fun levelCrossingClosureAndCuts() {
        assertEquals(0L, Engine.crossingOccupancySeconds(308, 0, 10))
        assertEquals(116L, Engine.crossingOccupancySeconds(308, 12, 10))
        val ten = Engine.evaluate(request(corridor = "twSuaoPortBranch", count = 24, siding = "twSuaoPortQuay", push = 10, entry = 10))
        assertEquals(RailFreightShuntingVerdict.CLEAR, ten.shunting)
        assertEquals(1L, ten.crossingCuts)
        val nine = Engine.evaluate(request(corridor = "twSuaoPortBranch", count = 24, siding = "twSuaoPortQuay", push = 9, entry = 9))
        assertEquals(128L, nine.crossingOccupancySeconds)
        assertEquals(RailFreightShuntingVerdict.CROSSING_CUT_REQUIRED, nine.shunting)
        assertEquals(2L, nine.crossingCuts)
        assertEquals(900L + 300, nine.shuntingWorkSeconds)
    }

    @Test
    fun sidingAxleLimitIsCheckedOnItsOwn() {
        val weakSiding = RailFreightShuntingSiding("lightQuay", FreightTonnageRegion.TAIWAN, FreightTonnageGauge.CAPE_1067, "light", 600, 15_000, 0, g)
        val custom = catalog(sidings = R.sidings + weakSiding)
        val result = Engine.evaluate(request(siding = "lightQuay"), custom)
        assertEquals(FreightTonnageVerdict.SINGLE_LOCO_WITHIN_RATING, result.verdict)
        assertEquals(RailFreightShuntingVerdict.SIDING_AXLE_LOAD_EXCEEDED, result.shunting)
        assertEquals(0L, result.shuntingWorkSeconds)
    }

    // MARK: - Refused inputs

    @Test
    fun invalidInputsAreRefused() {
        assertRefused(request(corridor = "nowhere"), RailFreightShuntingError.UnknownCorridor("nowhere"))
        assertRefused(request(lead = "ghost"), RailFreightShuntingError.UnknownLocomotive("ghost"))
        assertRefused(request(wagon = "ghost"), RailFreightShuntingError.UnknownWagon("ghost"))
        assertRefused(request(siding = "ghost"), RailFreightShuntingError.UnknownSiding("ghost"))
        assertRefused(request(corridor = "twAlishanMaterials"), RailFreightShuntingError.GaugeMismatch("twAlishanMaterials"))
        assertRefused(request(siding = "jpNagoyaFreightTerminal"), RailFreightShuntingError.RegionMismatch("jpNagoyaFreightTerminal"))
        assertRefused(request(count = 0), RailFreightShuntingError.InvalidRequest("wagonCount 0"))
        assertRefused(request(count = R.WAGON_COUNT_CEILING + 1), RailFreightShuntingError.InvalidRequest("wagonCount 121"))
        assertRefused(request(payload = 41), RailFreightShuntingError.InvalidRequest("payload 41"))
        assertRefused(request(payload = -1), RailFreightShuntingError.InvalidRequest("payload -1"))
        assertRefused(request(push = 0), RailFreightShuntingError.InvalidRequest("speed"))
        assertRefused(request(entry = R.SPEED_CEILING_KMH + 1), RailFreightShuntingError.InvalidRequest("speed"))

        val tw = FreightTonnageRegion.TAIWAN
        val cape = FreightTonnageGauge.CAPE_1067
        val base = corridor("twNorthLinkHeping")
        val steep = FreightTonnageCorridor("steep", tw, cape, "steep", R.GRADE_CEILING_PERMILLE + 1, 400, 30, 18_000, null, false, g)
        val tight = FreightTonnageCorridor("tight", tw, cape, "tight", 10, R.CURVE_RADIUS_FLOOR_M - 1, 30, 18_000, null, false, g)
        val orphan = FreightTonnageCorridor("orphan", tw, cape, "orphan", 10, 400, 30, 18_000, "missing", false, g)
        val custom = catalog(corridors = listOf(base, steep, tight, orphan))
        assertRefused(request(corridor = "steep"), RailFreightShuntingError.InvalidCorridor("steep"), custom)
        assertRefused(request(corridor = "tight"), RailFreightShuntingError.InvalidCorridor("radius 29 below floor"), custom)
        assertRefused(request(corridor = "orphan"), RailFreightShuntingError.UnknownLocomotive("missing"), custom)

        val strong = FreightTonnageLocomotive("strong", tw, cape, "strong", 90, 6, R.TRACTIVE_EFFORT_CEILING_KN + 1, 20, g)
        assertRefused(request(lead = "strong"), RailFreightShuntingError.InvalidLocomotive("strong"), catalog(locomotives = R.locomotives + strong))
        // Swift's description of an error, as the audit writes it.
        assertEquals("unknownCorridor(\"nowhere\")", RailFreightShuntingError.UnknownCorridor("nowhere").toString())
    }

    // MARK: - The 16 reference cases

    @Test
    fun referenceCasesMatchTheRegistry() {
        assertEquals(Engine.expectedReferenceLines(), Engine.referenceLines())
        assertEquals(16, Engine.referenceLines().size)
        val outcomes = Engine.auditStandardCases()
        assertEquals(16, outcomes.size)
        assertTrue(outcomes.filter { !it.passed }.joinToString("\n") { it.actual }, outcomes.all { it.passed })
    }

    @Test
    fun referenceCasesMatchTheDecisionTextVerbatim() {
        val decision = StringsAndWiringTestSources.repositoryFile("docs/decisions/1562.md").readText()
        assertTrue(decision.startsWith("### 1562. "))
        val block = decision.split("```text\n").drop(1).first().split("```").first()
        assertEquals(Engine.referenceLines(), block.split("\n").filter { it.isNotEmpty() })
    }

    // MARK: - Sources and values

    @Test
    fun sourcesUseIntegersOnlyAndNoPlatform() {
        for (path in listOf("RailFreightTonnageShuntingEngine.kt", "FreightTonnageShuntingAdvisor.kt")) {
            val text = StringsAndWiringTestSources.source(path)
            val imports = text.lines().filter { it.startsWith("import ") }
            assertTrue(path, imports.all { it.startsWith("import io.github.a91453.railwaygame.") })
            for (word in listOf("Double", "Float", "random", "Random", "System.currentTimeMillis", "android.")) {
                assertFalse("$path $word", text.contains(word))
            }
        }
    }

    @Test
    fun deterministicAndValueEqual() {
        assertEquals(Engine.referenceLines(), Engine.referenceLines())
        assertEquals(16, R.standardAuditCases.toSet().size)
        assertEquals(FreightTonnageCatalog.standard, FreightTonnageCatalog(R.locomotives.toList(), R.wagons.toList(), R.corridors.toList(), R.sidings.toList()))
        val result = Engine.evaluate(request())
        assertEquals(result, result.copy())
        assertEquals(result, Engine.evaluate(request()))
        assertEquals(result.hashCode(), Engine.evaluate(request()).hashCode())
    }
}
