package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2096: iOS decision 1544's [HkFiExtremeOpsSpec] and
 * [HkFiExtremeOpsEngine]: the registry, Hong Kong's tropical cyclone signals
 * with open-air withdrawal, the black rainstorm floodgate interlock,
 * Finland's point heaters and snowplow guard, the sensor guard, and the
 * sixteen worked cases against the registry and decision 1544, word for word.
 *
 * Part 1 mirrors every test of
 * `Tests/GamePresentationStandaloneTests/HkFiExtremeOpsTests.swift` with the
 * same numbers. Part 2 reads the Swift sources and holds every constant,
 * enum, assumption, scenario and worked case to them.
 */
class HkFiExtremeOpsEngineTest {
    private val spec = HkFiExtremeOpsSpec
    private val engine = HkFiExtremeOpsEngine

    private val tunnel = HkFiSegmentExposure.UNDERGROUND_TUNNEL
    private val harbour = HkFiSegmentExposure.CROSS_HARBOUR_TUNNEL
    private val grade = HkFiSegmentExposure.AT_GRADE
    private val viaduct = HkFiSegmentExposure.ELEVATED_VIADUCT
    private val bridge = HkFiSegmentExposure.SEA_CROSSING_BRIDGE

    @Suppress("LongParameterList")
    private fun hk(
        exposure: HkFiSegmentExposure = grade,
        signal: Int = 0,
        rain: Int = 0,
        lowLying: Boolean = false,
        water: Int = 0,
        temp: Int = 26,
        snow: Int = 0,
        speed: Int = 120,
        underground: Int = 4_000,
        openAir: Int = 36_000,
    ): HkFiExtremeDecisionResult = engine.evaluate(
        HkFiExtremeOpsInput(
            region = HkFiExtremeRegion.HONG_KONG, exposure = exposure, signalCode = signal, rainfallMmPerHour = rain,
            lowLyingStation = lowLying, stationWaterDepthMm = water, tempC = temp, snowDepthCm = snow,
            snowCleared = true, pointHeaterOperational = true, divergingRouteRequested = false,
            lineSpeedKmh = speed, undergroundLengthM = underground, openAirLengthM = openAir,
        ),
    )

    @Suppress("LongParameterList")
    private fun fi(
        exposure: HkFiSegmentExposure = grade,
        temp: Int = -10,
        snow: Int = 0,
        cleared: Boolean = false,
        heater: Boolean = true,
        diverging: Boolean = false,
        signal: Int = 0,
        speed: Int = 160,
    ): HkFiExtremeDecisionResult = engine.evaluate(
        HkFiExtremeOpsInput(
            region = HkFiExtremeRegion.FINLAND, exposure = exposure, signalCode = signal, rainfallMmPerHour = 0,
            lowLyingStation = false, stationWaterDepthMm = 0, tempC = temp, snowDepthCm = snow,
            snowCleared = cleared, pointHeaterOperational = heater, divergingRouteRequested = diverging,
            lineSpeedKmh = speed, undergroundLengthM = 0, openAirLengthM = 200_000,
        ),
    )

    private fun numbered(prefix: String, count: Int) = (1..count).map { prefix + (if (it < 10) "0" else "") + it }

    // region Part 1: iOS's own tests

    @Test
    fun registryHoldsTogether() {
        assertEquals(emptyList<String>(), spec.problems())
        assertEquals(12, spec.standardScenarios.size)
        assertEquals(16, spec.standardAuditCases.size)
        assertEquals(numbered("S", 12), spec.standardScenarios.map { it.id })
        assertEquals(numbered("C", 16), spec.standardAuditCases.map { it.id })
        assertEquals(HkFiExtremeRegion.entries.toSet(), spec.standardScenarios.map { it.region }.toSet())
        assertEquals(HkFiExtremeRule.entries.toSet(), spec.standardScenarios.map { it.rule }.toSet())
        assertEquals(spec.standardAuditCases.map { it.id }.toSet(), spec.standardScenarios.flatMap { it.caseIDs }.toSet())
        assertEquals(listOf(0, 1, 3, 8, 9, 10), spec.validSignalCodes)
    }

    @Test
    fun constantsAndPendingAssumptions() {
        val names = spec.constants.map { it.name }
        assertEquals(26, names.size)
        assertEquals(names.size, names.toSet().size)
        assertEquals(
            setOf("permilleScale", "normalHeadwayMultiplierPermille"),
            spec.constants.filter { it.provenance == HkFiExtremeProvenance.EXACT_MATH }.map { it.name }.toSet(),
        )
        assertEquals(24, spec.pendingConstants.size)
        assertEquals((1..9).map { "A0$it" }, spec.pendingAssumptions.map { it.id })
        assertEquals(
            listOf("A01", "A02"),
            spec.pendingAssumptions.filter { it.provenance == HkFiExtremeProvenance.EXACT_MATH }.map { it.id },
        )
        val byID = spec.pendingAssumptions.associateBy { it.id }
        // The tunnel / open-air capacity ratio is exact arithmetic; the
        // withdrawal, floodgate and -25 °C freeze limit are game defaults.
        assertTrue(byID.getValue("A01").titleZh.contains("隧道／露天比例運能"))
        assertEquals(HkFiExtremeProvenance.GAME_DEFAULT, byID.getValue("A04").provenance)
        assertEquals(HkFiExtremeProvenance.GAME_DEFAULT, byID.getValue("A05").provenance)
        assertEquals(HkFiExtremeProvenance.GAME_DEFAULT, byID.getValue("A07").provenance)
        assertTrue("pointFreezeLimitTempC" in byID.getValue("A07").constantNames)
        val pendingNames = spec.pendingAssumptions.filter { it.provenance == HkFiExtremeProvenance.GAME_DEFAULT }
            .flatMap { it.constantNames }.toSet()
        assertEquals(spec.pendingConstants.map { it.name }.toSet(), pendingNames)
        assertEquals(-25, HkFiExtremeOpsSpec.POINT_FREEZE_LIMIT_TEMP_C)
        assertEquals(-15, HkFiExtremeOpsSpec.POINT_LOCK_TEMP_C)
        assertEquals(70, HkFiExtremeOpsSpec.BLACK_RAINSTORM_MM_PER_HOUR)
        assertEquals(25, HkFiExtremeOpsSpec.SNOW_SAFETY_LIMIT_CM)
        assertEquals(30, HkFiExtremeOpsSpec.SNOW_UNCLEARED_SPEED_CAP_KMH)
        assertEquals(40, HkFiExtremeOpsSpec.LOW_LYING_TUNNEL_SPEED_CAP_KMH)
    }

    @Test
    fun workedCasesMatchTheirLines() {
        assertEquals(emptyList<String>(), engine.auditStandardCases())
        for (item in spec.standardAuditCases) {
            assertEquals(item.expectedLine, engine.line(item))
            assertEquals(item.input.region, spec.standardScenarios.first { it.id == item.scenarioID }.region)
        }
    }

    @Test
    fun decisionListsTheSameSixteenLines() {
        val text = repository("docs/decisions/1544.md")
        assertTrue(
            text.startsWith(
                "### 1544. 香港八號風球退避縮段運行與芬蘭嚴寒轉轍器加熱／除雪降級運轉契約（HK-FI-EXTREME-OPS-SPEC）",
            ),
        )
        val lines = text.split("\n").filter { line ->
            line.length > 4 && line.startsWith("C") && line.drop(1).take(2).all { it.isDigit() } &&
                line.drop(3).startsWith(" status=")
        }
        assertEquals(spec.standardAuditCases.map { it.expectedLine }, lines)
        assertTrue(text.contains("舊版功能與外部專案查核"))
        for (scenario in spec.standardScenarios) assertTrue(scenario.id, text.contains("| ${scenario.id} |"))
        for (constant in spec.pendingConstants) assertTrue(constant.name, text.contains("`${constant.name}`"))
    }

    @Test
    fun t9WithdrawsOpenAirButKeepsPureUnderground() {
        for (exposure in listOf(grade, viaduct, bridge)) {
            val result = hk(exposure, signal = 9)
            assertEquals(exposure.rawValue, HkFiExtremeStatusCode.SHELTER_WITHDRAWAL, result.statusCode)
            assertEquals(HkFiServiceScope.WITHDRAW_TO_SHELTER, result.serviceScope)
            assertEquals(0, result.headwayMultiplierPermille)
            assertEquals(HkFiExtremeOpsSpec.SHELTER_RUN_SPEED_CAP_KMH, result.maxAllowedSpeedKmh)
            assertEquals(
                listOf(HkFiExtremeFlag.OPEN_AIR_WITHDRAWAL, HkFiExtremeFlag.DISCHARGE_AT_CURRENT_STATION, HkFiExtremeFlag.PROCEED_TO_SHELTER),
                result.flags,
            )
        }
        for (exposure in listOf(tunnel, harbour)) {
            val result = hk(exposure, signal = 9)
            assertEquals(exposure.rawValue, HkFiExtremeStatusCode.UNDERGROUND_CORE_ONLY, result.statusCode)
            assertEquals(HkFiServiceScope.UNDERGROUND_SHUTTLE_ONLY, result.serviceScope)
            assertEquals(2_000, result.headwayMultiplierPermille)
            assertEquals(120, result.maxAllowedSpeedKmh)
            assertEquals(listOf(HkFiExtremeFlag.UNDERGROUND_CORE_RETAINED, HkFiExtremeFlag.SHORT_FORMATION_SHUTTLE), result.flags)
        }
        // Both sides of the same line keep the same retained capacity: the tunnel share over the T9 headway.
        assertEquals(100 * 1_000 / 2_000, hk(grade, signal = 9).retainedCapacityPermille)
        assertEquals(50, hk(tunnel, signal = 9).retainedCapacityPermille)
    }

    @Test
    fun t10IsSparserThanT9AndT8NeverWithdraws() {
        assertEquals(2_500, hk(tunnel, signal = 10).headwayMultiplierPermille)
        assertEquals(400, hk(tunnel, signal = 10, underground = 16_000, openAir = 0).retainedCapacityPermille)
        val t8 = hk(grade, signal = 8)
        assertEquals(HkFiExtremeStatusCode.REDUCED_SERVICE, t8.statusCode)
        assertEquals(60, t8.maxAllowedSpeedKmh)
        assertEquals(1_500, t8.headwayMultiplierPermille)
        assertEquals(40, hk(bridge, signal = 8).maxAllowedSpeedKmh)
        assertEquals(120, hk(tunnel, signal = 8).maxAllowedSpeedKmh)
        assertEquals(50, hk(grade, signal = 8, speed = 50).maxAllowedSpeedKmh)
        val t3 = hk(viaduct, signal = 3)
        assertEquals(HkFiExtremeStatusCode.NORMAL, t3.statusCode)
        assertEquals(listOf(HkFiExtremeFlag.T3_STANDBY), t3.flags)
        assertEquals(emptyList<HkFiExtremeFlag>(), hk(signal = 1).flags)
    }

    @Test
    fun undergroundShareIsExactArithmetic() {
        assertEquals(254, hk(underground = 9_000, openAir = 26_300).undergroundSharePermille)
        assertEquals(333, hk(underground = 1, openAir = 2).undergroundSharePermille)
        assertEquals(0, hk(underground = 0, openAir = 5).undergroundSharePermille)
        assertEquals(0, hk(tunnel, signal = 9, underground = 0, openAir = 5).retainedCapacityPermille)
    }

    @Test
    fun blackRainstormFloodgateAndTunnelSpeed() {
        val black = hk(harbour, rain = 70, lowLying = true, water = 50, speed = 80)
        assertEquals(HkFiExtremeStatusCode.REDUCED_SERVICE, black.statusCode)
        assertEquals(40, black.maxAllowedSpeedKmh)
        assertEquals(1_250, black.headwayMultiplierPermille)
        assertEquals(
            listOf(HkFiExtremeFlag.BLACK_RAINSTORM, HkFiExtremeFlag.FLOODGATE_CLOSURE_ADVISED, HkFiExtremeFlag.LOW_LYING_TUNNEL_SPEED_CAP),
            black.flags,
        )
        // Boundaries: 69 mm/h is not black; 49 mm of water closes no gate.
        assertEquals(HkFiExtremeStatusCode.NORMAL, hk(harbour, rain = 69, lowLying = true, water = 80, speed = 80).statusCode)
        assertEquals(
            listOf(HkFiExtremeFlag.BLACK_RAINSTORM, HkFiExtremeFlag.LOW_LYING_TUNNEL_SPEED_CAP),
            hk(harbour, rain = 90, lowLying = true, water = 49, speed = 80).flags,
        )
        // A station that is not low-lying closes no gate however deep the water.
        assertEquals(listOf(HkFiExtremeFlag.BLACK_RAINSTORM), hk(grade, rain = 90, lowLying = false, water = 300).flags)
        // An ordinary tunnel under a high station keeps its speed; under a low station it slows.
        assertEquals(80, hk(tunnel, rain = 90, speed = 80).maxAllowedSpeedKmh)
        assertEquals(40, hk(tunnel, rain = 90, lowLying = true, speed = 80).maxAllowedSpeedKmh)
        assertEquals(60, hk(viaduct, rain = 90).maxAllowedSpeedKmh)
    }

    @Test
    fun blackRainstormStacksWithSignals() {
        val both = hk(viaduct, signal = 8, rain = 72, lowLying = true, water = 49, speed = 100)
        assertEquals(60, both.maxAllowedSpeedKmh)
        assertEquals(1_500, both.headwayMultiplierPermille)
        assertEquals(listOf(HkFiExtremeFlag.T8_REDUCED_SERVICE, HkFiExtremeFlag.BLACK_RAINSTORM), both.flags)
        val withdrawal = hk(grade, signal = 10, rain = 90, lowLying = true, water = 60)
        assertEquals(HkFiExtremeStatusCode.SHELTER_WITHDRAWAL, withdrawal.statusCode)
        assertEquals(40, withdrawal.maxAllowedSpeedKmh)
        assertTrue(HkFiExtremeFlag.FLOODGATE_CLOSURE_ADVISED in withdrawal.flags)
        assertFalse(HkFiExtremeFlag.LOW_LYING_TUNNEL_SPEED_CAP in withdrawal.flags)
        val core = hk(harbour, signal = 9, rain = 90, speed = 120)
        assertEquals(HkFiExtremeStatusCode.UNDERGROUND_CORE_ONLY, core.statusCode)
        assertEquals(40, core.maxAllowedSpeedKmh)
        assertEquals(2_000, core.headwayMultiplierPermille)
    }

    @Test
    fun failedHeaterLocksPointsBelowMinus15() {
        val locked = fi(temp = -16, heater = false, diverging = true)
        assertEquals(HkFiServiceScope.MAIN_LINE_THROUGH_ONLY, locked.serviceScope)
        assertEquals(
            listOf(HkFiExtremeFlag.POINT_HEATER_FAILED, HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE, HkFiExtremeFlag.DIVERGING_ROUTE_REFUSED),
            locked.flags,
        )
        assertEquals(160, locked.maxAllowedSpeedKmh)
        val boundary = fi(temp = -15, heater = false, diverging = true)
        assertEquals(HkFiServiceScope.FULL_NETWORK, boundary.serviceScope)
        assertEquals(listOf(HkFiExtremeFlag.POINT_HEATER_FAILED), boundary.flags)
        assertEquals(HkFiExtremeStatusCode.WINTER_DEGRADED, boundary.statusCode)
        assertEquals(
            listOf(HkFiExtremeFlag.POINT_HEATER_FAILED, HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE),
            fi(temp = -16, heater = false, diverging = false).flags,
        )
        assertEquals(listOf(HkFiExtremeFlag.EXTREME_COLD), fi(temp = -28, heater = true, diverging = true).flags)
    }

    @Test
    fun freezeLimitAndOverwhelmedHeaters() {
        assertFalse(HkFiExtremeFlag.POINTS_FROZEN_LIMIT in fi(temp = -24, heater = false).flags)
        val frozen = fi(temp = -25, heater = false)
        assertTrue(HkFiExtremeFlag.POINTS_FROZEN_LIMIT in frozen.flags)
        assertEquals(40, frozen.maxAllowedSpeedKmh)
        assertEquals(1_200, frozen.headwayMultiplierPermille)
        // A working heater gives way at -30 °C only under uncleared snow over the limit.
        assertFalse(HkFiExtremeFlag.HEATER_OVERWHELMED in fi(temp = -30, snow = 30, cleared = true).flags)
        assertFalse(HkFiExtremeFlag.HEATER_OVERWHELMED in fi(temp = -29, snow = 30).flags)
        val overwhelmed = fi(temp = -30, snow = 30)
        assertEquals(
            listOf(
                HkFiExtremeFlag.EXTREME_COLD, HkFiExtremeFlag.HEATER_OVERWHELMED, HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE,
                HkFiExtremeFlag.POINTS_FROZEN_LIMIT, HkFiExtremeFlag.SNOW_OVER_SAFETY_LIMIT, HkFiExtremeFlag.SNOWPLOW_LEADS,
            ),
            overwhelmed.flags,
        )
        assertEquals(30, overwhelmed.maxAllowedSpeedKmh)
        // Points in a tunnel stay warm and dry.
        val inTunnel = fi(tunnel, temp = -28, snow = 50, heater = false, diverging = true)
        assertEquals(listOf(HkFiExtremeFlag.EXTREME_COLD), inTunnel.flags)
        assertEquals(HkFiServiceScope.FULL_NETWORK, inTunnel.serviceScope)
    }

    @Test
    fun snowplowGuard() {
        assertEquals(emptyList<HkFiExtremeFlag>(), fi(snow = 25).flags)
        assertEquals(HkFiExtremeStatusCode.NORMAL, fi(snow = 25).statusCode)
        val plow = fi(snow = 26)
        assertEquals(30, plow.maxAllowedSpeedKmh)
        assertEquals(listOf(HkFiExtremeFlag.SNOW_OVER_SAFETY_LIMIT, HkFiExtremeFlag.SNOWPLOW_LEADS), plow.flags)
        assertEquals(HkFiExtremeStatusCode.WINTER_DEGRADED, fi(snow = 39).statusCode)
        val standby = fi(snow = 40)
        assertEquals(HkFiExtremeStatusCode.SNOW_STANDBY, standby.statusCode)
        assertEquals(0, standby.maxAllowedSpeedKmh)
        assertEquals(0, standby.headwayMultiplierPermille)
        assertEquals(0, standby.retainedCapacityPermille)
        assertEquals(emptyList<HkFiExtremeFlag>(), fi(snow = 60, cleared = true).flags)
        assertEquals(20, fi(snow = 26, speed = 20).maxAllowedSpeedKmh)
        assertEquals(listOf(HkFiExtremeFlag.EXTREME_COLD), fi(temp = -20).flags)
        assertEquals(emptyList<HkFiExtremeFlag>(), fi(temp = -19).flags)
    }

    @Test
    fun contradictoryReadingsAreRefused() {
        val cases = listOf(
            hk(signal = 2) to listOf(HkFiExtremeFlag.REJECT_INVALID_SIGNAL_CODE),
            hk(signal = 11) to listOf(HkFiExtremeFlag.REJECT_INVALID_SIGNAL_CODE),
            hk(rain = -1) to listOf(HkFiExtremeFlag.REJECT_NEGATIVE_READING),
            hk(temp = 51) to listOf(HkFiExtremeFlag.REJECT_TEMPERATURE_OUT_OF_RANGE),
            hk(temp = 5, snow = 1) to listOf(HkFiExtremeFlag.REJECT_SNOW_IN_HONG_KONG),
            fi(signal = 8) to listOf(HkFiExtremeFlag.REJECT_SIGNAL_OUTSIDE_HONG_KONG),
            fi(temp = 10, snow = 2) to listOf(HkFiExtremeFlag.REJECT_SNOW_ABOVE_MELT_POINT),
            fi(temp = -61) to listOf(HkFiExtremeFlag.REJECT_TEMPERATURE_OUT_OF_RANGE),
            hk(speed = 0) to listOf(HkFiExtremeFlag.REJECT_INVALID_LINE_SPEED),
            hk(speed = 351) to listOf(HkFiExtremeFlag.REJECT_INVALID_LINE_SPEED),
            hk(underground = 0, openAir = 0) to listOf(HkFiExtremeFlag.REJECT_EMPTY_LINE_LENGTH),
        )
        for ((result, reasons) in cases) {
            assertEquals(HkFiExtremeStatusCode.REJECTED_SENSOR_CONFLICT, result.statusCode)
            assertEquals(HkFiServiceScope.HELD_PENDING_VERIFICATION, result.serviceScope)
            assertEquals(0, result.maxAllowedSpeedKmh)
            assertEquals(0, result.headwayMultiplierPermille)
            assertEquals(0, result.retainedCapacityPermille)
            assertEquals(reasons, result.flags)
            assertTrue(result.flags.all { it.isRejection })
        }
        assertEquals(HkFiExtremeStatusCode.NORMAL, fi(temp = 9, snow = 2).statusCode)
        assertEquals(HkFiExtremeStatusCode.NORMAL, hk(speed = 350).statusCode)
    }

    @Test
    fun invariantsOverAGrid() {
        for (exposure in HkFiSegmentExposure.entries) {
            for (signal in spec.validSignalCodes) {
                for (rain in listOf(0, 69, 70, 150)) {
                    val result = hk(exposure, signal = signal, rain = rain, lowLying = true, water = 60, speed = 130)
                    assertTrue(result.maxAllowedSpeedKmh <= 130)
                    assertEquals(HkFiExtremeFlag.entries.filter { it in result.flags }, result.flags)
                    assertFalse(HkFiExtremeFlag.EXTREME_COLD in result.flags)
                    if (signal >= 9) {
                        val expected = if (exposure.isUnderground) {
                            HkFiExtremeStatusCode.UNDERGROUND_CORE_ONLY
                        } else {
                            HkFiExtremeStatusCode.SHELTER_WITHDRAWAL
                        }
                        assertEquals(expected, result.statusCode)
                    }
                }
            }
            for (temp in listOf(-31, -30, -25, -20, -16, -15, 0)) {
                for (snow in listOf(0, 25, 26, 40)) {
                    for (heater in listOf(false, true)) {
                        val result = fi(exposure, temp = temp, snow = snow, heater = heater, diverging = true)
                        assertTrue(result.maxAllowedSpeedKmh <= 160)
                        assertFalse(HkFiExtremeFlag.BLACK_RAINSTORM in result.flags)
                        if (HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE in result.flags) {
                            assertTrue(temp < HkFiExtremeOpsSpec.POINT_LOCK_TEMP_C)
                            assertTrue(HkFiExtremeFlag.DIVERGING_ROUTE_REFUSED in result.flags)
                        }
                        if (exposure.isUnderground) assertFalse(HkFiExtremeFlag.POINTS_LOCKED_MAIN_LINE in result.flags)
                    }
                }
            }
        }
    }

    @Test
    fun deterministicAndCodable() {
        // iOS round-trips the case and the result through JSON; Android keeps
        // no `Codable`, so a copy must equal its original and give the same answer.
        for (item in spec.standardAuditCases) {
            assertEquals(engine.evaluate(item.input), engine.evaluate(item.input))
            val copy = item.copy(input = item.input.copy())
            assertNotSame(item, copy)
            assertEquals(item, copy)
            assertEquals(item.hashCode(), copy.hashCode())
            val result = engine.evaluate(item.input)
            assertEquals(result, result.copy(flags = result.flags.toList()))
            assertEquals(engine.canonicalSummary(item.input), engine.canonicalSummary(result))
            assertEquals(engine.evaluate(copy.input), result)
        }
    }

    // endregion

    // region Part 2: held to the Swift sources

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val specSwift by lazy { repository("Sources/GamePresentation/HkFiExtremeOpsSpec.swift") }
    private val engineSwift by lazy { repository("Sources/GamePresentation/HkFiExtremeOpsEngine.swift") }
    private val iosTestsSwift by lazy { repository("Tests/GamePresentationStandaloneTests/HkFiExtremeOpsTests.swift") }

    private val string = """"((?:[^"\\]|\\.)*)""""

    private fun swiftInt(literal: String): Int = literal.replace("_", "").toInt()

    private fun quoted(list: String): List<String> = Regex(string).findAll(list).map { it.groupValues[1] }.toList()

    private fun swiftCases(enumName: String, source: String): List<String> {
        val block = Regex("""(?s)public enum $enumName: String,.*?\n}""").find(source)!!.value
        return Regex("""(?m)^\s+case (\w+)\s*$""").findAll(block).map { it.groupValues[1] }.toList()
    }

    @Test
    fun everyIosTestHasAnAndroidTwin() {
        val ios = Regex("""func test(\w+)\(""").findAll(iosTestsSwift).map { it.groupValues[1] }.toList()
        assertEquals(15, ios.size)
        val android = HkFiExtremeOpsEngineTest::class.java.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        for (name in ios) {
            val twin = name.replaceFirstChar { it.lowercase() }
            assertTrue("iOS test$name has no Android twin", twin in android)
        }
    }

    @Test
    fun everyEnumMatchesTheSwiftSourceInOrder() {
        assertEquals(swiftCases("HkFiExtremeRegion", specSwift), HkFiExtremeRegion.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiSegmentExposure", specSwift), HkFiSegmentExposure.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiExtremeProvenance", specSwift), HkFiExtremeProvenance.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiExtremeUnit", specSwift), HkFiExtremeUnit.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiExtremeRule", specSwift), HkFiExtremeRule.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiExtremeStatusCode", engineSwift), HkFiExtremeStatusCode.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiServiceScope", engineSwift), HkFiServiceScope.entries.map { it.rawValue })
        assertEquals(swiftCases("HkFiExtremeFlag", engineSwift), HkFiExtremeFlag.entries.map { it.rawValue })
        assertEquals(27, HkFiExtremeFlag.entries.size)
        assertEquals(8, HkFiExtremeFlag.entries.count { it.isRejection })
        assertTrue("self == .undergroundTunnel || self == .crossHarbourTunnel" in specSwift)
        assertEquals(
            listOf(tunnel, harbour),
            HkFiSegmentExposure.entries.filter { it.isUnderground },
        )
    }

    @Test
    fun everyConstantMatchesTheSwiftSource() {
        val values = Regex("""(?m)^\s+public static let (\w+) = (-?[\d_]+)\s*$""").findAll(specSwift)
            .associate { it.groupValues[1] to swiftInt(it.groupValues[2]) }
        assertEquals(26, values.size)
        assertEquals(values, spec.constants.associate { it.name to it.value })
        val entries = Regex("""\.init\(name: "(\w+)", value: (\w+), unit: \.(\w+), provenance: \.(\w+)\)""")
            .findAll(specSwift).map { match ->
                val (name, value, unit, provenance) = match.destructured
                assertEquals("the registry names its own constant", name, value)
                HkFiExtremeConstant(
                    name = name,
                    value = values.getValue(value),
                    unit = HkFiExtremeUnit.entries.single { it.rawValue == unit },
                    provenance = HkFiExtremeProvenance.entries.single { it.rawValue == provenance },
                )
            }.toList()
        assertEquals(entries, spec.constants)
        val signals = Regex("""validSignalCodes: \[Int] = \[([^\]]*)]""").find(specSwift)!!.groupValues[1]
        assertEquals(signals.split(",").map { it.trim().toInt() }, spec.validSignalCodes)
    }

    @Test
    fun everyAssumptionAndScenarioMatchesTheSwiftSource() {
        val assumptions = Regex(
            """\.init\(id: "(A\d+)", provenance: \.(\w+), titleZh: $string,\s*constantNames: \[([^\]]*)]\)""",
        ).findAll(specSwift).map { match ->
            HkFiPendingAssumption(
                id = match.groupValues[1],
                provenance = HkFiExtremeProvenance.entries.single { it.rawValue == match.groupValues[2] },
                titleZh = match.groupValues[3],
                constantNames = quoted(match.groupValues[4]),
            )
        }.toList()
        assertEquals(9, assumptions.size)
        assertEquals(assumptions, spec.pendingAssumptions)

        val scenarios = Regex(
            """\.init\(id: "(S\d+)", region: \.(\w+), rule: \.(\w+), titleZh: $string,\s*titleEn: $string, caseIDs: \[([^\]]*)]\)""",
        ).findAll(specSwift).map { match ->
            HkFiExtremeScenario(
                id = match.groupValues[1],
                region = HkFiExtremeRegion.entries.single { it.rawValue == match.groupValues[2] },
                rule = HkFiExtremeRule.entries.single { it.rawValue == match.groupValues[3] },
                titleZh = match.groupValues[4],
                titleEn = match.groupValues[5],
                caseIDs = quoted(match.groupValues[6]),
            )
        }.toList()
        assertEquals(12, scenarios.size)
        assertEquals(scenarios, spec.standardScenarios)
    }

    @Test
    fun everyWorkedCaseMatchesTheSwiftSource() {
        val cases = Regex(
            """id: "(C\d+)", scenarioID: "(S\d+)",\s*input: \.init\(([^)]*)\),\s*expectedLine: $string""",
        ).findAll(specSwift).map { match ->
            val args = Regex("""(\w+): ([^,]+)""").findAll(match.groupValues[3])
                .associate { it.groupValues[1] to it.groupValues[2].trim() }
            fun int(name: String) = swiftInt(args.getValue(name))
            fun bool(name: String) = args.getValue(name).toBooleanStrict()
            fun dot(name: String) = args.getValue(name).removePrefix(".")
            HkFiExtremeAuditCase(
                id = match.groupValues[1],
                scenarioID = match.groupValues[2],
                input = HkFiExtremeOpsInput(
                    region = HkFiExtremeRegion.entries.single { it.rawValue == dot("region") },
                    exposure = HkFiSegmentExposure.entries.single { it.rawValue == dot("exposure") },
                    signalCode = int("signalCode"),
                    rainfallMmPerHour = int("rainfallMmPerHour"),
                    lowLyingStation = bool("lowLyingStation"),
                    stationWaterDepthMm = int("stationWaterDepthMm"),
                    tempC = int("tempC"),
                    snowDepthCm = int("snowDepthCm"),
                    snowCleared = bool("snowCleared"),
                    pointHeaterOperational = bool("pointHeaterOperational"),
                    divergingRouteRequested = bool("divergingRouteRequested"),
                    lineSpeedKmh = int("lineSpeedKmh"),
                    undergroundLengthM = int("undergroundLengthM"),
                    openAirLengthM = int("openAirLengthM"),
                ),
                expectedLine = match.groupValues[4],
            )
        }.toList()
        assertEquals(16, cases.size)
        for ((ios, android) in cases.zip(spec.standardAuditCases)) assertEquals(ios.id, ios, android)
        // And the Kotlin engine prints the line the Swift registry pins for each.
        for (item in cases) assertEquals(item.expectedLine, engine.line(item))
    }

    @Test
    fun rejectionsKeepTheSwiftOrder() {
        // Rejections come out in the order the checks run, not in the flags' order.
        val swiftOrder = Regex("""reasons\.append\(\.(\w+)\)""").findAll(engineSwift).map { it.groupValues[1] }.toList()
        assertEquals(HkFiExtremeFlag.entries.filter { it.isRejection }.map { it.rawValue }, swiftOrder)
        val everything = engine.evaluate(
            HkFiExtremeOpsInput(
                region = HkFiExtremeRegion.HONG_KONG, exposure = grade, signalCode = 2, rainfallMmPerHour = -1,
                lowLyingStation = false, stationWaterDepthMm = 0, tempC = 60, snowDepthCm = 1, snowCleared = true,
                pointHeaterOperational = true, divergingRouteRequested = false, lineSpeedKmh = 0,
                undergroundLengthM = 0, openAirLengthM = 0,
            ),
        )
        assertEquals(swiftOrder - "rejectSignalOutsideHongKong", everything.flags.map { it.rawValue })
        assertEquals(listOf(HkFiExtremeFlag.REJECT_SIGNAL_OUTSIDE_HONG_KONG), fi(signal = 3).flags)
        // The summary's words, as the Swift engine writes them.
        assertTrue("""result.flags.isEmpty ? "-" : result.flags.map(\.rawValue).joined(separator: ",")""" in engineSwift)
        assertTrue("""return "status=\(result.statusCode.rawValue) speed=\(result.maxAllowedSpeedKmh) """" in engineSwift)
    }

    @Test
    fun overflowThrowsWhereSwiftWouldStop() {
        val huge = HkFiExtremeOpsInput(
            region = HkFiExtremeRegion.HONG_KONG, exposure = tunnel, signalCode = 0, rainfallMmPerHour = 0,
            lowLyingStation = false, stationWaterDepthMm = 0, tempC = 20, snowDepthCm = 0, snowCleared = true,
            pointHeaterOperational = true, divergingRouteRequested = false, lineSpeedKmh = 80,
            undergroundLengthM = Int.MAX_VALUE, openAirLengthM = 1,
        )
        var thrown = false
        try {
            engine.evaluate(huge)
        } catch (_: ArithmeticException) {
            thrown = true
        }
        assertTrue(thrown)
        // The largest line that fits: 2,147,483 m of tunnel still gives an exact share.
        assertEquals(1_000, hk(tunnel, underground = 2_147_483, openAir = 0).undergroundSharePermille)
    }

    // endregion
}
