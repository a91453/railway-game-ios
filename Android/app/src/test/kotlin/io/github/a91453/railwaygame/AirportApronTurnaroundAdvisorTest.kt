package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailAirportApronRegistry as Registry
import io.github.a91453.railwaygame.RailAirportApronTurnaroundEngine as Engine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * Decision 1630 and the decision 1568 engine it runs on, as iOS
 * `AirportApronTurnaroundAdvisorTests` and `RailAirportApronTurnaroundTests`
 * pin them. The advisor's worlds are rebuilt as snapshots: the airport
 * catalogue's places the iOS test names, and air routes with the aircraft
 * GameCore's `buyAirRoute` gives them.
 */
class AirportApronTurnaroundAdvisorTest {
    private val en = AdvisorLanguage.ENGLISH
    private val zh = AdvisorLanguage.TRADITIONAL_CHINESE
    private val ja = AdvisorLanguage.JAPANESE

    // MARK: - Advisor (iOS AirportApronTurnaroundAdvisorTests)

    /** The catalogue's places the iOS test uses: key, English, the Japanese table's name, hours and runway. */
    private data class Place(
        val key: String,
        val english: String,
        val japanese: String,
        val firstHour: Int,
        val lastHour: Int,
        val runway: Long,
    )

    private val catalogue = mapOf(
        "桃園機場第一航廈" to Place("tpe1", "Taoyuan Airport Terminal 1", "Taoyuan Airport Terminal 1", 0, 24, 3_800),
        "桃園機場第二航廈" to Place("tpe2", "Taoyuan Airport Terminal 2", "Taoyuan Airport Terminal 2", 0, 24, 3_800),
        "臺北松山機場" to Place("tsa", "Taipei Songshan Airport", "台北松山空港", 6, 23, 2_605),
        "香港國際機場" to Place("hkg", "Hong Kong International Airport", "香港国際空港", 0, 24, 3_800),
        "關西國際機場" to Place("kix", "Kansai International Airport", "関西国際空港", 0, 24, 4_000),
        "福岡機場" to Place("fuk", "Fukuoka Airport", "福岡空港", 7, 22, 2_800),
        "蘭嶼機場" to Place("kyd", "Lanyu Airport", "蘭嶼空港", 8, 17, 1_123),
    )

    /** The test world's airports, numbered from 1 as iOS's `setAirports` numbers them. */
    private fun airports(names: List<String>): List<ApronAirport> = names.mapIndexed { index, name ->
        val place = catalogue[name]
        ApronAirport(
            id = index + 1, name = name, englishName = place?.english ?: name, japaneseName = place?.japanese ?: name,
            catalogKey = place?.key, firstHour = place?.firstHour ?: 0, lastHour = place?.lastHour ?: 24,
            longestRunwayMetres = place?.runway,
        )
    }

    /**
     * GameCore's `AirRoute.aircraftNeeded` for a route bought at the real
     * frequency to the test's destination (7,300 flights a year: 10
     * departures a day) from `origin`.
     */
    private fun aircraft(origin: ApronAirport, metres: Long, size: ApronAircraftSize): Int {
        val departures = minOf(200L, maxOf(1L, (7_300L + 365) / 730))
        val kilometresPerHour = when (size) {
            ApronAircraftSize.COMMUTER -> 330L
            ApronAircraftSize.REGIONAL -> 510L
            ApronAircraftSize.NARROW_BODY -> 830L
            ApronAircraftSize.WIDE_BODY -> 870L
        }
        val perHour = kilometresPerHour * 1_000
        val flight = (metres * 60 + perHour - 1) / perHour + 30
        val round = 2 * (flight + 45)
        val day = maxOf(round, (origin.lastHour - origin.firstHour).toLong() * 60)
        return maxOf(1L, (departures * round + day - 1) / day).toInt()
    }

    private fun buy(
        airports: List<ApronAirport>,
        from: Int,
        farAirport: Int? = null,
        size: ApronAircraftSize,
    ): ApronAirRoute {
        val origin = airports.first { it.id == from }
        return ApronAirRoute(from, farAirport, aircraft(origin, 810_000, size), size)
    }

    private fun card(
        airports: List<ApronAirport>,
        routes: List<ApronAirRoute> = emptyList(),
        language: AdvisorLanguage = en,
        region: AdvisorRailRegion? = null,
        counts: Map<String, Int> = emptyMap(),
    ): AirportApronTurnaroundAdvisor.Card {
        val advisor = AirportApronTurnaroundAdvisor.create(airports, routes, region, language)
        assertNotNull(advisor)
        return advisor!!.card(counts)
    }

    @Test
    fun noAirportHidesCardEvenWithAnOldRoute() {
        assertNull(AirportApronTurnaroundAdvisor.create(emptyList(), emptyList(), null, en))
        val game = airports(listOf("臺北松山機場"))
        val routes = listOf(buy(game, 1, size = ApronAircraftSize.NARROW_BODY))
        assertFalse(routes.isEmpty())
        assertNull(AirportApronTurnaroundAdvisor.create(emptyList(), routes, null, ja))
    }

    @Test
    fun profilesAndRunwayLimitedExamplesBeforeBuying() {
        val game = airports(listOf("桃園機場第一航廈", "臺北松山機場", "香港國際機場", "關西國際機場", "福岡機場", "中部國際機場", "蘭嶼機場"))
        val result = card(game)
        assertEquals(listOf("TPE", "TSA", "HKG", "KIX", "FUK", "NGO", "TSA"), result.rows.map { it.profile })
        assertEquals(listOf(3_060L, 2_340L, 3_480L, 3_120L, 2_400L, 3_000L, 2_340L), result.rows.map { it.minimumSec })
        assertTrue(result.rows.all { it.turnaround.contains("Example") && it.basedAircraft == 0 })
        assertEquals(RailAirportApronCode.CODE_C, result.rows.first().code)
        assertEquals(RailAirportApronLock.Clear, result.rows.first().lock)
        assertTrue(result.rows.first().turnaround.contains("51 min"))
        assertEquals(ApronAircraftSize.COMMUTER, result.rows.last().size)
        assertNull(result.rows.last().code)
        assertNull(result.rows.last().lock)
        assertNull(result.rows.last().overnightMargin)
    }

    @Test
    fun scenarioUsesMapRegionWithoutBorrowingItsHubCapacity() {
        // iOS detects the region from the geo anchors (25.0478, 121.517),
        // (22.282, 114.1585), (33.5897, 130.4207) and (34.7034, 135.4976).
        val samples = listOf(
            AdvisorRailRegion.TAIWAN to "TPE", AdvisorRailRegion.HONG_KONG to "HKG",
            AdvisorRailRegion.KYUSHU to "FUK", AdvisorRailRegion.KANSAI to "KIX",
        )
        for ((region, expected) in samples) {
            val result = card(airports(listOf("機場")), region = region, counts = mapOf(expected to 60))
            assertEquals(expected, result.rows.first().profile)
            assertNull(result.rows.first().overnightMargin)
        }
    }

    @Test
    fun largestTypeAtBothEndsButOnlyOneHomeApronAndInputsUnchanged() {
        val game = airports(listOf("桃園機場第一航廈", "桃園機場第二航廈", "香港國際機場"))
        val small = buy(game, 1, farAirport = 3, size = ApronAircraftSize.NARROW_BODY)
        val large = buy(game, 2, farAirport = 3, size = ApronAircraftSize.WIDE_BODY)
        val routes = listOf(small, large)
        val before = game.toList() to routes.toList()
        val fleet = small.aircraft + large.aircraft
        assertEquals(4, fleet)
        val result = card(game, routes, counts = mapOf("TPE" to fleet - 1, "HKG" to 20))
        assertEquals(2, result.rows.size)
        val home = result.rows.first()
        assertEquals(fleet, home.basedAircraft)
        assertEquals(-1, home.overnightMargin)
        assertTrue(home.shortfall)
        assertEquals(RailAirportApronCode.CODE_E, home.code)
        assertEquals(RailAirportApronLock.Blocked, home.lock)
        assertTrue(home.blocked)
        assertTrue(home.turnaround.contains("76 min"))
        val far = result.rows.last()
        assertEquals(0, far.basedAircraft)
        assertEquals(20, far.overnightMargin)
        assertEquals(ApronAircraftSize.WIDE_BODY, far.size)
        assertEquals(RailAirportApronLock.Cap(44_250), far.lock)
        assertTrue(far.adjacent.contains("44.250 m"))
        assertTrue(far.turnaround.contains("88 min"))
        assertEquals(before, game to routes)
    }

    /**
     * iOS reads the bundled `taiwan_airfields.json`; these are its stand
     * counts per airfield (CMJ and PIF map no stand).
     */
    private val taiwanAirfields = listOf(
        "CMJ" to 0, "CYI" to 8, "GNI" to 5, "HCN" to 3, "HSZ" to 8, "HUN" to 6, "KHH" to 84, "KNH" to 6, "KYD" to 2,
        "LZN" to 5, "MFK" to 5, "MZG" to 8, "PIF" to 0, "RMQ" to 8, "TNN" to 20, "TPE" to 303, "TSA" to 44, "TTT" to 8,
        "WOT" to 2,
    ).map { ApronAirfieldStands(it.first, it.second) }

    @Test
    fun mappedStandsAndLocalizedText() {
        val counts = AirportApronTurnaroundAdvisor.standCounts(taiwanAirfields)
        assertTrue((counts["TSA"] ?: 0) > 0)
        assertNull(counts["CMJ"])
        assertTrue(AirportApronTurnaroundAdvisor.standCounts(null).isEmpty())
        val game = airports(listOf("臺北松山機場"))
        val route = buy(game, 1, size = ApronAircraftSize.REGIONAL)
        for ((language, time, name) in listOf(
            Triple(en, "39 min", "Taipei Songshan Airport"),
            Triple(zh, "39 分鐘", "臺北松山機場"),
            Triple(ja, "39分", "台北松山空港"),
        )) {
            val result = card(game, listOf(route), language, counts = counts)
            val row = result.rows.first()
            assertEquals(name, row.name)
            assertEquals(RailAirportApronCode.CODE_C, row.code)
            assertEquals(counts["TSA"]?.let { it - route.aircraft }, row.overnightMargin)
            assertTrue(row.turnaround, row.turnaround.contains(time))
            for (text in listOf(result.title, result.note, result.more, row.turnaround, row.adjacent, row.capacity)) {
                assertFalse(text.isEmpty())
                assertFalse(text.contains("{0}"))
                if (language == ja) assertTrue(text, text.any { it.code > 127 && it.isLetter() })
            }
        }
    }

    @Test
    fun pinnedTextInThreeLanguages() {
        val game = airports(listOf("臺北松山機場"))
        val route = buy(game, 1, size = ApronAircraftSize.REGIONAL)
        assertEquals(4, route.aircraft)
        val counts = mapOf("TSA" to 44)
        val enRow = card(game, listOf(route), en, counts = counts).rows.first()
        assertEquals("70-seat turboprop · ICAO C\nAt least 39 min from landing to pushback (based on TSA)", enRow.turnaround)
        assertEquals("At 45 m the adjacent stand is unrestricted.", enRow.adjacent)
        assertEquals("Mapped stands 44 · Home fleet 4\nOvernight stands left · 40", enRow.capacity)
        val zhRow = card(game, listOf(route), zh, counts = counts).rows.first()
        assertEquals("七十座螺旋槳 · ICAO C\n落地至後推至少 39 分鐘（參考 TSA）", zhRow.turnaround)
        assertEquals("相距 45 公尺，鄰位可照常使用。", zhRow.adjacent)
        assertEquals("圖上機位 44 個 · 駐場 4 架\n過夜剩 40 個機位", zhRow.capacity)
        val jaRow = card(game, listOf(route), ja, counts = mapOf("TSA" to 1)).rows.first()
        assertEquals("70席のターボプロップ機 · ICAO C\n着陸からプッシュバックまで最短39分（TSAを参考）", jaRow.turnaround)
        assertEquals("間隔が45 mなら、隣のスポットに制限はありません。", jaRow.adjacent)
        assertEquals("地図上のスポット数1 · 配備機材4機\n夜間駐機は3機分不足", jaRow.capacity)
        val commuter = card(airports(listOf("蘭嶼機場")), language = ja).rows.first()
        assertEquals("例 · 19席のコミューター機 · ICAOコードC未満\n着陸からプッシュバックまで最短39分（TSAを参考）", commuter.turnaround)
        assertEquals("この機材では隣のスポットの制限を試算できません。", commuter.adjacent)
        assertEquals("配備機材0機 · スポット数不明", commuter.capacity)
    }

    // MARK: - Registry (iOS RailAirportApronTurnaroundTests)

    /** The sixteen outputs as the decision 1568 audit recomputes them. */
    private val expectedOutputs = mapOf(
        "C01" to "HKG assigned A388@W1 on=10:00 off=13:00 locks=W2:cap=codeC/29250",
        "C02" to "KIX deferred B77W@13 on=18:20 off=20:50 wait=+1200s after=12 locks=12:cap=codeD/40200",
        "C03" to "TPE downgrade->A20N@C5 reason=neighborConflict(C4) on=09:00 off=12:00 locks=none",
        "C04" to "NGO assigned A20N@21 on=07:00 off=08:00 locks=22:cap=codeE/61200",
        "C05" to "B-99101 A333 | AL101 TPE-NGO off=08:40 land=11:35 in=11:40 ready=12:50 delay=+2400s | AL102 NGO-TPE off=12:50 land=16:06 in=16:12 ready=17:22 delay=+1200s | AL103 TPE-HKG off=17:22 land=19:14 in=19:22 ready=20:42 delay=+1320s",
        "C06" to "B-99202 A20N | AL201 HKG-TPE off=09:00 land=10:39 in=10:45 ready=11:30 delay=+7200s | AL202 TPE-HKG swap->B-99209 off=09:30 land=11:12 in=11:20 ready=12:10 delay=+0s | AL203 HKG-KIX off=12:30 land=16:13 in=16:20 ready=17:05 delay=+0s",
        "C07" to "B-99303 A20N | AL303 FUK-TSA off=20:45 land=23:06 divert->TPE delay=+1800s | AL304 cancelled",
        "C08" to "B-99404 B738 | AL401 TPE-FUK off=17:30 land=21:30 in=21:35 ready=22:10 delay=+0s | AL402 FUK-TPE curfewCancel off=22:10 cutoff=22:00",
        "C09" to "NGO AL710 hold NGO-MUSKY +480s depart=23:18 clear=23:47 possession=25:00-29:30(16200s)",
        "C10" to "KIX AL720 released KIX-HARUKA reason=exceedsMaxHold need=+2760s cap=900s",
        "C11" to "KIX AL720 hold KIX-RAPIT +120s depart=23:02 clear=23:40 possession=25:00-29:00(14400s)",
        "C12" to "HKG AL730 released HKG-AEL reason=possessionClash need=+600s possession=14280s<14400s",
        "C13" to "TPE AL740 hold TPE-AMRT +900s depart=23:50 clear=24:29 possession=24:30-29:00(16200s)",
        "C14" to "B-99505 A20N rejected reason=negativeTime",
        "C15" to "TPE rejected B77W@C5 reason=nonPositiveLength",
        "C16" to "B-99606 B789 rejected reason=airframeDoubleBooked(AL602)",
    )

    @Test
    fun registryShape() {
        assertEquals("rail-airport-apron-turnaround-v1", Registry.FORMULA_VERSION)
        assertEquals(14, Registry.constants.size)
        assertEquals(9, Registry.aircraftTypes.size)
        assertEquals(listOf("NGO", "KIX", "HKG", "TPE", "TSA", "FUK"), Registry.airports.map { it.code })
        assertEquals(listOf("NGO-MUSKY", "KIX-HARUKA", "KIX-RAPIT", "HKG-AEL", "TPE-AMRT"), Registry.railLinks.map { it.id })
        val expectedScenarios = (1..12).map { n -> if (n < 10) "S0$n" else "S$n" }
        val expectedCases = (1..16).map { n -> if (n < 10) "C0$n" else "C$n" }
        val caseIds = Registry.cases.map { it.id }
        assertEquals(expectedScenarios, Registry.scenarios.map { it.id })
        assertEquals(expectedCases, caseIds)
        assertEquals(caseIds, Registry.scenarios.flatMap { it.caseIds }.sorted())
        for (standard in Registry.cases) {
            val scenario = Registry.scenarios.firstOrNull { it.caseIds.contains(standard.id) }
            assertEquals(standard.id, standard.scenario, scenario?.id)
        }
        for (airport in Registry.airports) {
            assertEquals(airport.code, listOf("TSA", "FUK").contains(airport.code), airport.curfew != null)
            assertEquals(airport.code, RailAirportApronValueSource.GAME_DEFAULT, airport.source)
            assertTrue(
                airport.code,
                Engine.groundSec(airport, RailAirportApronBody.WIDE) >= Engine.groundSec(airport, RailAirportApronBody.NARROW),
            )
        }
        for (link in Registry.railLinks) {
            val airport = Registry.airport(link.airport)
            assertNotNull(link.id, airport)
            assertNull(link.id, airport?.curfew)
            assertTrue(link.id, link.firstTrainOutSec - link.possessionStartSec >= Registry.MINIMUM_POSSESSION_SEC)
            assertTrue(link.id, link.lastDepartureSec + link.runSec <= link.possessionStartSec)
        }
    }

    @Test
    fun constantsTableMatchesStatics() {
        val statics = mapOf(
            "secondsPerMinute" to Registry.SECONDS_PER_MINUTE, "secondsPerDay" to Registry.SECONDS_PER_DAY,
            "landingRoundingSec" to Registry.LANDING_ROUNDING_SEC, "codeCMinWingspanMm" to Registry.CODE_C_MIN_WINGSPAN_MM,
            "codeDMinWingspanMm" to Registry.CODE_D_MIN_WINGSPAN_MM, "codeEMinWingspanMm" to Registry.CODE_E_MIN_WINGSPAN_MM,
            "codeFMinWingspanMm" to Registry.CODE_F_MIN_WINGSPAN_MM, "codeFLimitWingspanMm" to Registry.CODE_F_LIMIT_WINGSPAN_MM,
            "codeCClearanceMm" to Registry.CODE_C_CLEARANCE_MM, "codeDEFClearanceMm" to Registry.CODE_DEF_CLEARANCE_MM,
            "standDeferMaxSec" to Registry.STAND_DEFER_MAX_SEC, "airframeSwapThresholdSec" to Registry.AIRFRAME_SWAP_THRESHOLD_SEC,
            "minHoldPassengers" to Registry.MIN_HOLD_PASSENGERS, "minimumPossessionSec" to Registry.MINIMUM_POSSESSION_SEC,
        )
        assertEquals(statics.keys, Registry.constants.map { it.name }.toSet())
        for (constant in Registry.constants) {
            assertEquals(constant.name, statics[constant.name], constant.value)
        }
    }

    @Test
    fun pendingAssumptionsListEveryGameDefault() {
        val gameDefault = RailAirportApronValueSource.GAME_DEFAULT
        val computed = Registry.constants.filter { it.source == gameDefault }.map { "constant." + it.name } +
            Registry.airports.filter { it.source == gameDefault }.map { "airport." + it.code } +
            Registry.railLinks.filter { it.source == gameDefault }.map { "link." + it.id }
        assertEquals(computed, Registry.pendingAssumptions)
        assertTrue(Registry.aircraftTypes.all { it.source == RailAirportApronValueSource.PUBLISHED_FIGURE })
    }

    // MARK: Standard cases

    @Test
    fun standardCasesMatchExpected() {
        assertEquals(16, expectedOutputs.size)
        for (standard in Registry.cases) {
            assertEquals(standard.id, standard.expected, Engine.evaluate(standard.input))
            assertEquals(standard.id, standard.expected, expectedOutputs[standard.id])
        }
        assertEquals(emptyList<String>(), Engine.selfCheck())
    }

    @Test
    fun caseTypesMatchTheirWingspans() {
        for (standard in Registry.cases) {
            val input = standard.input as? RailAirportApronCaseInput.Stand ?: continue
            val request = input.request
            val pairs = mutableListOf(request.typeCode to request.wingspanMm)
            val code = request.fallbackTypeCode
            val span = request.fallbackWingspanMm
            if (code != null && span != null) pairs.add(code to span)
            pairs += request.neighbors.mapNotNull { it.occupant }.map { it.typeCode to it.wingspanMm }
            for ((type, wingspan) in pairs) {
                if (wingspan <= 0) continue
                assertEquals(standard.id + " " + type, wingspan, Registry.aircraftType(type)?.wingspanMm)
            }
        }
    }

    /** iOS also round-trips the cases through JSON; only the determinism half is ported. */
    @Test
    fun deterministic() {
        for (standard in Registry.cases) {
            assertEquals(standard.id, Engine.evaluate(standard.input), Engine.evaluate(standard.input))
        }
    }

    // MARK: 1. Stand interlock

    @Test
    fun codeLetterBoundaries() {
        assertNull(Engine.code(23_999))
        assertEquals(RailAirportApronCode.CODE_C, Engine.code(24_000))
        assertEquals(RailAirportApronCode.CODE_C, Engine.code(35_999))
        assertEquals(RailAirportApronCode.CODE_D, Engine.code(36_000))
        assertEquals(RailAirportApronCode.CODE_D, Engine.code(51_999))
        assertEquals(RailAirportApronCode.CODE_E, Engine.code(52_000))
        assertEquals(RailAirportApronCode.CODE_E, Engine.code(64_999))
        assertEquals(RailAirportApronCode.CODE_F, Engine.code(65_000))
        assertEquals(RailAirportApronCode.CODE_F, Engine.code(79_999))
        assertNull(Engine.code(80_000))
        for (letter in RailAirportApronCode.entries) {
            assertEquals(letter, Engine.code(Engine.envelopeMaxMm(letter)))
            assertNotEquals(letter, Engine.code(Engine.envelopeMaxMm(letter) + 1))
        }
        for (type in Registry.aircraftTypes) {
            assertNotNull(type.code, Engine.code(type.wingspanMm))
        }
        assertEquals(4_500L, Engine.clearanceMm(35_999))
        assertEquals(7_500L, Engine.clearanceMm(36_000))
    }

    /**
     * exactMath: `2 × D < Sa + Sb + 2m` is the same test as
     * `D < ceil((Sa + Sb) / 2) + m`; it is symmetric and never turns a wider
     * spacing into a clash.
     */
    @Test
    fun centreDistanceIdentity() {
        for (a in 24_000L until 80_000L step 1_351) {
            for (b in 24_000L until 80_000L step 2_777) {
                val need = Engine.requiredCentreDistanceMm(a, b)
                assertEquals((a + b + 1) / 2 + Engine.pairClearanceMm(a, b), need)
                assertFalse(Engine.conflicts(need, a, b))
                assertTrue(Engine.conflicts(need - 1, a, b))
                for (d in 30_000L until 95_000L step 1_913) {
                    assertEquals(d < need, Engine.conflicts(d, a, b))
                    assertEquals(Engine.conflicts(d, b, a), Engine.conflicts(d, a, b))
                }
            }
        }
        // Two A380s side by side: 79.75 m + 7.5 m.
        assertEquals(87_250L, Engine.requiredCentreDistanceMm(79_750, 79_750))
        // A320neo beside a 737-800: (35,800 + 35,790) / 2 + 4,500.
        assertEquals(40_295L, Engine.requiredCentreDistanceMm(35_800, 35_790))
    }

    /** A lock's cap is the widest wingspan that still clears; one millimetre more clashes (or the cap sits at its letter's edge). */
    @Test
    fun lockCapIsTight() {
        for (span in 24_000L until 80_000L step 2_113) {
            for (distance in 30_000L until 100_000L step 1_777) {
                for (envelope in RailAirportApronCode.entries) {
                    val widest = Engine.envelopeMaxMm(envelope)
                    when (val lock = Engine.lock(distance, span, envelope)) {
                        RailAirportApronLock.Clear -> assertFalse(Engine.conflicts(distance, span, widest))
                        is RailAirportApronLock.Cap -> {
                            val cap = lock.mm
                            assertTrue(cap < widest)
                            assertTrue(cap >= Registry.CODE_C_MIN_WINGSPAN_MM)
                            assertFalse("$span $distance $cap", Engine.conflicts(distance, span, cap))
                            if (cap != Registry.CODE_D_MIN_WINGSPAN_MM - 1) {
                                assertTrue("$span $distance $cap", Engine.conflicts(distance, span, cap + 1))
                            }
                        }
                        RailAirportApronLock.Blocked ->
                            assertTrue(Engine.conflicts(distance, span, Registry.CODE_C_MIN_WINGSPAN_MM))
                    }
                }
            }
        }
    }

    /** An occupant that does not clash during the window always fits under the cap its stand gets. */
    @Test
    fun locksNeverEvictANonClashingOccupant() {
        for (standard in Registry.cases) {
            val input = standard.input as? RailAirportApronCaseInput.Stand ?: continue
            val request = input.request
            val verdict = Engine.standLock(request)
            if (verdict.outcome == RailAirportApronStandOutcome.REJECTED) continue
            for (neighbor in request.neighbors) {
                val occupant = neighbor.occupant ?: continue
                if (!(occupant.inSec < verdict.offSec && verdict.onSec < occupant.outSec)) continue
                assertFalse(Engine.conflicts(neighbor.centreDistanceMm, verdict.wingspanMm, occupant.wingspanMm))
                val lock = verdict.locks.firstOrNull { it.stand == neighbor.stand }?.lock
                if (lock is RailAirportApronLock.Cap) {
                    assertTrue(standard.id, occupant.wingspanMm <= lock.mm)
                }
            }
        }
    }

    private fun standRequest(id: String): RailAirportApronStandRequest =
        (Registry.cases.first { it.id == id }.input as RailAirportApronCaseInput.Stand).request

    @Test
    fun deferralLimitAndFallback() {
        val base = standRequest("C02")
        // The neighbour leaves 1,800 s after the request: still a deferral.
        val neighbors = base.neighbors.toMutableList()
        val occupant = neighbors[0].occupant!!
        neighbors[0] = RailAirportApronNeighbor(
            "12", 60_000, RailAirportApronCode.CODE_E,
            occupant.copy(outSec = base.onSec + Registry.STAND_DEFER_MAX_SEC),
        )
        val edge = Engine.standLock(base.copy(neighbors = neighbors.toList()))
        assertEquals(RailAirportApronStandOutcome.DEFERRED, edge.outcome)
        assertEquals(Registry.STAND_DEFER_MAX_SEC, edge.waitSec)
        // One second longer: refused, and with a narrow fallback it is downgraded.
        neighbors[0] = RailAirportApronNeighbor(
            "12", 60_000, RailAirportApronCode.CODE_E,
            occupant.copy(outSec = base.onSec + Registry.STAND_DEFER_MAX_SEC + 1),
        )
        val late = Engine.standLock(base.copy(neighbors = neighbors.toList()))
        assertEquals("KIX rejected B77W@13 reason=neighborConflict(12)", late.text)
        val downgraded = Engine.standLock(
            base.copy(fallbackTypeCode = "A20N", fallbackWingspanMm = 35_800, neighbors = neighbors.toList()),
        )
        assertEquals(RailAirportApronStandOutcome.DOWNGRADE, downgraded.outcome)
        assertEquals("A20N", downgraded.typeCode)
        assertEquals(base.onSec, downgraded.onSec)
    }

    @Test
    fun standRejections() {
        val base = standRequest("C01")
        assertEquals("HKG rejected A388@W1 reason=negativeTime", Engine.standLock(base.copy(onSec = -1)).text)
        assertEquals("HKG rejected A388@W1 reason=nonPositiveLength", Engine.standLock(base.copy(wingspanMm = 0)).text)
        assertEquals("HKG rejected A388@W1 reason=emptyWindow", Engine.standLock(base.copy(offSec = base.onSec)).text)
        assertEquals("HKG rejected A388@W1 reason=outsideCodeCtoF", Engine.standLock(base.copy(wingspanMm = 80_000)).text)
        assertEquals(
            "HKG rejected A388@W1 reason=standEnvelope",
            Engine.standLock(base.copy(envelope = RailAirportApronCode.CODE_E)).text,
        )
        val fallback = Engine.standLock(
            base.copy(envelope = RailAirportApronCode.CODE_E, fallbackTypeCode = "A359", fallbackWingspanMm = 64_750),
        )
        assertEquals(RailAirportApronStandOutcome.DOWNGRADE, fallback.outcome)
        assertEquals("standEnvelope", fallback.reason)
        val negativeDistance = base.neighbors.toMutableList()
        negativeDistance[0] = RailAirportApronNeighbor("W2", -62_000, RailAirportApronCode.CODE_E, null)
        assertEquals("nonPositiveLength", Engine.standLock(base.copy(neighbors = negativeDistance.toList())).reason)
    }

    // MARK: 2. Cross-leg turnaround

    private fun turnaroundRequest(id: String): RailAirportApronTurnaroundRequest =
        (Registry.cases.first { it.id == id }.input as RailAirportApronCaseInput.Turnaround).request

    /**
     * The time chain of every flown leg: push-back ≤ landing ≤ in-block ≤
     * turnReadySec ≤ the next push-back, never before the schedule, and the
     * ground time is exactly the airport's steps.
     */
    @Test
    fun monotoneTimeChain() {
        for (id in listOf("C05", "C06", "C07", "C08")) {
            val request = turnaroundRequest(id)
            for (extra in 0L..9_000L step 450) {
                val verdict = Engine.turnaround(request.copy(initialDelaySec = request.initialDelaySec + extra))
                assertNull(id, verdict.rejectedReason)
                var previous: Pair<String, Long>? = null
                for ((index, leg) in verdict.legs.withIndex()) {
                    if (leg.status != RailAirportApronLegStatus.FLOWN) continue
                    val scheduled = request.legs[index]
                    assertTrue(id, leg.offSec >= scheduled.scheduledOffSec)
                    val before = previous
                    if (before != null && before.first == leg.tail) {
                        assertTrue(id, leg.offSec >= before.second)
                    }
                    assertTrue(id, leg.offSec < leg.landSec)
                    assertEquals(id, 0L, leg.landSec % Registry.LANDING_ROUNDING_SEC)
                    assertTrue(id, leg.landSec <= leg.inSec)
                    assertTrue(id, leg.inSec <= leg.readySec)
                    assertEquals(id, leg.offSec - scheduled.scheduledOffSec, leg.delaySec)
                    val airport = Registry.airport(scheduled.to)!!
                    assertEquals(id, airport.taxiInSec, leg.inSec - leg.landSec)
                    previous = leg.tail to leg.readySec
                }
            }
        }
    }

    /** More delay at the start never makes a later leg leave earlier (no spare in play), and slack in the schedule absorbs part of it. */
    @Test
    fun delayPropagatesMonotonically() {
        val request = turnaroundRequest("C05")
        var previous: List<Long> = emptyList()
        for (delay in 0L..10_800L step 60) {
            val offs = Engine.turnaround(request.copy(initialDelaySec = delay)).legs.map { it.offSec }
            if (previous.isNotEmpty()) {
                for ((now, before) in offs.zip(previous)) assertTrue(now >= before)
            }
            previous = offs
        }
        val onTime = Engine.turnaround(request.copy(initialDelaySec = 0)).legs
        // The 90 s headwind of AL102 crosses a minute and eats the last
        // 120 s of slack before AL103.
        assertEquals(listOf(0L, 0L, 120L), onTime.map { it.delaySec })
        val late = Engine.turnaround(request).legs
        assertEquals(listOf(2_400L, 1_200L, 1_320L), late.map { it.delaySec })
    }

    @Test
    fun spareSwapOnlyWhenItHelps() {
        val request = turnaroundRequest("C06")
        val without = Engine.turnaround(request.copy(spare = null))
        assertEquals(7_200L, without.legs[1].delaySec)
        assertEquals("B-99202", without.legs[1].tail)
        val swapped = Engine.turnaround(request)
        assertEquals("B-99209", swapped.legs[1].tail)
        assertEquals("B-99209", swapped.legs[2].tail)
        // A spare that is ready later than the delayed airframe is not used.
        val lateSpare = RailAirportApronSpare(tail = "B-99209", typeCode = "A20N", airport = "TPE", readySec = 41_400)
        assertEquals("B-99202", Engine.turnaround(request.copy(spare = lateSpare)).legs[1].tail)
        // Under the threshold no swap is proposed.
        val small = Engine.turnaround(request.copy(initialDelaySec = Registry.AIRFRAME_SWAP_THRESHOLD_SEC - 3_600))
        assertTrue(small.legs.all { it.tail == "B-99202" })
    }

    @Test
    fun curfewGatesAtTheirEdges() {
        // TSA: a landing at 23:00 exactly is allowed, one minute later diverts.
        val tsa = turnaroundRequest("C07")
        val onEdge = Engine.turnaround(tsa.copy(initialDelaySec = 1_440))
        assertEquals(82_800L, onEdge.legs[0].landSec)
        assertEquals(RailAirportApronLegStatus.FLOWN, onEdge.legs[0].status)
        val over = Engine.turnaround(tsa.copy(initialDelaySec = 1_500))
        assertEquals(RailAirportApronLegStatus.DIVERTED, over.legs[0].status)
        assertEquals(RailAirportApronLegStatus.CANCELLED, over.legs[1].status)
        // FUK: push-back at 22:00 exactly leaves, later is cancelled.
        val fuk = turnaroundRequest("C08")
        val legs = fuk.legs.toMutableList()
        legs[0] = RailAirportApronLeg("AL401", "TPE", "FUK", 63_000, 72_300, 4_800)
        val edge = Engine.turnaround(fuk.copy(legs = legs.toList()))
        assertEquals(79_200L, edge.legs[1].offSec)
        assertEquals(RailAirportApronLegStatus.FLOWN, edge.legs[1].status)
        assertEquals(RailAirportApronLegStatus.CURFEW_CANCEL, Engine.turnaround(fuk).legs[1].status)
    }

    @Test
    fun turnaroundRejections() {
        val request = turnaroundRequest("C05")
        fun replaced(index: Int, leg: RailAirportApronLeg) =
            request.copy(legs = request.legs.toMutableList().also { it[index] = leg }.toList())
        assertEquals(
            "brokenChain(AL102)",
            Engine.turnaround(replaced(1, RailAirportApronLeg("AL102", "KIX", "TPE", 45_000, 57_000, 0))).rejectedReason,
        )
        assertEquals("unknownCode", Engine.turnaround(request.copy(typeCode = "X999")).rejectedReason)
        assertEquals("unknownCode", Engine.turnaround(request.copy(legs = emptyList())).rejectedReason)
        assertEquals(
            "impossibleBlockTime(AL101)",
            Engine.turnaround(replaced(0, RailAirportApronLeg("AL101", "TPE", "NGO", 28_800, 29_100, 0))).rejectedReason,
        )
        assertEquals(
            "negativeTime",
            Engine.turnaround(replaced(2, RailAirportApronLeg("AL103", "TPE", "HKG", 61_200, 68_400, -60))).rejectedReason,
        )
        // Two legs of one airframe at the same moment.
        assertEquals(
            "airframeDoubleBooked(AL102)",
            Engine.turnaround(replaced(1, RailAirportApronLeg("AL102", "NGO", "TPE", 28_800, 40_000, 0))).rejectedReason,
        )
    }

    // MARK: 3. Last airport train

    @Test
    fun holdBoundaries() {
        val rapit = RailAirportApronHoldRequest("KIX", "KIX-RAPIT", "T1", 80_700, 50)
        assertEquals(RailAirportApronHoldOutcome.ON_TIME, Engine.lastTrainHold(rapit).outcome)
        val few = RailAirportApronHoldRequest("KIX", "KIX-RAPIT", "T1", 80_760, Registry.MIN_HOLD_PASSENGERS - 1)
        assertEquals("KIX T1 released KIX-RAPIT reason=belowThreshold passengers=19<20", Engine.lastTrainHold(few).text)
        val atCap = RailAirportApronHoldRequest("TPE", "TPE-AMRT", "T2", 84_000, 20)
        assertEquals(900L, Engine.lastTrainHold(atCap).holdSec)
        val overCap = RailAirportApronHoldRequest("TPE", "TPE-AMRT", "T2", 84_001, 20)
        assertEquals(RailAirportApronHoldOutcome.RELEASED, Engine.lastTrainHold(overCap).outcome)
        // AEL: a 480 s hold clears exactly at the possession start; 481 s clashes.
        val ael = RailAirportApronHoldRequest("HKG", "HKG-AEL", "T3", 87_960, 30)
        assertEquals(Registry.MINIMUM_POSSESSION_SEC, Engine.lastTrainHold(ael).possessionSec)
        val aelLate = RailAirportApronHoldRequest("HKG", "HKG-AEL", "T3", 87_961, 30)
        assertEquals(RailAirportApronHoldOutcome.RELEASED, Engine.lastTrainHold(aelLate).outcome)
    }

    /**
     * Sweeping every in-block second of the night: a hold never passes its
     * cap, never shortens the possession below the minimum, never moves the
     * first train, and once refused for lateness stays refused.
     */
    @Test
    fun holdNeverLocksTheNight() {
        for (link in Registry.railLinks) {
            var refusedForLateness = false
            for (inBlock in (link.lastDepartureSec - 3_600)..(link.lastDepartureSec + 1_800) step 30) {
                val verdict = Engine.lastTrainHold(RailAirportApronHoldRequest(link.airport, link.id, "SW", inBlock, 100))
                when (verdict.outcome) {
                    RailAirportApronHoldOutcome.HOLD -> {
                        assertFalse(link.id, refusedForLateness)
                        assertTrue(verdict.holdSec > 0)
                        assertTrue(link.id, verdict.holdSec <= link.maxHoldSec)
                        assertTrue(link.id, verdict.possessionSec >= Registry.MINIMUM_POSSESSION_SEC)
                        assertEquals(link.id, link.firstTrainOutSec, verdict.possessionStartSec + verdict.possessionSec)
                        assertTrue(link.id, verdict.clearSec <= verdict.possessionStartSec)
                    }
                    RailAirportApronHoldOutcome.RELEASED -> refusedForLateness = true
                    RailAirportApronHoldOutcome.ON_TIME -> assertFalse(link.id, refusedForLateness)
                    RailAirportApronHoldOutcome.REJECTED -> fail(link.id)
                }
            }
            assertTrue(link.id, refusedForLateness)
        }
    }

    @Test
    fun holdRejections() {
        assertEquals(
            "NGO R1 rejected reason=negativeTime",
            Engine.lastTrainHold(RailAirportApronHoldRequest("NGO", "NGO-MUSKY", "R1", -1, 10)).text,
        )
        assertEquals(
            "NGO R1 rejected reason=negativeCount",
            Engine.lastTrainHold(RailAirportApronHoldRequest("NGO", "NGO-MUSKY", "R1", 80_000, -1)).text,
        )
        assertEquals(
            "NGO R1 rejected reason=unknownLink",
            Engine.lastTrainHold(RailAirportApronHoldRequest("NGO", "NGO-XXX", "R1", 80_000, 10)).text,
        )
        assertEquals(
            "KIX R1 rejected reason=linkAirportMismatch",
            Engine.lastTrainHold(RailAirportApronHoldRequest("KIX", "NGO-MUSKY", "R1", 80_000, 10)).text,
        )
    }

    @Test
    fun clockFormat() {
        assertEquals("00:00", Engine.clock(0))
        assertEquals("00:01:01", Engine.clock(61))
        assertEquals("24:30", Engine.clock(86_400L + 1_800))
        assertEquals("29:30", Engine.clock(106_200))
        assertEquals(57_960L, Engine.roundedLanding(57_930))
        assertEquals(57_960L, Engine.roundedLanding(57_960))
    }
}
