package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.lang.reflect.Modifier
import java.math.BigDecimal
import java.math.RoundingMode

/**
 * Decision 2110: Android 1:1 port of iOS decision 1485
 * (`Tests/GamePresentationStandaloneTests/ShinkansenFleetDepotTests.swift`)
 * plus cross-platform drift-lock checks reading `ShinkansenFleetDepotSpec.swift`,
 * `MultiRegionContracts.swift`, the 7 `Map3D*.swift` Shinkansen models, and
 * `tools/japan-corridor/shinkansen_fleet_depot_spec.json`.
 */
class ShinkansenFleetDepotSpecTest {
    private val spec = ShinkansenFleetDepotSpec.STANDARD

    // Contract JSON reader (StyleJson, zero org.json).

    @Suppress("UNCHECKED_CAST")
    private fun loadContract(): Map<String, Any?> {
        val text = StringsAndWiringTestSources
            .repositoryFile("tools/japan-corridor/shinkansen_fleet_depot_spec.json")
            .readText()
        return StyleJson.parse(text) as Map<String, Any?>
    }

    @Suppress("UNCHECKED_CAST")
    private fun obj(value: Any?): Map<String, Any?> = value as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun objList(value: Any?): List<Map<String, Any?>> = value as List<Map<String, Any?>>

    @Suppress("UNCHECKED_CAST")
    private fun strList(value: Any?): List<String> = value as List<String>

    private fun intVal(value: Any?): Int = (value as StyleJsonNumber).text.toInt()

    private fun optIntVal(value: Any?): Int? = (value as? StyleJsonNumber)?.text?.toInt()

    private fun doubleVal(value: Any?): Double = (value as StyleJsonNumber).text.toDouble()

    private fun intList(value: Any?): List<Int> = (value as List<*>).map { intVal(it) }

    private fun optIntList(value: Any?): List<Int>? = (value as? List<*>)?.map { intVal(it) }

    private fun minutes(clock: String): Int {
        val parts = clock.split(":").mapNotNull { it.toIntOrNull() }
        return if (parts.size == 2) parts[0] * 60 + parts[1] else -1
    }

    private fun demands(rows: List<Map<String, Any?>>): List<ShinkansenStablingDemand> =
        rows.map { ShinkansenStablingDemand(it["formation"] as String, intVal(it["sets"])) }

    private fun sectionEnum(raw: Any?): ShinkansenCorridorSection =
        checkNotNull(ShinkansenCorridorSection.fromRaw(raw as String)) { "Unknown section $raw" }

    private fun regionEnum(raw: Any?): Map3DCorridorRegion =
        checkNotNull(shinkansenRegionFromRaw(raw as String)) { "Unknown region $raw" }

    // Row by row (ported 1:1 from ShinkansenFleetDepotTests.swift)

    @Test
    fun headerAndPlatformsMatchContract() {
        val contract = loadContract()
        assertEquals(1485, intVal(contract["decision"]))
        assertEquals("SHINKANSEN-FLEET-DEPOT-OPERATIONS-SPEC", contract["task"])
        val electrification = obj(contract["electrification"])
        assertEquals(spec.gaugeMillimetres, intVal(electrification["gaugeMm"]))
        assertEquals("AC 25 kV 60 Hz", electrification["power"])
        val requirements = objList(contract["platformRequirementM"]).map {
            ShinkansenPlatformRequirement(intVal(it["cars"]), intVal(it["meters"]))
        }
        assertEquals(spec.platformRequirements, requirements)
        assertEquals(spec.tokaidoUniformCars, intVal(contract["tokaidoUniformCars"]))
    }

    @Test
    fun sectionsMatchContract() {
        val rows = objList(loadContract()["sections"]).map { row ->
            ShinkansenSectionSpec(
                id = sectionEnum(row["id"]),
                nameJA = row["nameJA"] as String,
                systemID = row["systemID"] as String,
                network = row["network"] as String?,
                endsJA = strList(row["endsJA"]),
                regions = strList(row["regions"]).map(::regionEnum),
                maxKmh = intVal(row["maxKmh"]),
                platformCars = intVal(row["platformCars"]),
                allowedCars = intList(row["allowedCars"]),
                portalIDs = strList(row["portals"]),
            )
        }
        assertEquals(spec.sections, rows)
    }

    @Test
    fun formationsMatchContract() {
        val rows = objList(loadContract()["formations"]).map { row ->
            val rawModel = obj(row["model"])
            val model = if (rawModel["status"] == "in-game") {
                ShinkansenModelAssignment.InGame(key = rawModel["key"] as? String ?: "")
            } else {
                ShinkansenModelAssignment.PendingNewModel(
                    proposedKey = rawModel["proposedKey"] as? String ?: "",
                    standInKey = rawModel["standInKey"] as? String,
                )
            }
            val lengthDm = BigDecimal(doubleVal(row["lengthM"]) * 10.0).setScale(0, RoundingMode.HALF_UP).intValueExact()
            ShinkansenFormationSpec(
                id = row["id"] as String,
                series = row["series"] as String,
                cars = intVal(row["cars"]),
                lengthDecimetres = lengthDm,
                topKmh = intVal(row["topKmh"]),
                speeds = objList(row["speeds"]).map {
                    ShinkansenSectionSpeed(sectionEnum(it["section"]), intVal(it["kmh"]))
                },
                services = strList(row["services"]),
                operatorsJA = strList(row["operatorsJA"]),
                model = model,
            )
        }
        assertEquals(spec.formations, rows)
    }

    @Test
    fun portalsAndDepotsMatchContract() {
        val contract = loadContract()
        val portals = objList(contract["portals"]).map { row ->
            ShinkansenPortalRule(
                portalID = row["id"] as String,
                section = sectionEnum(row["section"]),
                fromRegion = regionEnum(row["from"]),
                toRegion = regionEnum(row["to"]),
                handoverKmh = intVal(row["handoverKmh"]),
            )
        }
        assertEquals(spec.portals, portals)
        val depots = objList(contract["depots"]).map { depot ->
            ShinkansenDepotSpec(
                id = depot["id"] as String,
                nameJA = depot["nameJA"] as String,
                operatorJA = depot["operatorJA"] as String,
                region = regionEnum(depot["region"]),
                sections = strList(depot["sections"]).map(::sectionEnum),
                accessJA = depot["accessJA"] as String,
                trackGroups = objList(depot["trackGroups"]).map { g ->
                    ShinkansenTrackGroup(
                        id = g["id"] as String,
                        kind = checkNotNull(ShinkansenTrackGroupKind.fromRaw(g["kind"] as String)),
                        maxCars = optIntVal(g["maxCars"]),
                        tracks = optIntVal(g["tracks"]),
                        trackNumbers = optIntList(g["trackNumbers"]),
                        source = checkNotNull(ShinkansenTrackCountSource.fromRaw(g["trackCountSource"] as String)),
                    )
                },
            )
        }
        assertEquals(spec.depots, depots)
    }

    @Test
    fun overnightAndPendingMatchContract() {
        val contract = loadContract()
        val overnight = obj(contract["overnight"])
        assertEquals("game-baseline", overnight["basis"])
        val lastIn = obj(overnight["lastInboundWindow"])
        val firstOut = obj(overnight["firstOutboundWindow"])
        assertEquals(spec.lastInboundWindow.startMinute, minutes(lastIn["start"] as String))
        assertEquals(spec.lastInboundWindow.endMinute, minutes(lastIn["end"] as String))
        assertEquals(spec.firstOutboundWindow.startMinute, minutes(firstOut["start"] as String))
        assertEquals(spec.firstOutboundWindow.endMinute, minutes(firstOut["end"] as String))
        val nights = objList(overnight["depots"]).map { row ->
            ShinkansenOvernightBalance(
                depotID = row["depot"] as String,
                expected = checkNotNull(ShinkansenBalanceExpectation.fromRaw(row["expected"] as String)),
                lastInbound = demands(objList(row["lastInbound"])),
                firstOutbound = demands(objList(row["firstOutbound"])),
            )
        }
        assertEquals(spec.overnight, nights)
        val pendingRows = objList(contract["pendingItems"])
        assertEquals(
            spec.pendingItems,
            pendingRows.map { ShinkansenPendingItem(it["id"] as String, it["scope"] as String) },
        )
        assertTrue(pendingRows.all { (it["detail"] as String).isNotEmpty() })
    }

    @Test
    fun invariantsHold() {
        assertEquals(emptyList<String>(), spec.validateAllInvariants())
    }

    // Sections and regions

    @Test
    fun tokaidoRunsOnlySixteenCars() {
        assertEquals(listOf(16), spec.section(ShinkansenCorridorSection.TOKAIDO)?.allowedCars)
        for (formation in spec.formations) {
            assertEquals(
                formation.id,
                formation.cars == 16,
                spec.canOperate(formation.id, onSection = ShinkansenCorridorSection.TOKAIDO),
            )
        }
        assertTrue(spec.canOperate("n700s-16", inRegion = Map3DCorridorRegion.JP_TOKYO))
        assertFalse(spec.canOperate("n700-7000-8000", inRegion = Map3DCorridorRegion.JP_TOKYO))
        assertFalse(spec.canOperate("n700-7000-8000", inRegion = Map3DCorridorRegion.JP_NAGOYA))
        assertFalse(spec.canOperate("500-v", inRegion = Map3DCorridorRegion.JP_NAGOYA))
        assertEquals(285, spec.maxSpeedKmh("n700s-16", inRegion = Map3DCorridorRegion.JP_TOKYO))
        assertEquals(285, spec.maxSpeedKmh("n700a-16", inRegion = Map3DCorridorRegion.JP_NAGOYA))
        assertEquals(300, spec.maxSpeedKmh("n700s-16", inRegion = Map3DCorridorRegion.JP_SANYO))
    }

    @Test
    fun sanyoAndKyushuTakeEightCars() {
        for (id in listOf("n700-7000-8000", "700-7000", "500-v")) {
            assertTrue(id, spec.canOperate(id, onSection = ShinkansenCorridorSection.SANYO))
            assertTrue(id, spec.canOperate(id, inRegion = Map3DCorridorRegion.JP_KANSAI))
            assertTrue(id, spec.canOperate(id, inRegion = Map3DCorridorRegion.JP_SANYO))
            assertTrue(id, spec.canOperate(id, inRegion = Map3DCorridorRegion.FUKUOKA))
        }
        assertTrue(spec.canOperate("n700-7000-8000", onSection = ShinkansenCorridorSection.KYUSHU))
        assertFalse(spec.canOperate("700-7000", onSection = ShinkansenCorridorSection.KYUSHU))
        assertFalse(spec.canOperate("500-v", onSection = ShinkansenCorridorSection.KYUSHU))
        assertFalse(spec.canOperate("n700s-16", onSection = ShinkansenCorridorSection.KYUSHU))
        assertFalse(spec.canOperate("n700a-16", onSection = ShinkansenCorridorSection.KYUSHU))
        assertEquals(300, spec.maxSpeedKmh("n700-7000-8000", inRegion = Map3DCorridorRegion.FUKUOKA))
        assertEquals(285, spec.maxSpeedKmh("700-7000", inRegion = Map3DCorridorRegion.JP_SANYO))
        assertEquals(285, spec.maxSpeedKmh("500-v", inRegion = Map3DCorridorRegion.JP_SANYO))
        assertNull(spec.maxSpeedKmh("500-v", inRegion = Map3DCorridorRegion.JP_TOKYO))
        assertNull(spec.maxSpeedKmh("no-such-set", inRegion = Map3DCorridorRegion.JP_SANYO))
    }

    @Test
    fun nishiKyushuRunsItsOwnSixCars() {
        assertTrue(spec.canOperate("n700s-8000-kamome", onSection = ShinkansenCorridorSection.NISHI_KYUSHU))
        for (section in listOf(
            ShinkansenCorridorSection.TOKAIDO,
            ShinkansenCorridorSection.SANYO,
            ShinkansenCorridorSection.KYUSHU,
        )) {
            assertFalse(section.rawValue, spec.canOperate("n700s-8000-kamome", onSection = section))
        }
        assertFalse(spec.canOperate("800-6", onSection = ShinkansenCorridorSection.NISHI_KYUSHU))
        assertEquals(260, spec.maxSpeedKmh("n700s-8000-kamome", inRegion = Map3DCorridorRegion.FUKUOKA))
        assertNull(spec.maxSpeedKmh("n700s-8000-kamome", inRegion = Map3DCorridorRegion.JP_SANYO))
        assertTrue(spec.canStable("n700s-8000-kamome", inTrackGroup = "omura-stabling"))
        assertFalse(spec.canStable("n700s-8000-kamome", inTrackGroup = "hakata-arrival"))
    }

    @Test
    fun modelsAreTheGamesOwn() {
        fun swiftModelKey(file: String): String {
            val text = swift("Sources/GamePresentation/$file.swift")
            return Regex("""public static let key = "(\w+)"""").find(text)!!.groupValues[1]
        }

        fun swiftModelCars(file: String): Int {
            val text = swift("Sources/GamePresentation/$file.swift")
            return Regex("""public static let cars = (\d+)""").find(text)!!.groupValues[1].toInt()
        }

        val n700sKey = swiftModelKey("Map3DN700S")
        val n700aKey = swiftModelKey("Map3DN700A")
        val kyushuN700Key = swiftModelKey("Map3DKyushuN700")
        val shinkansen500Key = swiftModelKey("Map3DShinkansen500")
        val kamomeKey = swiftModelKey("Map3DN700SKamome")
        val kyushu800Key = swiftModelKey("Map3DKyushu800")
        val series700Key = swiftModelKey("Map3DSeries700")

        assertEquals(
            setOf(n700sKey, n700aKey, kyushuN700Key, shinkansen500Key, kamomeKey, kyushu800Key, series700Key),
            ShinkansenFleetDepotSpec.KNOWN_MODEL_KEYS,
        )
        assertEquals(ShinkansenModelAssignment.InGame(n700sKey), spec.formation("n700s-16")?.model)
        assertEquals(ShinkansenModelAssignment.InGame(kyushuN700Key), spec.formation("n700-7000-8000")?.model)
        assertEquals(ShinkansenModelAssignment.InGame(shinkansen500Key), spec.formation("500-v")?.model)
        assertEquals(ShinkansenModelAssignment.InGame(kamomeKey), spec.formation("n700s-8000-kamome")?.model)
        assertEquals(ShinkansenModelAssignment.InGame(kyushu800Key), spec.formation("800-6")?.model)
        assertEquals(ShinkansenModelAssignment.InGame(n700aKey), spec.formation("n700a-16")?.model)
        assertEquals(n700aKey, spec.formation("n700a-16")?.model?.drawnKey)
        assertEquals(series700Key, spec.formation("700-7000")?.model?.drawnKey)
        assertEquals(swiftModelCars("Map3DN700A"), spec.formation("n700a-16")?.cars)
        assertEquals(swiftModelCars("Map3DKyushuN700"), spec.formation("n700-7000-8000")?.cars)
        assertEquals(swiftModelCars("Map3DShinkansen500"), spec.formation("500-v")?.cars)
        assertEquals(swiftModelCars("Map3DN700SKamome"), spec.formation("n700s-8000-kamome")?.cars)
        assertEquals(swiftModelCars("Map3DKyushu800"), spec.formation("800-6")?.cars)
    }

    // Portals

    @Test
    fun fourShinkansenPortalsOfTheCatalog() {
        val ids = listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon")
        assertEquals(ids, spec.portals.map { it.portalID })
        for (rule in spec.portals) {
            val portal = ShinkansenBorderPortalCatalog.portal(rule.portalID)
            assertEquals(rule.portalID, rule.fromRegion, portal?.fromRegion)
            assertEquals(rule.portalID, rule.toRegion, portal?.toRegion)
            assertEquals(rule.portalID, rule.handoverKmh, portal?.handoverSpeedLimitKmh)
        }
        assertEquals(285, spec.handoverSpeedKmh("n700s-16", "portal-tokaido-east"))
        assertEquals(285, spec.handoverSpeedKmh("n700s-16", "portal-tokaido-central"))
        assertEquals(275, spec.handoverSpeedKmh("n700s-16", "portal-sanyo-kansai"))
        assertEquals(300, spec.handoverSpeedKmh("n700s-16", "portal-kanmon"))
        assertEquals(300, spec.handoverSpeedKmh("n700-7000-8000", "portal-kanmon"))
        assertEquals(285, spec.handoverSpeedKmh("500-v", "portal-kanmon"))
        assertEquals(275, spec.handoverSpeedKmh("700-7000", "portal-sanyo-kansai"))
        assertTrue(spec.canCross("n700-7000-8000", "portal-sanyo-kansai"))
        assertFalse(spec.canCross("n700-7000-8000", "portal-tokaido-central"))
        assertFalse(spec.canCross("n700-7000-8000", "portal-tokaido-east"))
        assertFalse(spec.canCross("n700s-16", "portal-hokuriku-south"))
        assertFalse(spec.canCross("n700s-16", "portal-nowhere"))
    }

    @Test
    fun forbiddenRunsCrossingsAndStablingOfTheContract() {
        val forbidden = obj(loadContract()["forbidden"])
        val runs = objList(forbidden["runs"])
        assertFalse(runs.isEmpty())
        for (run in runs) {
            val formation = run["formation"] as String
            val reason = run["reason"] as String
            assertFalse("$formation $reason", spec.canOperate(formation, onSection = sectionEnum(run["section"])))
        }
        for (crossing in objList(forbidden["crossings"])) {
            val formation = crossing["formation"] as String
            assertFalse(formation, spec.canCross(formation, crossing["portal"] as String))
        }
        for (stabling in objList(forbidden["stabling"])) {
            val formation = stabling["formation"] as String
            val group = stabling["trackGroup"] as String
            assertFalse("$formation on $group", spec.canStable(formation, inTrackGroup = group))
        }
    }

    // Overnight stabling

    @Test
    fun hiroshimaTrackClasses() {
        assertTrue(spec.canStable("500-v", inTrackGroup = "hiroshima-arrival-8"))
        assertTrue(spec.canStable("500-v", inTrackGroup = "hiroshima-arrival-16"))
        assertTrue(spec.canStable("n700s-16", inTrackGroup = "hiroshima-arrival-16"))
        assertFalse(spec.canStable("n700s-16", inTrackGroup = "hiroshima-arrival-8"))
        assertFalse(spec.canStable("500-v", inTrackGroup = "hiroshima-inspection"))
        assertFalse(spec.canStable("500-v", inTrackGroup = "hiroshima-stabling"))

        // Eight-car tracks first, then the sixteen-car ones are borrowed.
        assertEquals(
            ShinkansenStablingResult.Success(
                ShinkansenStablingPlan(
                    depotID = "hiroshima",
                    assignments = listOf(
                        ShinkansenStablingAssignment("500-v", "hiroshima-arrival-8", 6),
                        ShinkansenStablingAssignment("500-v", "hiroshima-arrival-16", 2),
                    ),
                ),
            ),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("500-v", 8)), depotID = "hiroshima"),
        )
        // Sixteen-car sets never go on the eight-car tracks, even when free.
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.InsufficientCapacity("n700s-16", 1)),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("n700s-16", 4)), depotID = "hiroshima"),
        )
        // Sixteen-car sets take their tracks first, whatever the order given.
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.InsufficientCapacity("700-7000", 1)),
            spec.assignOvernightStabling(
                listOf(ShinkansenStablingDemand("700-7000", 9), ShinkansenStablingDemand("n700s-16", 1)),
                depotID = "hiroshima",
            ),
        )
        // Over the nine tracks there is.
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.InsufficientCapacity("500-v", 1)),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("500-v", 10)), depotID = "hiroshima"),
        )
    }

    @Test
    fun stablingErrors() {
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.CapacityPending("n700s-16", 1)),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("n700s-16", 1)), depotID = "oi"),
        )
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.InsufficientCapacity("500-v", 1)),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("500-v", 1)), depotID = "okayama"),
        )
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.FormationNotServed("n700-7000-8000", "oi")),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("n700-7000-8000", 1)), depotID = "oi"),
        )
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.InvalidDemand("500-v", -1)),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("500-v", -1)), depotID = "hiroshima"),
        )
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.UnknownFormation("e5")),
            spec.assignOvernightStabling(listOf(ShinkansenStablingDemand("e5", 1)), depotID = "hiroshima"),
        )
        assertEquals(
            ShinkansenStablingResult.Failure(ShinkansenStablingError.UnknownDepot("sendai")),
            spec.assignOvernightStabling(emptyList(), depotID = "sendai"),
        )
        assertEquals(
            ShinkansenStablingResult.Success(ShinkansenStablingPlan(depotID = "hiroshima", assignments = emptyList())),
            spec.assignOvernightStabling(emptyList(), depotID = "hiroshima"),
        )
    }

    @Test
    fun everyNightOfTheContract() {
        val contractOvernight = obj(loadContract()["overnight"])
        for (night in objList(contractOvernight["depots"])) {
            val depot = night["depot"] as String
            val expected = checkNotNull(ShinkansenBalanceExpectation.fromRaw(night["expected"] as String))
            val balance = spec.overnight.firstOrNull { it.depotID == depot }
            if (balance == null) {
                fail("no night for $depot")
                continue
            }
            when (val outcome = spec.balance(balance)) {
                is ShinkansenBalanceOutcome.Balanced -> {
                    assertEquals(depot, ShinkansenBalanceExpectation.BALANCED, expected)
                    val want = objList(night["expectedPlan"] ?: emptyList<Any>()).map {
                        ShinkansenStablingAssignment(
                            formationID = it["formation"] as String,
                            trackGroupID = it["trackGroup"] as String,
                            sets = intVal(it["sets"]),
                        )
                    }
                    assertEquals(depot, want, outcome.plan.assignments)
                }
                is ShinkansenBalanceOutcome.Pending -> {
                    assertEquals(depot, ShinkansenBalanceExpectation.PENDING, expected)
                    val want = objList(night["requiredMinimumTracks"] ?: emptyList<Any>()).map {
                        ShinkansenTrackNeed(intVal(it["cars"]), intVal(it["tracks"]))
                    }
                    assertEquals(depot, want, outcome.requiredMinimumTracks)
                }
                else -> fail("$depot: $outcome")
            }
        }
    }

    @Test
    fun nightMustBeConserved() {
        val base = checkNotNull(spec.overnight.firstOrNull { it.depotID == "hiroshima" })
        val unconserved = base.copy(
            firstOutbound = base.firstOutbound.mapIndexed { i, d -> if (i == 2) d.copy(sets = 3) else d },
        )
        assertEquals(ShinkansenBalanceOutcome.NotConserved("n700-7000-8000"), spec.balance(unconserved))

        val overflowed = base.copy(
            lastInbound = base.lastInbound.mapIndexed { i, d -> if (i == 4) d.copy(sets = 4) else d },
            firstOutbound = base.firstOutbound.mapIndexed { i, d -> if (i == 4) d.copy(sets = 4) else d },
        )
        assertEquals(
            ShinkansenBalanceOutcome.Failed(ShinkansenStablingError.InsufficientCapacity("500-v", 2)),
            spec.balance(overflowed),
        )
    }

    // Breaking the contract

    private fun problems(transform: (ShinkansenFleetDepotSpec) -> ShinkansenFleetDepotSpec): List<String> =
        transform(spec).validateAllInvariants()

    private fun ShinkansenFleetDepotSpec.withFormation(
        id: String,
        transform: (ShinkansenFormationSpec) -> ShinkansenFormationSpec,
    ): ShinkansenFleetDepotSpec = copy(formations = formations.map { if (it.id == id) transform(it) else it })

    @Test
    fun eightCarsOnTheTokaidoIsCaught() {
        val found = problems { s ->
            s.withFormation("n700-7000-8000") {
                it.copy(speeds = it.speeds + ShinkansenSectionSpeed(ShinkansenCorridorSection.TOKAIDO, 285))
            }
        }
        assertTrue("$found", found.any { "n700-7000-8000 is listed on tokaido but does not fit it" in it })

        val opened = problems { s ->
            s.copy(
                sections = s.sections.mapIndexed { i, sec -> if (i == 0) sec.copy(allowedCars = listOf(8, 16)) else sec },
            ).withFormation("n700-7000-8000") {
                it.copy(speeds = it.speeds + ShinkansenSectionSpeed(ShinkansenCorridorSection.TOKAIDO, 285))
            }
        }
        assertTrue("$opened", opened.any { "tokaido must run only 16-car sets" in it })
        assertTrue("$opened", opened.any { "n700-7000-8000 (8 cars) may run on the Tokaido" in it })
    }

    @Test
    fun overSpeedIsCaught() {
        val found = problems { s ->
            s.withFormation("500-v") {
                it.copy(speeds = listOf(it.speeds[0].copy(kmh = 300)) + it.speeds.drop(1))
            }.withFormation("n700s-16") {
                it.copy(speeds = listOf(it.speeds[0].copy(kmh = 300)) + it.speeds.drop(1))
            }
        }
        assertTrue("$found", "500-v over its top speed on sanyo" in found)
        assertTrue("$found", "n700s-16 over tokaido's 285 km/h" in found)
    }

    @Test
    fun portalOutOfStepIsCaught() {
        val found = problems { s ->
            s.copy(
                portals = s.portals.mapIndexed { i, p ->
                    when (i) {
                        2 -> p.copy(handoverKmh = 300)
                        3 -> p.copy(fromRegion = Map3DCorridorRegion.JP_KANSAI)
                        else -> p
                    }
                } + ShinkansenPortalRule(
                    portalID = "portal-shin-kanmon",
                    section = ShinkansenCorridorSection.SANYO,
                    fromRegion = Map3DCorridorRegion.FUKUOKA,
                    toRegion = Map3DCorridorRegion.JP_SANYO,
                    handoverKmh = 300,
                ),
            )
        }
        assertTrue("$found", found.any { it.startsWith("portal-sanyo-kansai hands over at 275") })
        assertTrue("$found", "portal-kanmon joins other regions in BorderPortalCatalog" in found)
        assertTrue("$found", "portal-shin-kanmon is not in BorderPortalCatalog" in found)

        val dropped = problems { s -> s.copy(portals = s.portals.drop(1)) }
        assertTrue("$dropped", "portal-tokaido-east has no rule" in dropped)
    }

    @Test
    fun depotOutOfShapeIsCaught() {
        val found = problems { s ->
            s.copy(
                depots = s.depots.mapIndexed { i, d ->
                    when (i) {
                        4 -> d.copy(
                            trackGroups = d.trackGroups.mapIndexed { j, g ->
                                if (j == 1) g.copy(trackNumbers = listOf(18, 19)) else g
                            },
                        )
                        0 -> d.copy(
                            trackGroups = d.trackGroups.mapIndexed { j, g ->
                                if (j == 0) g.copy(source = ShinkansenTrackCountSource.PUBLIC_SINGLE_SOURCE) else g
                            },
                        )
                        2 -> d.copy(region = Map3DCorridorRegion.JP_HOKURIKU)
                        else -> d
                    }
                },
                pendingItems = s.pendingItems.filterNot { it.scope == "hiroshima-stabling" },
            )
        }
        assertTrue("$found", "hiroshima-arrival-16 numbers 2 tracks, counts 3" in found)
        assertTrue("$found", "oi-stabling: a count must be pending exactly when it is unknown" in found)
        assertTrue("$found", "torikai is outside the corridor" in found)
        assertTrue("$found", "hiroshima-stabling is unknown but not in pendingItems" in found)
    }

    @Test
    fun modelAndNightOutOfShapeAreCaught() {
        val found = problems { s ->
            s.withFormation("500-v") {
                it.copy(model = ShinkansenModelAssignment.InGame("shinkansen500x"))
            }.withFormation("700-7000") {
                it.copy(model = ShinkansenModelAssignment.PendingNewModel(proposedKey = "n700s", standInKey = null))
            }.copy(
                overnight = s.overnight.mapIndexed { i, n ->
                    if (i == 3) {
                        n.copy(
                            firstOutbound = n.firstOutbound.mapIndexed { j, d -> if (j == 4) d.copy(sets = 4) else d },
                            lastInbound = n.lastInbound.mapIndexed { j, d -> if (j == 4) d.copy(sets = 4) else d },
                        )
                    } else {
                        n
                    }
                },
            )
        }
        assertTrue("$found", "500-v: no model shinkansen500x" in found)
        assertTrue("$found", "700-7000: n700s already exists" in found)
        assertTrue("$found", found.any { it.startsWith("hiroshima is failed") })
    }

    // Determinism and Codable (JSON round-trip via StyleJson)

    @Test
    fun deterministicAndCodable() {
        val demands = listOf(
            ShinkansenStablingDemand("700-7000", 3),
            ShinkansenStablingDemand("n700s-16", 1),
            ShinkansenStablingDemand("500-v", 2),
            ShinkansenStablingDemand("n700a-16", 1),
        )
        val first = spec.assignOvernightStabling(demands, depotID = "hiroshima")
        assertEquals(first, spec.assignOvernightStabling(demands, depotID = "hiroshima"))
        val plan = first.getOrThrow()
        assertEquals(listOf("n700s-16", "n700a-16", "700-7000", "500-v"), plan.assignments.map { it.formationID })

        val encoded = spec.encodeToJson()
        assertEquals(encoded, spec.encodeToJson())
        assertEquals(spec, ShinkansenFleetDepotSpec.decodeFromJson(encoded))
        assertEquals(plan, ShinkansenFleetDepotSpec.decodePlanFromJson(ShinkansenFleetDepotSpec.encodePlanToJson(plan)))

        val outcomes = spec.overnight.map(spec::balance) + listOf(
            ShinkansenBalanceOutcome.Failed(ShinkansenStablingError.CapacityPending("n700s-16", 1)),
            ShinkansenBalanceOutcome.NotConserved("500-v"),
        )
        assertEquals(
            outcomes,
            ShinkansenFleetDepotSpec.decodeOutcomesFromJson(ShinkansenFleetDepotSpec.encodeOutcomesToJson(outcomes)),
        )
    }

    // Cross-platform zero-drift Swift source parity and hash lock checks

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val fleetSwift = swift("Sources/GamePresentation/ShinkansenFleetDepotSpec.swift")
    private val multiRegionSwift = swift("Sources/GameCore/World/MultiRegionContracts.swift")

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01b3uL
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift("Tests/GamePresentationStandaloneTests/ShinkansenFleetDepotTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(22, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun everySwiftEnumStructPortalAndConstantMatchesSource() {
        // String-backed enums: exact raw values & order.
        val enumMap = mapOf(
            "ShinkansenCorridorSection" to ShinkansenCorridorSection.entries.map { it.rawValue },
            "ShinkansenTrackGroupKind" to ShinkansenTrackGroupKind.entries.map { it.rawValue },
            "ShinkansenTrackCountSource" to ShinkansenTrackCountSource.entries.map { it.rawValue },
            "ShinkansenBalanceExpectation" to ShinkansenBalanceExpectation.entries.map { it.rawValue },
        )
        for ((name, kotlinRaws) in enumMap) {
            val block = Regex("""(?ms)^enum $name: String[^{]*\{(.*?)^}""").find(fleetSwift)!!.groupValues[1]
            val swiftRaws = Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?""").findAll(block)
                .map { m -> m.groupValues[2].ifEmpty { m.groupValues[1] } }
                .toList()
            assertEquals(name, swiftRaws, kotlinRaws)
        }

        // BorderPortalCatalog.japan in GameCore MultiRegionContracts.swift.
        val regionBlock = Regex("""(?ms)^public enum RegionID: String[^{]*\{(.*?)^}""").find(multiRegionSwift)!!.groupValues[1]
        val swiftRegions = Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?""").findAll(regionBlock)
            .associate { it.groupValues[1] to it.groupValues[2].ifEmpty { it.groupValues[1] } }
        assertEquals(swiftRegions.values.toList(), Map3DCorridorRegion.entries.map { it.rawValue })

        val portalPattern = Regex(
            """portal\("([^"]+)", \.(\w+), \.(\w+), [\d_]+, [\d_]+, heading: \d+,\s*\[([^\]]*)], tunnel: [^,]+, kmh: (\d+)\)""",
        )
        val swiftPortals = portalPattern.findAll(multiRegionSwift).map { m ->
            val fromRaw = swiftRegions.getValue(m.groupValues[2])
            val toRaw = swiftRegions.getValue(m.groupValues[3])
            val systems = Regex(""""([^"]+)"""").findAll(m.groupValues[4]).map { it.groupValues[1] }.toList()
            ShinkansenBorderPortalSpec(
                id = m.groupValues[1],
                fromRegion = shinkansenRegionFromRaw(fromRaw)!!,
                toRegion = shinkansenRegionFromRaw(toRaw)!!,
                systemIDs = systems,
                handoverSpeedLimitKmh = m.groupValues[5].toInt(),
            )
        }.toList()
        assertEquals(swiftPortals, ShinkansenBorderPortalCatalog.ALL)

        // corridorRegions order.
        val corridorLine = Regex("""static let corridorRegions: \[RegionID] = \[([^\]]+)]""").find(fleetSwift)!!.groupValues[1]
        val swiftCorridorRegions = Regex("""\.(\w+)""").findAll(corridorLine)
            .map { shinkansenRegionFromRaw(swiftRegions.getValue(it.groupValues[1]))!! }
            .toList()
        assertEquals(swiftCorridorRegions, ShinkansenFleetDepotSpec.CORRIDOR_REGIONS)

        // Struct stored fields match Swift order.
        fun kotlinFields(clazz: Class<*>): List<String> = clazz.declaredFields
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name }

        val structs = listOf(
            ShinkansenPlatformRequirement::class.java,
            ShinkansenSectionSpec::class.java,
            ShinkansenSectionSpeed::class.java,
            ShinkansenFormationSpec::class.java,
            ShinkansenPortalRule::class.java,
            ShinkansenTrackGroup::class.java,
            ShinkansenDepotSpec::class.java,
            ShinkansenStablingDemand::class.java,
            ShinkansenStablingAssignment::class.java,
            ShinkansenStablingPlan::class.java,
            ShinkansenTrackNeed::class.java,
            ShinkansenOvernightBalance::class.java,
            ShinkansenServiceWindow::class.java,
            ShinkansenPendingItem::class.java,
            ShinkansenFleetDepotSpec::class.java,
        )
        for (clazz in structs) {
            val block = Regex("""(?ms)^struct ${clazz.simpleName}:[^{]*\{(.*?)^}""").find(fleetSwift)!!.groupValues[1]
            val swiftFields = Regex("""(?m)^ {4}var (\w+): [^{\n]+$""").findAll(block).map { it.groupValues[1] }.toList()
            assertEquals(clazz.simpleName, swiftFields, kotlinFields(clazz))
        }
    }

    @Test
    fun theSwiftSourceHashLockMatches() {
        val compact = fleetSwift.replace(Regex("\\s+"), "")
        assertEquals(
            "ShinkansenFleetDepotSpec.swift changed: port changes to Kotlin first, then update this lock",
            "762d4d3b2a9c9179",
            fnv1a64(compact),
        )
    }
}
