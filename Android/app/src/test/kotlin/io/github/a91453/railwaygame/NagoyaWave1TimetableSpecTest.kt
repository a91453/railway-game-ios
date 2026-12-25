package io.github.a91453.railwaygame

import java.lang.reflect.Modifier
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.NagoyaWave1ServicePeriod as Period
import io.github.a91453.railwaygame.NagoyaWave1TimetableProblem as Problem
import io.github.a91453.railwaygame.NagoyaWave1TimetableSpec as Spec

/**
 * Decision 2115: [NagoyaWave1TimetableSpec], the Android copy of iOS's decision
 * 1483.
 *
 * Part 1 mirrors every test of
 * `Tests/GamePresentationStandaloneTests/NagoyaWave1TimetableTests.swift`,
 * reading the same `tools/nagoya-map/nagoya_wave1_timetable_spec.json` field by
 * field. Part 2 reads the Swift source and holds every table, constant, enum,
 * struct and function to it. Part 3 breaks the plan on purpose until the checker
 * has found every kind of problem it knows.
 */
class NagoyaWave1TimetableSpecTest {
    private val lineIDs = listOf("meitetsu:TA", "jrcentral:CA", "jrcentral:CF", "kintetsu:E", "nagoyasubway:H", "nagoyasubway:M", "aonami:AN")
    private val json = NagoyaWave1Sources.json("tools/nagoya-map/nagoya_wave1_timetable_spec.json")
    private val swift = NagoyaWave1Sources.text("Sources/GamePresentation/NagoyaWave1TimetableSpec.swift")
    private val spec = Spec.timetable

    private fun pattern(id: String): NagoyaWave1ServicePattern = Spec.lines.flatMap { it.patterns }.first { it.id == id }

    // region Part 1: the iOS tests. JSON and Kotlin

    private fun jsonPattern(node: NagoyaWave1Json) = NagoyaWave1ServicePattern(
        id = node["id"].text, gameService = node["gameService"].text, stops = node["stops"].texts, partialStops = node["partialStops"].texts,
        peakTph = node["peakTph"].intOrNull, offpeakTph = node["offpeakTph"].intOrNull, lateNightTph = node["lateNightTph"].intOrNull,
        oneWaySeconds = node["oneWaySeconds"].int, planningSpeedKmh = node["planningSpeedKmh"].intOrNull,
        series = node["series"].text, cars = node["cars"].int, modelKey = node["modelKey"].text,
    )

    private fun jsonTimetable() = NagoyaWave1Timetable(
        version = json["version"].int, decision = json["decision"].int, minTurnaroundFloorSeconds = json["minTurnaroundFloorSeconds"].int,
        lines = json["lines"].items.map { line ->
            NagoyaWave1LineOperations(
                id = line["id"].text, peakTph = line["peakTph"].int, peakHeadwayMin = line["peakHeadwayMin"].double,
                offpeakTph = line["offpeakTph"].int, offpeakHeadwayMin = line["offpeakHeadwayMin"].double, lateNightTph = line["lateNightTph"].int,
                offpeakVerified = line["offpeakVerified"].bool, minTurnaroundSeconds = line["minTurnaroundSeconds"].int,
                patterns = line["patterns"].items.map(::jsonPattern),
                overtakes = line["overtakes"].items.map { NagoyaWave1Overtake(it["faster"].text, it["slower"].text) },
            )
        },
        meijoLoop = json["meijoLoop"].let {
            NagoyaWave1LoopOperations(
                lineID = it["lineID"].text, referenceStation = it["referenceStation"].text, clockwise = it["clockwise"].texts,
                counterClockwise = it["counterClockwise"].texts, antiSimultaneousGuardSeconds = it["antiSimultaneousGuardSeconds"].int,
                meikoThroughRunningInWave1 = it["meikoThroughRunningInWave1"].bool,
            )
        },
        airportExpress = json["airportExpress"].let {
            NagoyaWave1AirportExpress(
                lineID = it["lineID"].text, pattern = it["pattern"].text, origin = it["origin"].text, railStation = it["railStation"].text,
                airportIATA = it["airportIATA"].text, strictSubsetOf = it["strictSubsetOf"].texts,
            )
        },
        transfers = json["transfers"].items.map { hub ->
            NagoyaWave1HubTransfers(
                hub = hub["hub"].text,
                pairs = hub["pairs"].items.map { NagoyaWave1TransferPair(it["a"].text, it["b"].text, it["walkSeconds"].int) },
                external = hub["external"].items.map {
                    NagoyaWave1ExternalTransfer(it["member"].text, it["target"].text, it["walkSeconds"].intOrNull, it["inWave1"].bool)
                },
            )
        },
        shinkansen = json["shinkansen"].let { link ->
            NagoyaWave1ShinkansenLink(
                system = link["system"].text, inWave1 = link["inWave1"].bool, portals = link["portals"].texts,
                services = link["services"].items.map { NagoyaWave1ShinkansenService(it["name"].text, it["stopsAt"].texts, it["partialStopsAt"].texts) },
            )
        },
        pendingItems = json["pendingItems"].items.map { NagoyaWave1TimetablePendingItem(it["scope"].text, it["field"].text) },
    )

    @Test
    fun theJSONDecodesToTheSwiftTable() {
        val timetable = jsonTimetable()
        assertEquals(timetable, spec)
        assertEquals(1, timetable.version)
        assertEquals(1483, timetable.decision)
        assertEquals(120, timetable.minTurnaroundFloorSeconds)
        assertEquals("NAGOYA-WAVE1-TIMETABLE-OPERATIONS-SPEC", json["task"].text)
        assertEquals("nagoya_wave1_spec.json", json["spec"].text)
        assertEquals(listOf(1405, 1436, 1472, 1476), json["buildsOn"].items.map { it.int })
    }

    @Test
    fun everyLineAndPatternFieldByField() {
        val timetable = jsonTimetable()
        assertEquals(lineIDs, timetable.lines.map { it.id })
        assertEquals(lineIDs, Spec.lines.map { it.id })
        for ((a, b) in timetable.lines.zip(Spec.lines)) {
            assertEquals(b.id, a.patterns.map { it.id }, b.patterns.map { it.id })
            for ((p, q) in a.patterns.zip(b.patterns)) {
                assertEquals(q.id, p, q)
                assertEquals(q.id, b.id, q.lineID)
            }
            assertEquals(b.id, a, b)
        }
        assertEquals(timetable.meijoLoop, Spec.meijoLoop)
        assertEquals(timetable.airportExpress, Spec.airportExpress)
        assertEquals(timetable.transfers, Spec.transfers)
        assertEquals(timetable.shinkansen, Spec.shinkansen)
        assertEquals(timetable.pendingItems, Spec.pendingItems)
    }

    @Test
    fun theJSONsDerivedTablesAreRecomputed() {
        assertEquals(lineIDs, json["lines"].items.map { it["id"].text })
        for (line in json["lines"].items) {
            val id = line["id"].text
            val slowest = Spec.lineOperations(id)!!.slowestPattern!!
            val fleet = line["fleet"]
            assertEquals(id, fleet["basisPattern"].text, slowest.id)
            assertEquals(id, fleet["roundTripSeconds"].int, Spec.roundTripSeconds(slowest))
            for (period in Period.entries) {
                assertEquals(id, fleet[period.rawValue].int, Spec.fleet(id, period))
                assertEquals(id, line["departureTemplate"][period.rawValue].items.map { it.int }, Spec.departureTemplate(id, period))
            }
            assertEquals(id, line["nightStabling"]["consists"].int, Spec.nightStablingConsists(id))
            assertEquals(id, "pending", line["nightStabling"]["depot"].text)
            assertNull(id, line["nightStabling"]["trackCount"].intOrNull)
            assertEquals(id, "gameDefault", line["lateNightBasis"].text)
            assertEquals(id, if (id == "nagoyasubway:M") "loop" else "linear", line["topology"].text)
            for (pattern in line["patterns"].items) {
                val at = pattern["id"].text
                assertEquals(at, "pendingWave1Model", pattern["modelStatus"].text)
                assertEquals(at, if (at == "meitetsu:TA|musky") "spec" else "gameDefault", pattern["oneWayBasis"].text)
            }
        }
        assertTrue(json["pendingItems"].items.all { it["reason"].text.isNotEmpty() })
    }

    // Decision 1476

    @Test
    fun theTimetableAgreesWithTheWiringSpec() {
        assertEquals(emptyList<Problem>(), Spec.validateAgainstWiringSpec())
        for ((operations, line) in Spec.lines.zip(NagoyaWave1WiringSpec.lines)) {
            assertEquals(operations.id, line.id)
            assertEquals(
                line.id, line.service,
                NagoyaWave1Service(operations.peakTph, operations.peakHeadwayMin, operations.offpeakTph, operations.offpeakHeadwayMin),
            )
            assertEquals(line.id, (operations.offpeakTph + 1) / 2, operations.lateNightTph)
            assertEquals(line.id, line.gameServices.toSet(), operations.patterns.map { it.gameService }.toSet())
            val codes = line.stations.map { it.code }
            for (pattern in operations.patterns) {
                val positions = pattern.stops.map(codes::indexOf)
                assertFalse(pattern.id, -1 in positions)
                assertEquals(pattern.id, positions.sorted(), positions)
                assertTrue(pattern.id, codes.containsAll(pattern.partialStops))
            }
        }
    }

    @Test
    fun turnaroundsAndRunTimes() {
        for (line in Spec.lines) {
            assertTrue(line.id, line.minTurnaroundSeconds >= 120)
            val wiring = NagoyaWave1WiringSpec.lines.first { it.id == line.id }
            for (pattern in line.patterns) {
                val speed = pattern.planningSpeedKmh ?: continue
                assertEquals(pattern.id, Spec.oneWaySeconds(wiring.lengthKm, speed), pattern.oneWaySeconds)
            }
        }
        assertEquals(1_440, Spec.oneWaySeconds(lengthKm = 15.2, planningSpeedKmh = 38))
        assertEquals(5_282, Spec.oneWaySeconds(lengthKm = 102.7, planningSpeedKmh = 70))
    }

    // Consists

    @Test
    fun requiredActiveConsists() {
        val musky = pattern("meitetsu:TA|musky")
        assertEquals(2 * (1_680 + 300), Spec.roundTripSeconds(musky))
        assertEquals(3, Spec.requiredActiveConsists(musky, Period.OFFPEAK))
        assertNull(Spec.requiredActiveConsists(musky, Period.PEAK))
        assertEquals(0, Spec.requiredActiveConsists(musky, Period.LATE_NIGHT))

        val higashiyama = pattern("nagoyasubway:H|local")
        assertEquals(4_996, Spec.roundTripSeconds(higashiyama))
        assertEquals(28, Spec.requiredActiveConsists(higashiyama, Period.PEAK))
        assertEquals(14, Spec.requiredActiveConsists(higashiyama, Period.OFFPEAK))

        // The loop counts both ways round.
        val meijo = pattern("nagoyasubway:M|loop")
        assertEquals(2_970 + 120, Spec.roundTripSeconds(meijo))
        assertEquals(2 * 17, Spec.requiredActiveConsists(meijo, Period.PEAK))
        assertEquals(2 * 3, Spec.requiredActiveConsists(meijo, Period.LATE_NIGHT))

        // ceil(roundTripMinutes / headwayMinutes) with headway 60 / tph, in whole
        // numbers.
        for (line in Spec.lines) {
            for (pattern in line.patterns) {
                for (period in Period.entries) {
                    val tph = pattern.tph(period) ?: continue
                    val trip = Spec.roundTripSeconds(pattern)!!
                    val directions = if (line.id == "nagoyasubway:M") 2 else 1
                    assertEquals("${pattern.id} $period", directions * ((trip * tph + 3_599) / 3_600), Spec.requiredActiveConsists(pattern, period))
                }
            }
        }
        assertEquals(0L, Spec.ceilDiv(0, 3_600))
        assertEquals(1L, Spec.ceilDiv(3_600, 3_600))
        assertEquals(2L, Spec.ceilDiv(3_601, 3_600))
    }

    // Meijo loop

    @Test
    fun theMeijoLoopClosesBothWays() {
        val loop = Spec.meijoLoop
        assertEquals(NagoyaWave1WiringSpec.meijo.loopOrder, loop.clockwise)
        assertEquals(loop.clockwise.reversed(), loop.counterClockwise)
        for (direction in NagoyaWave1LoopDirection.entries) {
            val ring = loop.order(direction)
            assertEquals(direction.rawValue, "M01", ring.first())
            assertEquals(direction.rawValue, "M01", ring.last())
            assertEquals(direction.rawValue, 18, ring.size)
        }
        assertEquals("M01", loop.referenceStation)
        assertFalse(loop.meikoThroughRunningInWave1)
        assertEquals("右回り", NagoyaWave1LoopDirection.CLOCKWISE.nameJA)
        assertEquals("左回り", NagoyaWave1LoopDirection.COUNTER_CLOCKWISE.nameJA)
    }

    @Test
    fun loopDispatchIsOffsetBothWays() {
        val loop = json["meijoLoop"]
        assertEquals(loop["clockwiseJA"].text, NagoyaWave1LoopDirection.CLOCKWISE.nameJA)
        assertEquals(loop["counterClockwiseJA"].text, NagoyaWave1LoopDirection.COUNTER_CLOCKWISE.nameJA)
        assertEquals(loop["lapSeconds"].int, pattern("nagoyasubway:M|loop").oneWaySeconds)
        assertEquals(loop["recoverySecondsPerLap"].int, Spec.meijo.minTurnaroundSeconds)
        val expectedGap = mapOf(Period.PEAK to 94, Period.OFFPEAK to 300, Period.LATE_NIGHT to 600)
        for (period in Period.entries) {
            val dispatch = loop["dispatch"][period.rawValue]
            val clockwise = Spec.loopDispatchSchedule(NagoyaWave1LoopDirection.CLOCKWISE, period)
            val counter = Spec.loopDispatchSchedule(NagoyaWave1LoopDirection.COUNTER_CLOCKWISE, period)
            assertEquals(dispatch["tph"].int, Spec.meijo.tph(period))
            assertEquals(period.rawValue, dispatch["clockwise"].items.map { it.int }, clockwise)
            assertEquals(period.rawValue, dispatch["counterClockwise"].items.map { it.int }, counter)
            assertEquals(dispatch["tph"].int, clockwise.size)
            assertEquals(dispatch["tph"].int, counter.size)
            assertTrue(period.rawValue, clockwise.none { it in counter })
            assertTrue(period.rawValue, (clockwise + counter).all { it in 0 until 3_600 })
            assertEquals(clockwise.sorted(), clockwise)
            val gap = Spec.closestLoopDepartureGapSeconds(period)
            assertEquals(period.rawValue, expectedGap[period], gap)
            assertTrue(period.rawValue, gap >= Spec.meijoLoop.antiSimultaneousGuardSeconds)
        }
        assertEquals(3_600 / 38, Spec.loopDispatchSchedule(NagoyaWave1LoopDirection.COUNTER_CLOCKWISE, Period.PEAK).first())
    }

    // Airport express

    @Test
    fun theAirportExpressIsAStrictSubset() {
        val express = Spec.airportExpress
        val airport = NagoyaWave1Airport.chubuCentrair
        assertEquals(airport.railLine, express.lineID)
        assertEquals(airport.railStation, express.railStation)
        assertEquals(airport.iata, express.airportIATA)
        val musky = pattern(express.pattern)
        assertEquals("μSKY", musky.gameService)
        assertEquals(express.origin, musky.stops.first())
        assertEquals(express.railStation, musky.stops.last())
        assertEquals(airport.fastestRailToMeitetsuNagoyaMin * 60, musky.oneWaySeconds)
        assertNull(musky.planningSpeedKmh)
        for (id in express.strictSubsetOf) {
            val other = pattern(id)
            assertTrue(id, other.served.containsAll(musky.served) && other.served != musky.served)
            assertTrue(id, musky.oneWaySeconds < other.oneWaySeconds)
        }
        // Off the peak: μSKY 2, limited express 2, local 4 (the contract's
        // semi-express folded into the game's local).
        val line = Spec.lineOperations("meitetsu:TA")!!
        assertEquals(listOf(2, 2, 4), line.patterns.map { it.offpeakTph })
        assertEquals(line.offpeakTph, line.patterns.sumOf { it.offpeakTph!! })
        assertEquals(3, line.overtakes.size)
    }

    // Transfers

    @Test
    fun transferHubsAreTheNineInterchanges() {
        assertEquals(NagoyaWave1Interchange.wave1.map { it.id }, Spec.transfers.map { it.hub })
        assertEquals(listOf(15, 6, 1, 1, 1, 1, 0, 0, 0), Spec.transfers.map { it.pairs.size })
    }

    @Test
    fun transferBuffersAreSymmetric() {
        val lineOf = NagoyaWave1WiringSpec.lines.flatMap { line -> line.stations.map { it.code to line.id } }.toMap()
        for (hub in NagoyaWave1Interchange.wave1) {
            val lines = hub.members.map(lineOf::getValue)
            for (a in lines) {
                assertNull(hub.id, Spec.transferBufferSeconds(hub.id, a, a))
                for (b in lines) {
                    if (a == b) continue
                    val there = Spec.transferBufferSeconds(hub.id, a, b)
                    assertNotNull("${hub.id} $a→$b", there)
                    assertEquals("${hub.id} $a↔$b", there, Spec.transferBufferSeconds(hub.id, b, a))
                    assertTrue(there!! >= Spec.MIN_WALK_SECONDS)
                }
            }
        }
        assertEquals(120, Spec.transferBufferSeconds("nagoya", fromLine = "jrcentral:CA", toLine = "jrcentral:CF"))
        assertEquals(240, Spec.transferBufferSeconds("kanayama", fromLine = "nagoyasubway:M", toLine = "meitetsu:TA"))
        assertNull(Spec.transferBufferSeconds("sakae", fromLine = "nagoyasubway:H", toLine = "aonami:AN"))
        assertNull(Spec.transferBufferSeconds("nowhere", fromLine = "nagoyasubway:H", toLine = "nagoyasubway:M"))
    }

    @Test
    fun shinkansenWalksAndConnectionWindows() {
        val shinkansen = Spec.SHINKANSEN_SYSTEM
        assertEquals(180, Spec.transferBufferSeconds("nagoya", fromLine = "jrcentral:CA", toLine = shinkansen))
        assertEquals(420, Spec.transferBufferSeconds("nagoya", fromLine = shinkansen, toLine = "kintetsu:E"))
        assertEquals(180, Spec.transferBufferSeconds("toyohashi", fromLine = "jrcentral:CA", toLine = shinkansen))
        assertNull(Spec.transferBufferSeconds("kanayama", fromLine = "jrcentral:CA", toLine = shinkansen))
        // From the walk to the walk plus one gap of the train caught.
        assertEquals(300..660, Spec.connectionWindow("nagoya", "jrcentral:CA", "nagoyasubway:H", Period.OFFPEAK))
        assertEquals(420..1_020, Spec.connectionWindow("nagoya", "nagoyasubway:H", "aonami:AN", Period.PEAK))
        assertNull(Spec.connectionWindow("nagoya", "jrcentral:CA", shinkansen, Period.PEAK))
        assertEquals(listOf("のぞみ", "ひかり", "こだま"), Spec.shinkansen.services.map { it.name })
        assertFalse(Spec.shinkansen.inWave1)
    }

    @Test
    fun theShinkansenLeavesThroughTheGamesBorderPortals() {
        val nagoya = JapanCorridorRegionID.JP_NAGOYA
        for (id in Spec.shinkansen.portals) {
            val portal = JapanCorridorBorderPortalCatalog.portal(id)!!
            assertTrue(id, (portal.fromRegion == nagoya) != (portal.toRegion == nagoya))
            assertTrue(id, Spec.SHINKANSEN_SYSTEM in portal.systemIDs)
        }
        val touching = JapanCorridorBorderPortalCatalog.all.filter { it.fromRegion == nagoya || it.toRegion == nagoya }
        assertEquals(Spec.portalIDs.toSet(), touching.map { it.id }.toSet())
    }

    // Pending and Codable

    @Test
    fun thePendingLedgerFollowsTheData() {
        assertEquals(Spec.requiredPendingItems(spec), Spec.pendingItems)
        assertEquals(48, Spec.pendingItems.size)
        assertTrue(NagoyaWave1TimetablePendingItem("timetable", "departureSecondsByStation") in Spec.pendingItems)
        assertTrue(NagoyaWave1TimetablePendingItem("airportExpress", "flightBankWindows") in Spec.pendingItems)
        assertTrue(NagoyaWave1TimetablePendingItem("meijoLoop", "directionNames") in Spec.pendingItems)
        for (line in lineIDs) assertTrue(line, NagoyaWave1TimetablePendingItem(line, "nightStabling.depot") in Spec.pendingItems)
    }

    /**
     * Android stores and sends none of these, so there is no encoder: what iOS's
     * round trip holds is that equal data makes equal values, and that a raw value
     * names one case.
     */
    @Test
    fun codableRoundTrip() {
        val again = jsonTimetable()
        assertEquals(spec, again)
        assertEquals(spec.hashCode(), again.hashCode())
        assertNotEquals(spec, again.copy(version = 2))
        for (period in Period.entries) assertEquals(period, Period.entries.single { it.rawValue == period.rawValue })
        for (direction in NagoyaWave1LoopDirection.entries) {
            assertEquals(direction, NagoyaWave1LoopDirection.entries.single { it.rawValue == direction.rawValue })
        }
    }

    // Broken on purpose

    private fun problems(change: (NagoyaWave1Timetable) -> NagoyaWave1Timetable): List<Problem> = Spec.problems(change(spec))

    private fun NagoyaWave1Timetable.line(index: Int, change: (NagoyaWave1LineOperations) -> NagoyaWave1LineOperations) =
        copy(lines = lines.changing(index, change))

    private fun NagoyaWave1Timetable.pattern(line: Int, index: Int, change: (NagoyaWave1ServicePattern) -> NagoyaWave1ServicePattern) =
        line(line) { it.copy(patterns = it.patterns.changing(index, change)) }

    private fun NagoyaWave1Timetable.loop(change: (NagoyaWave1LoopOperations) -> NagoyaWave1LoopOperations) = copy(meijoLoop = change(meijoLoop))

    private fun NagoyaWave1Timetable.express(change: (NagoyaWave1AirportExpress) -> NagoyaWave1AirportExpress) =
        copy(airportExpress = change(airportExpress))

    private fun NagoyaWave1Timetable.hub(index: Int, change: (NagoyaWave1HubTransfers) -> NagoyaWave1HubTransfers) =
        copy(transfers = transfers.changing(index, change))

    private fun NagoyaWave1Timetable.link(change: (NagoyaWave1ShinkansenLink) -> NagoyaWave1ShinkansenLink) = copy(shinkansen = change(shinkansen))

    private fun assertFinds(found: List<Problem>, vararg expected: Problem) {
        for (problem in expected) assertTrue("$problem in $found", problem in found)
    }

    @Test
    fun aBadStationCode() {
        val found = problems { plan -> plan.pattern(0, 0) { it.copy(stops = it.stops.changing(1) { "NH35" }) } }
        assertFinds(found, Problem.Stop("meitetsu:TA|musky|NH35"))
    }

    @Test
    fun stopsOutOfOrder() {
        val found = problems { plan -> plan.pattern(1, 0) { it.copy(stops = listOf(it.stops[0], it.stops[2], it.stops[1]) + it.stops.drop(3)) } }
        assertEquals(listOf(Problem.Stop("jrcentral:CA|newrapid|order")), found)
    }

    @Test
    fun aPatternThatStopsShort() {
        assertFinds(problems { plan -> plan.pattern(3, 0) { it.copy(stops = it.stops.dropLast(1)) } }, Problem.Termini("kintetsu:E|express"))
    }

    @Test
    fun aLoopDirectionMissing() {
        val found = problems { plan -> plan.loop { it.copy(counterClockwise = emptyList()) } }
        assertEquals(listOf(Problem.Loop("counterClockwise"), Problem.Loop("counterClockwise|closed")), found)
    }

    @Test
    fun theMeikoLineStaysOut() {
        assertEquals(listOf(Problem.Loop("meiko")), problems { plan -> plan.loop { it.copy(meikoThroughRunningInWave1 = true) } })
    }

    @Test
    fun aGuardLongerThanThePeakGap() {
        val found = problems { plan -> plan.loop { it.copy(antiSimultaneousGuardSeconds = 120) } }
        assertEquals(listOf(Problem.LoopGuard("peak")), found)
    }

    @Test
    fun trainsAnHourThatDisagreeWithTheContract() {
        assertFinds(problems { plan -> plan.line(6) { it.copy(peakTph = 7) } }, Problem.Period("aonami:AN|peak"))
    }

    @Test
    fun theContractChangingUnderTheTimetable() {
        val wiring = NagoyaWave1WiringSpec.lines.changing(4) { it.copy(service = it.service.copy(offpeakTph = 12)) }
        assertEquals(listOf(Problem.Period("nagoyasubway:H|offpeak")), Spec.problems(spec, lines = wiring))
    }

    @Test
    fun aLateNightFigureOffTheRule() {
        assertFinds(problems { plan -> plan.line(4) { it.copy(lateNightTph = 6) } }, Problem.Period("nagoyasubway:H|lateNight"))
    }

    @Test
    fun aPatternSplitThatDoesNotAddUp() {
        assertEquals(listOf(Problem.Tph("meitetsu:TA|offpeak|sum")), problems { plan -> plan.pattern(0, 2) { it.copy(offpeakTph = 5) } })
    }

    @Test
    fun aTurnaroundUnderTwoMinutes() {
        assertEquals(listOf(Problem.Turnaround("aonami:AN")), problems { plan -> plan.line(6) { it.copy(minTurnaroundSeconds = 119) } })
    }

    @Test
    fun aRunTimeOffThePlanningSpeed() {
        assertEquals(listOf(Problem.OneWay("aonami:AN|local")), problems { plan -> plan.pattern(6, 0) { it.copy(oneWaySeconds = 1_400) } })
    }

    @Test
    fun aFormationTheLineDoesNotRun() {
        assertEquals(listOf(Problem.Stock("nagoyasubway:H|local")), problems { plan -> plan.pattern(4, 0) { it.copy(cars = 8) } })
    }

    @Test
    fun anAirportExpressThatIsNotASubset() {
        val found = problems { plan -> plan.pattern(0, 0) { it.copy(partialStops = it.partialStops + "TA03") } }
        assertEquals(listOf(Problem.Airport("subset|meitetsu:TA|ltdexp")), found)
    }

    @Test
    fun anOvertakeByASlowerTrain() {
        val found = problems { plan -> plan.pattern(2, 0) { it.copy(oneWaySeconds = 3_500) } }
        assertEquals(setOf(Problem.Overtake("jrcentral:CF|sectrapid>jrcentral:CF|local"), Problem.OneWay("jrcentral:CF|sectrapid")), found.toSet())
    }

    @Test
    fun aHubMissing() {
        assertFinds(problems { plan -> plan.copy(transfers = plan.transfers.filterIndexed { index, _ -> index != 2 }) }, Problem.Hub("set"))
    }

    @Test
    fun aHubPairMissing() {
        assertEquals(listOf(Problem.Hub("nagoya")), problems { plan -> plan.hub(0) { it.copy(pairs = it.pairs.dropLast(1)) } })
    }

    @Test
    fun aWalkTooShort() {
        val found = problems { plan -> plan.hub(4) { hub -> hub.copy(pairs = hub.pairs.changing(0) { it.copy(walkSeconds = 30) }) } }
        assertEquals(listOf(Problem.Transfer("chikusa|CF03-H12|walk")), found)
    }

    @Test
    fun aPortalMissingFromTheGame() {
        val portals = JapanCorridorBorderPortalCatalog.all.filter { it.id != "portal-tokaido-east" }
        assertEquals(listOf(Problem.Portal("portal-tokaido-east")), Spec.problems(spec, portals = portals))
    }

    @Test
    fun aPendingItemDropped() {
        assertEquals(listOf(Problem.Pending), problems { it.copy(pendingItems = it.pendingItems.dropLast(1)) })
    }

    @Test
    fun aLineMissing() {
        assertFinds(problems { it.copy(lines = it.lines.dropLast(1)) }, Problem.LineSet)
    }

    // endregion

    // region Part 2: the Swift source

    private fun swiftPattern(call: NagoyaWave1SwiftCall) = NagoyaWave1ServicePattern(
        id = call["id"] as String, gameService = call["gameService"] as String, stops = call["stops"].strings, partialStops = call["partialStops"].strings,
        peakTph = call["peakTph"]?.int, offpeakTph = call["offpeakTph"]?.int, lateNightTph = call["lateNightTph"]?.int,
        oneWaySeconds = call["oneWaySeconds"].int, planningSpeedKmh = call["planningSpeedKmh"]?.int,
        series = call["series"] as String, cars = call["cars"].int, modelKey = call["modelKey"] as String,
    )

    @Test
    fun theSwiftLinesAreTheseLines() {
        val names = NagoyaWave1Sources.swiftValue(swift, "static let lines").list.map { (it as SwiftName).name }
        assertEquals(listOf("meitetsuTA", "tokaido", "chuo", "kintetsuNagoya", "higashiyama", "meijo", "aonami"), names)
        assertEquals(names.size, Spec.lines.size)
        for ((name, line) in names.zip(Spec.lines)) {
            val call = NagoyaWave1Sources.swiftValue(swift, "static let $name") as NagoyaWave1SwiftCall
            val ios = NagoyaWave1LineOperations(
                id = call["id"] as String, peakTph = call["peakTph"].int, peakHeadwayMin = call["peakHeadwayMin"].double,
                offpeakTph = call["offpeakTph"].int, offpeakHeadwayMin = call["offpeakHeadwayMin"].double, lateNightTph = call["lateNightTph"].int,
                offpeakVerified = call["offpeakVerified"] as Boolean, minTurnaroundSeconds = call["minTurnaroundSeconds"].int,
                patterns = call["patterns"].calls.map(::swiftPattern),
                overtakes = call["overtakes"].calls.map { NagoyaWave1Overtake(it["faster"] as String, it["slower"] as String) },
            )
            assertEquals(name, ios, line)
        }
    }

    @Test
    fun theSwiftLoopAirportTransfersAndShinkansenAreThese() {
        val loop = NagoyaWave1Sources.swiftValue(swift, "static let meijoLoop") as NagoyaWave1SwiftCall
        val order = SwiftName("NagoyaWave1WiringSpec.meijo.loopOrder")
        assertEquals(order, loop["clockwise"])
        assertEquals(NagoyaWave1SwiftCall("Array", listOf(null to NagoyaWave1SwiftCall("${order.name}.reversed", emptyList()))), loop["counterClockwise"])
        assertEquals(
            NagoyaWave1LoopOperations(
                lineID = loop["lineID"] as String, referenceStation = loop["referenceStation"] as String,
                clockwise = NagoyaWave1WiringSpec.meijo.loopOrder, counterClockwise = NagoyaWave1WiringSpec.meijo.loopOrder.reversed(),
                antiSimultaneousGuardSeconds = loop["antiSimultaneousGuardSeconds"].int,
                meikoThroughRunningInWave1 = loop["meikoThroughRunningInWave1"] as Boolean,
            ),
            Spec.meijoLoop,
        )
        val express = NagoyaWave1Sources.swiftValue(swift, "static let airportExpress") as NagoyaWave1SwiftCall
        assertEquals(
            NagoyaWave1AirportExpress(
                lineID = express["lineID"] as String, pattern = express["pattern"] as String, origin = express["origin"] as String,
                railStation = express["railStation"] as String, airportIATA = express["airportIATA"] as String,
                strictSubsetOf = express["strictSubsetOf"].strings,
            ),
            Spec.airportExpress,
        )
        val transfers = NagoyaWave1Sources.swiftValue(swift, "static let transfers: [NagoyaWave1HubTransfers]").calls.map { hub ->
            NagoyaWave1HubTransfers(
                hub = hub["hub"] as String,
                pairs = hub["pairs"].calls.map { NagoyaWave1TransferPair(it.at(0) as String, it.at(1) as String, it["walkSeconds"].int) },
                external = hub["external"].calls.map {
                    NagoyaWave1ExternalTransfer(it["member"] as String, it["target"] as String, it["walkSeconds"]?.int, it["inWave1"] as Boolean)
                },
            )
        }
        assertEquals(transfers, Spec.transfers)
        val link = NagoyaWave1Sources.swiftValue(swift, "static let shinkansen") as NagoyaWave1SwiftCall
        assertEquals(
            NagoyaWave1ShinkansenLink(
                system = link["system"] as String, inWave1 = link["inWave1"] as Boolean, portals = link["portals"].strings,
                services = link["services"].calls.map {
                    NagoyaWave1ShinkansenService(it["name"] as String, it["stopsAt"].strings, it["partialStopsAt"].strings)
                },
            ),
            Spec.shinkansen,
        )
        val pending = NagoyaWave1Sources.swiftValue(swift, "static let pendingItems: [NagoyaWave1TimetablePendingItem]").calls
        assertEquals(pending.map { NagoyaWave1TimetablePendingItem(it.at(0) as String, it.at(1) as String) }, Spec.pendingItems)
        assertEquals(1, (NagoyaWave1Sources.swiftValue(swift, "static let timetable") as NagoyaWave1SwiftCall)["version"].int)
    }

    @Test
    fun theSwiftConstantsAreThese() {
        fun value(name: String) = NagoyaWave1Sources.swiftValue(swift, "static let $name")
        assertEquals(value("decision").int, Spec.DECISION)
        assertEquals(value("minTurnaroundFloorSeconds").int, Spec.MIN_TURNAROUND_FLOOR_SECONDS)
        assertEquals(value("minWalkSeconds").int, Spec.MIN_WALK_SECONDS)
        assertEquals(value("headwayToleranceMin").double, Spec.HEADWAY_TOLERANCE_MIN, 0.0)
        assertEquals(value("shinkansenSystem"), Spec.SHINKANSEN_SYSTEM)
        assertEquals(value("portalIDs").strings, Spec.portalIDs)
        assertEquals(value("shinkansenServices").strings, Spec.shinkansenServices)
        assertEquals(value("modelKeyPrefix"), Spec.MODEL_KEY_PREFIX)
    }

    @Test
    fun theSwiftEnumsAndStructsAreThese() {
        fun cases(name: String) = NagoyaWave1Sources.enumCases(swift, name)
        assertEquals(cases("NagoyaWave1ServicePeriod"), Period.entries.map { it.name to it.rawValue })
        assertEquals(cases("NagoyaWave1LoopDirection"), NagoyaWave1LoopDirection.entries.map { it.name to it.rawValue })
        val names = Regex("""case \.(\w+): "([^"]+)"""").findAll(swift.substringAfter("var nameJA: String {").substringBefore("\n    }\n"))
            .map { NagoyaWave1Sources.upper(it.groupValues[1]) to it.groupValues[2] }.toList()
        assertEquals(names, NagoyaWave1LoopDirection.entries.map { it.name to it.nameJA })
        val kinds = cases("NagoyaWave1TimetableProblem").map { it.first }
        assertEquals(kinds, NagoyaWave1Sources.problemKinds(Problem::class.java, inOrderOf = kinds))

        val structs = NagoyaWave1Sources.structs(swift)
        assertEquals(12, structs.size)
        for ((name, fields) in structs) assertEquals(name, fields, NagoyaWave1Sources.fields(Class.forName("${javaClass.packageName}.$name")))
    }

    @Test
    fun theSwiftFunctionsAreThese() {
        val body = swift.substringAfter("enum NagoyaWave1TimetableSpec {")
        val ios = Regex("""(?m)^ {4}static func (\w+)""").findAll(body).map { it.groupValues[1] }.toList()
        val here = Spec::class.java.declaredMethods
            .filter { Modifier.isPublic(it.modifiers) && "$" !in it.name && !it.name.startsWith("get") }.map { it.name }
        assertEquals(ios.sorted(), here.sorted())
        assertEquals(20, ios.size)
    }

    /** The two border portals the plan leaves through, as GameCore has them. */
    @Test
    fun thePortalsAreGameCores() {
        val catalog = NagoyaWave1Sources.text("Sources/GameCore/World/MultiRegionContracts.swift")
        for (id in Spec.portalIDs) {
            val row = Regex("""(?s)portal\("$id", \.(\w+), \.(\w+), .*?\[([^\]]*)\]""").find(catalog)!!.groupValues
            val portal = JapanCorridorBorderPortalCatalog.portal(id)!!
            assertEquals(id, NagoyaWave1Sources.upper(row[1]), portal.fromRegion.name)
            assertEquals(id, NagoyaWave1Sources.upper(row[2]), portal.toRegion.name)
            assertEquals(id, row[3].split(", ").map { it.trim('"') }, portal.systemIDs)
        }
    }

    @Test
    fun everyIosTestIsHereByItsName() {
        NagoyaWave1Sources.assertMirrors(36, "Tests/GamePresentationStandaloneTests/NagoyaWave1TimetableTests.swift", javaClass)
    }

    /**
     * Drift lock on iOS's Swift source (comments and whitespace stripped). Red when
     * iOS changes a rule: port the change to Kotlin first, then update the digest.
     */
    @Test
    fun theSwiftSourceIsTheOnePorted() {
        assertEquals("d75256be6869ecfd", NagoyaWave1Sources.digest(swift))
    }

    // endregion

    // region Part 3: broken on purpose, until every kind of problem was found

    @Test
    fun everyKindOfProblemIsFound() {
        val broken: List<Pair<(NagoyaWave1Timetable) -> NagoyaWave1Timetable, Problem>> = listOf(
            // The whole.
            change { it.copy(version = 2) } to Problem.Header("version"),
            change { it.copy(decision = 1405) } to Problem.Header("version"),
            change { it.copy(minTurnaroundFloorSeconds = 60) } to Problem.Header("minTurnaroundFloorSeconds"),
            change { it.copy(lines = it.lines.reversed()) } to Problem.LineSet,
            change { it.copy(pendingItems = it.pendingItems.reversed()) } to Problem.Pending,
            change { plan -> plan.line(0) { it.copy(offpeakVerified = false) } } to Problem.Pending,
            // Periods.
            change { plan -> plan.line(6) { it.copy(peakHeadwayMin = 10.1) } } to Problem.Period("aonami:AN|peak"),
            change { plan -> plan.line(6) { it.copy(offpeakTph = 5) } } to Problem.Period("aonami:AN|offpeak"),
            change { plan -> plan.line(6) { it.copy(offpeakHeadwayMin = 14.0) } } to Problem.Period("aonami:AN|offpeakHeadway"),
            change { plan -> plan.line(6) { it.copy(peakTph = 0) } } to Problem.Period("aonami:AN|peakHeadway"),
            change { plan -> plan.line(6) { it.copy(offpeakTph = 0, lateNightTph = 0) } } to Problem.Period("aonami:AN|lateNight"),
            // Patterns.
            change { plan -> plan.pattern(6, 0) { it.copy(gameService = "快速") } } to Problem.PatternSet("aonami:AN"),
            change { plan -> plan.line(6) { it.copy(patterns = it.patterns + it.patterns) } } to Problem.PatternSet("aonami:AN"),
            change { plan -> plan.pattern(6, 0) { it.copy(id = "kintetsu:E|local") } } to Problem.PatternSet("aonami:AN"),
            change { plan -> plan.pattern(6, 0) { it.copy(partialStops = listOf("AN99")) } } to Problem.Stop("aonami:AN|local|AN99"),
            change { plan -> plan.pattern(6, 0) { it.copy(partialStops = listOf("AN02")) } } to Problem.Stop("aonami:AN|local|partial"),
            change { plan -> plan.pattern(6, 0) { it.copy(stops = it.stops + it.stops.last()) } } to Problem.Stop("aonami:AN|local|order"),
            change { plan -> plan.pattern(6, 0) { it.copy(stops = emptyList()) } } to Problem.Termini("aonami:AN|local"),
            change { plan -> plan.pattern(5, 0) { it.copy(stops = it.stops - "M18") } } to Problem.Termini("nagoyasubway:M|loop"),
            change { plan -> plan.pattern(5, 0) { it.copy(partialStops = listOf("M18")) } } to Problem.Termini("nagoyasubway:M|loop"),
            change { plan -> plan.pattern(6, 0) { it.copy(peakTph = -1) } } to Problem.Tph("aonami:AN|local|peak"),
            change { plan -> plan.pattern(6, 0) { it.copy(peakTph = null) } } to Problem.Tph("aonami:AN|peak"),
            change { plan -> plan.pattern(0, 0) { it.copy(lateNightTph = null) } } to Problem.Tph("meitetsu:TA|lateNight"),
            change { plan -> plan.pattern(6, 0) { it.copy(planningSpeedKmh = 0) } } to Problem.OneWay("aonami:AN|local"),
            change { plan -> plan.pattern(6, 0) { it.copy(planningSpeedKmh = null) } } to Problem.OneWay("aonami:AN|local"),
            change { plan -> plan.pattern(6, 0) { it.copy(series = "2000形") } } to Problem.Stock("aonami:AN|local"),
            change { plan -> plan.pattern(6, 0) { it.copy(modelKey = "aonami-1000") } } to Problem.Stock("aonami:AN|local"),
            // Turnarounds: under the plan's own floor too.
            change { plan -> plan.copy(minTurnaroundFloorSeconds = 200) } to Problem.Turnaround("aonami:AN"),
            // Overtakes.
            change { plan -> plan.line(2) { it.copy(overtakes = listOf(NagoyaWave1Overtake("a", "b"))) } } to Problem.Overtake("a>b"),
            change { plan -> plan.line(2) { line -> line.copy(overtakes = line.overtakes.map { NagoyaWave1Overtake(it.slower, it.faster) }) } } to
                Problem.Overtake("jrcentral:CF|local>jrcentral:CF|sectrapid"),
            // The loop.
            change { plan -> plan.loop { it.copy(lineID = "aonami:AN") } } to Problem.Loop("line"),
            change { plan -> plan.loop { it.copy(lineID = "nowhere") } } to Problem.Loop("line"),
            change { plan -> plan.loop { it.copy(clockwise = it.clockwise.dropLast(1)) } } to Problem.Loop("clockwise|closed"),
            change { plan -> plan.loop { it.copy(clockwise = it.counterClockwise) } } to Problem.Loop("clockwise"),
            change { plan -> plan.loop { it.copy(referenceStation = "M05") } } to Problem.Loop("referenceStation"),
            change { plan -> plan.loop { it.copy(antiSimultaneousGuardSeconds = 59) } } to Problem.LoopGuard("guard"),
            change { plan -> plan.loop { it.copy(antiSimultaneousGuardSeconds = 301) } } to Problem.LoopGuard("offpeak"),
            change { plan -> plan.line(5) { it.copy(lateNightTph = 0) } } to Problem.LoopGuard("lateNight"),
            // The airport express.
            change { plan -> plan.express { it.copy(airportIATA = "HND") } } to Problem.Airport("line"),
            change { plan -> plan.express { it.copy(pattern = "meitetsu:TA|x") } } to Problem.Airport("line"),
            change { plan -> plan.express { it.copy(railStation = "TA23") } } to Problem.Airport("line"),
            change { plan -> plan.express { it.copy(lineID = "aonami:AN") } } to Problem.Airport("line"),
            change { plan -> plan.express { it.copy(origin = "NH34") } } to Problem.Airport("ends"),
            change { plan -> plan.express { it.copy(strictSubsetOf = listOf("meitetsu:TA|local")) } } to Problem.Airport("strictSubsetOf"),
            change { plan -> plan.pattern(0, 0) { it.copy(oneWaySeconds = 1_700) } } to Problem.Airport("oneWay"),
            // Transfers.
            change { plan -> plan.hub(2) { it.copy(pairs = it.pairs + it.pairs) } } to Problem.Hub("sakae"),
            change { plan -> plan.hub(2) { hub -> hub.copy(pairs = hub.pairs.map { it.copy(b = "M99") }) } } to Problem.Transfer("sakae|H10-M99"),
            change { plan -> plan.hub(2) { hub -> hub.copy(pairs = hub.pairs.map { it.copy(b = "H10") }) } } to Problem.Transfer("sakae|H10-H10"),
            change { plan -> plan.hub(8) { hub -> hub.copy(external = hub.external.map { it.copy(member = "CA47") }) } } to
                Problem.Transfer("toyohashi|tokaidoshinkansen"),
            change { plan -> plan.hub(8) { hub -> hub.copy(external = hub.external.map { it.copy(inWave1 = true) }) } } to
                Problem.Transfer("toyohashi|tokaidoshinkansen"),
            change { plan -> plan.hub(8) { hub -> hub.copy(external = hub.external.map { it.copy(walkSeconds = 59) }) } } to
                Problem.Transfer("toyohashi|tokaidoshinkansen|walk"),
            // The Shinkansen.
            change { plan -> plan.link { it.copy(system = "sanyoshinkansen") } } to Problem.Portal("system"),
            change { plan -> plan.link { it.copy(inWave1 = true) } } to Problem.Portal("system"),
            change { plan -> plan.link { it.copy(portals = it.portals.take(1)) } } to Problem.Portal("set"),
            change { plan -> plan.link { it.copy(portals = it.portals + "portal-kanmon") } } to Problem.Portal("portal-kanmon"),
            change { plan -> plan.link { it.copy(services = it.services.reversed()) } } to Problem.Portal("services"),
            change { plan -> plan.link { link -> link.copy(services = link.services.map { it.copy(partialStopsAt = listOf("gifu")) }) } } to
                Problem.Portal("こだま|gifu"),
        )
        for ((change, expected) in broken) {
            val found = problems(change)
            assertFinds(found, expected)
            assertEquals("each problem once", found.distinct(), found)
        }
        val kinds = Problem::class.java.declaredClasses.map { it.simpleName }.toSet()
        assertEquals(18, kinds.size)
        assertEquals(kinds, broken.map { it.second.javaClass.simpleName }.toSet())
    }

    private fun change(change: (NagoyaWave1Timetable) -> NagoyaWave1Timetable) = change

    /** The other sides of the comparison changing: interchanges, airport, portals. */
    @Test
    fun theSpecsUnderTheTimetableChanging() {
        val hubs = NagoyaWave1Interchange.wave1
        assertEquals(listOf(Problem.Hub("sakae")), Spec.problems(spec, interchanges = hubs.changing(2) { it.copy(members = it.members + "M06") }))
        assertFinds(Spec.problems(spec, interchanges = hubs.dropLast(1)), Problem.Hub("set"))
        val slower = NagoyaWave1Airport.chubuCentrair.copy(fastestRailToMeitetsuNagoyaMin = 30)
        assertEquals(listOf(Problem.OneWay("meitetsu:TA|musky"), Problem.Airport("oneWay")), Spec.problems(spec, airport = slower))
        val elsewhere = JapanCorridorBorderPortalCatalog.all.map {
            if (it.id == "portal-tokaido-east") it.copy(fromRegion = JapanCorridorRegionID.JP_KANSAI) else it.copy(systemIDs = listOf("jrcentral"))
        }
        assertEquals(Spec.portalIDs.map(Problem::Portal), Spec.problems(spec, portals = elsewhere))
    }

    /** Where Swift's `Int` has 64 bits, so do the sums here. */
    @Test
    fun arithmeticAtTheEdges() {
        assertEquals("the product is past 32 bits", 36_000, Spec.oneWaySeconds(lengthKm = 600.0, planningSpeedKmh = 60))
        assertThrows(ArithmeticException::class.java) { Spec.oneWaySeconds(lengthKm = 1e9, planningSpeedKmh = 1) }
        assertEquals(listOf(3, 1), listOf(5, 1).map(Spec::lateNightTph))
        assertEquals(emptyList<Int>(), Spec.evenDepartures(0))
        assertEquals(emptyList<Int>(), Spec.evenDepartures(-1))
        assertEquals(listOf(10, 1_210, 2_410), Spec.evenDepartures(3, phaseSeconds = 10))
        assertEquals(listOf(0, 514, 1_028, 1_542, 2_057, 2_571, 3_085), Spec.evenDepartures(7))
        assertEquals(0, Spec.loopPhaseSeconds(0))
        assertEquals(94, Spec.loopPhaseSeconds(19))
        assertEquals(20, Spec.circularGapSeconds(3_590, 10))
        assertEquals(0, Spec.circularGapSeconds(0, 3_600))
        assertEquals(1_800, Spec.circularGapSeconds(1_800, 0))
    }

    @Test
    fun whatIsNotInWaveOneHasNoAnswer() {
        assertNull(Spec.lineOperations("nowhere"))
        assertEquals(emptyList<NagoyaWave1ServicePattern>(), Spec.servicePatterns("nowhere"))
        assertEquals(Spec.meitetsuTA.patterns, Spec.servicePatterns("meitetsu:TA"))
        assertNull(Spec.fleet("nowhere", Period.PEAK))
        assertNull(Spec.nightStablingConsists("nowhere"))
        assertEquals(emptyList<Int>(), Spec.departureTemplate("nowhere", Period.PEAK))
        val stranger = pattern("aonami:AN|local").copy(id = "nowhere|local")
        assertNull(Spec.roundTripSeconds(stranger))
        assertNull(Spec.requiredActiveConsists(stranger, Period.PEAK))
        assertNull(Spec.connectionWindow("sakae", "nagoyasubway:H", "aonami:AN", Period.PEAK))
        assertNull(Spec.lines.first().copy(patterns = emptyList()).slowestPattern)
        assertEquals("|", stranger.copy(id = "|").lineID)
    }

    // endregion
}
