package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.HokurikuPhase5NetworkEngine as Engine
import io.github.a91453.railwaygame.HokurikuPhase5NetworkSpec as Spec

/**
 * Decision 2101: Android 1:1 test suite for [HokurikuPhase5NetworkSpec] and
 * [HokurikuPhase5NetworkEngine] (port of iOS decision 1574
 * `Tests/GamePresentationTests/HokurikuPhase5NetworkTests.swift`):
 * all 17 iOS logic tests, extra edge/checker branch assertions, and
 * cross-platform zero-drift checks reading the original Swift sources and
 * Python audit script.
 */
class HokurikuPhase5NetworkEngineTest {
    private val network = HokurikuPhase5Network.standard

    private fun station(id: String): HokurikuPhase5Station =
        requireNotNull(network.station(id)) { "no station $id" }

    private fun assertCaught(code: String, mutate: (HokurikuPhase5Network) -> HokurikuPhase5Network) {
        val broken = mutate(network)
        val found = Engine.problems(broken)
        assertTrue("$code not in $found", code in found)
    }

    // The contract

    @Test
    fun contractIsClean() {
        assertEquals(1574, Spec.DECISION)
        assertEquals("HOKURIKU-PHASE5-NETWORK-SPEC", Spec.TASK)
        assertTrue(Spec.TEST_DATA_ONLY)
        assertEquals("jp-hokuriku", Spec.REGION_ID)
        assertEquals(emptyList<String>(), Engine.problems(network))
    }

    @Test
    fun digestMatchesPython() {
        assertEquals(0xcbf2_9ce4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xaf63_dc4c_8601_ec8cuL, Engine.fnv1a64("a"))
        assertEquals(0x8594_4171_f739_67e8uL, Engine.fnv1a64("foobar"))
        assertEquals(Spec.EXPECTED_DIGEST, Engine.digest(network))
        assertEquals(Engine.digest(HokurikuPhase5Network.standard), Engine.digest(network))
        val changed = network.copy(
            stations = network.stations.mapIndexed { idx, row ->
                if (idx == 0) row.copy(hour14DownMax = 4) else row
            },
        )
        assertNotEquals(Spec.EXPECTED_DIGEST, Engine.digest(changed))
    }

    // Stations

    @Test
    fun tenStationsFromTsuruga() {
        assertEquals(
            listOf(
                "tsuruga", "echizen-takefu", "fukui", "awaraonsen", "kagaonsen",
                "komatsu", "kanazawa", "shin-takaoka", "toyama", "kurobe-unazukionsen",
            ),
            network.stations.map { it.id },
        )
        assertEquals(
            listOf(0, 302, 492, 672, 835, 980, 1251, 1648, 1837, 2175),
            network.stations.map { it.tenthKmFromTsuruga },
        )
        for (row in network.stations) {
            assertEquals(row.id, 5756, row.tenthKmFromTsuruga + row.tenthKmFromTokyo)
        }
        assertEquals(4505, station("kanazawa").tenthKmFromTokyo)
        assertEquals(3581, station("kurobe-unazukionsen").tenthKmFromTokyo)
    }

    @Test
    fun platformsAndPassingTracks() {
        val tsuruga = station("tsuruga")
        assertTrue(tsuruga.isTerminal)
        assertEquals(listOf(11, 12, 13, 14), tsuruga.trackNumbers)
        assertEquals(21, tsuruga.platformAboveGroundM)
        assertEquals(37, tsuruga.buildingHeightM)

        val fukui = station("fukui")
        assertEquals(HokurikuPhase5PlatformForm.ISLAND, fukui.form)
        assertEquals(1, fukui.platforms)
        assertEquals(2, fukui.tracks)
        assertEquals(0, fukui.passingTracks)
        assertEquals(listOf("fukui-railway", "hapiline-fukui", "echizen-railway"), fukui.interchanges)

        val withPassing = network.stations.filter { it.passingTracks > 0 }.map { it.id }
        assertEquals(listOf("echizen-takefu", "kagaonsen"), withPassing)
        assertEquals(listOf(1, 2), station("echizen-takefu").trackNumbers)
        assertEquals(listOf("C15", "T01"), station("toyama").stopCodes)
        assertEquals(listOf("JR-A01", "JR-B08"), station("tsuruga").jrNumbers)
    }

    @Test
    fun hour14Trains() {
        assertEquals(3, station("tsuruga").hour14DownMax)
        assertEquals(3, station("kanazawa").hour14DownMax)
        assertEquals(2, station("fukui").hour14DownMin)
        assertEquals(3, station("fukui").hour14DownMax)
        assertEquals(1, station("kurobe-unazukionsen").hour14DownMax)
    }

    // Readings

    @Test
    fun readings() {
        for (row in network.stations) {
            assertEquals(row.id, emptyList<String>(), Engine.readingProblems(row))
            assertTrue(row.id, Engine.isPrintableASCII(row.enDisplay))
            assertTrue(row.id, Engine.isHiragana(row.kana))
            if (row.ttsRiskJa != HokurikuPhase5TTSRisk.LOW) {
                assertTrue(row.id, Engine.isHiragana(row.kanaOverride ?: ""))
            }
        }
        val risky = network.stations.filter { it.ttsRiskJa == HokurikuPhase5TTSRisk.HIGH }.map { it.id }
        assertEquals(listOf("echizen-takefu", "awaraonsen", "kurobe-unazukionsen"), risky)
        assertEquals("くろべうなづきおんせん", station("kurobe-unazukionsen").kanaOverride)
        assertEquals("蘆原溫泉", station("awaraonsen").nameZh)
        assertTrue(station("echizen-takefu").zhPending)
        assertFalse(Engine.isHiragana("トヤマ"))
        assertFalse(Engine.isHiragana(""))
        assertFalse(Engine.isPrintableASCII("Kurobe–Unazuki"))
        assertFalse(Engine.isPrintableASCII(""))
    }

    // Overtaking

    @Test
    fun overtaking() {
        assertEquals(HokurikuPhase5OvertakeVerdict.PassThrough, Engine.overtake(network, "echizen-takefu", fastStops = false))
        assertEquals(HokurikuPhase5OvertakeVerdict.PassThrough, Engine.overtake(network, "kagaonsen", fastStops = false))
        assertEquals(HokurikuPhase5OvertakeVerdict.NoPassingTrack, Engine.overtake(network, "fukui", fastStops = false))
        assertEquals(HokurikuPhase5OvertakeVerdict.NoPassingTrack, Engine.overtake(network, "fukui", fastStops = true))
        assertEquals(HokurikuPhase5OvertakeVerdict.BothStop, Engine.overtake(network, "kanazawa", fastStops = true))
        assertEquals(HokurikuPhase5OvertakeVerdict.NoPassingTrack, Engine.overtake(network, "kanazawa", fastStops = false))
        assertEquals(HokurikuPhase5OvertakeVerdict.Terminal, Engine.overtake(network, "tsuruga", fastStops = true))
        assertEquals("unknown:station-nowhere", Engine.overtake(network, "nowhere", fastStops = true).token)
        assertEquals(HokurikuPhase5OvertakeVerdict.SlowPasses, Engine.plan(network, fastID = "kagayaki", slowID = "tsurugi-rapid", stationID = "komatsu"))
        assertEquals("unknown:service-nope", Engine.plan(network, fastID = "nope", slowID = "hakutaka", stationID = "fukui").token)
        assertEquals("unknown:service-nope", Engine.plan(network, fastID = "kagayaki", slowID = "nope", stationID = "fukui").token)
        assertEquals("unknown:station-nope", Engine.plan(network, fastID = "kagayaki", slowID = "hakutaka", stationID = "nope").token)
    }

    // Gauge, supply and frequency

    @Test
    fun suppliesAndGauges() {
        val phase5 = requireNotNull(network.line("hokuriku-shinkansen-p5"))
        assertEquals(1435, phase5.gaugeMm)
        assertEquals(ElectrificationSystem.AC25K_60HZ, phase5.power)
        assertEquals(25_000, phase5.power.volts)
        assertEquals(60, phase5.power.hertz)
        assertEquals(260, phase5.designKmh)

        val thirdSector = network.lines.filter {
            it.kind == HokurikuPhase5LineKind.THIRD_SECTOR && it.certainty == HokurikuPhase5Certainty.SOURCED
        }
        assertEquals(listOf(843, 642, 1001), thirdSector.map { it.tenthKm })
        for (row in network.lines) {
            if (row.kind == HokurikuPhase5LineKind.THIRD_SECTOR) {
                assertEquals(row.id, ElectrificationSystem.AC20K_60HZ, row.power)
                assertEquals(row.id, 1067, row.gaugeMm)
            }
        }
        assertEquals(ElectrificationSystem.NON_ELECTRIFIED, network.line("jr-takayama")?.power)
        for (id in listOf("toyama-tram", "fukui-railway", "echizen-railway")) {
            assertEquals(id, 600, network.line(id)?.power?.volts)
        }
    }

    @Test
    fun runsAndCrossings() {
        assertEquals(HokurikuPhase5RunVerdict.Runs, Engine.run(network, "w7", "hokuriku-shinkansen-p5"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedGauge(1067), Engine.run(network, "w7", "hapiline-fukui"))
        assertEquals(HokurikuPhase5RunVerdict.SelfPowered, Engine.run(network, "hc85", "jr-takayama"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedNoWire, Engine.run(network, "jr521", "jr-takayama"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedSystem(ElectrificationSystem.AC25K_60HZ), Engine.run(network, "e5", "hokuriku-shinkansen-p5"))
        assertEquals(HokurikuPhase5RunVerdict.Coast, Engine.cross(network, "jr521", "tsuruga-north-dead-section"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedSystem(ElectrificationSystem.AC20K_60HZ), Engine.cross(network, "jr225", "tsuruga-north-dead-section"))
        assertEquals(HokurikuPhase5RunVerdict.GroundSwitched, Engine.cross(network, "w7", "shin-itoigawa-sp"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedSystem(ElectrificationSystem.AC25K_50HZ), Engine.cross(network, "n700s", "shin-itoigawa-sp"))
        assertEquals(HokurikuPhase5RunVerdict.SelfPowered, Engine.cross(network, "hc85", "tsuruga-north-dead-section"))
        assertEquals(HokurikuPhase5RunVerdict.BlockedGauge(1067), Engine.cross(network, "w7", "tsuruga-north-dead-section"))
        assertEquals("unknown:vehicle-nope", Engine.run(network, "nope", "hapiline-fukui").token)
        assertEquals("unknown:line-nope", Engine.run(network, "jr521", "nope").token)
        assertEquals("unknown:vehicle-nope", Engine.cross(network, "nope", "shin-itoigawa-sp").token)
        assertEquals("unknown:boundary-nope", Engine.cross(network, "w7", "nope").token)
        assertEquals(
            "unknown:item-elsewhere",
            Engine.route(network, "jr521", listOf("line:hapiline-fukui", "elsewhere")).token,
        )
    }

    @Test
    fun changeoversLeavePhase5At60Hz() {
        val changeovers = network.boundaries.filter { it.kind == HokurikuPhase5BoundaryKind.FREQUENCY_CHANGEOVER }
        assertEquals(listOf("shin-karuizawa-sp", "shin-takada-sp", "shin-itoigawa-sp"), changeovers.map { it.id })
        assertEquals(listOf(60, 50, 60), changeovers.map { it.sideB.hertz })
        assertTrue(changeovers.all { it.tenthKmFromTokyo == null && it.certainty == HokurikuPhase5Certainty.PENDING })

        val deadSections = network.boundaries.filter { it.kind == HokurikuPhase5BoundaryKind.AC_DC_DEAD_SECTION }
        assertEquals(
            listOf("tsuruga-north-dead-section", "tsubata-nanao-dead-section", "itoigawa-kajiyashiki-dead-section"),
            deadSections.map { it.id },
        )
        val tsuruga = network.boundary("tsuruga-north-dead-section")
        assertEquals(1700, tsuruga?.metresFromStation)
        assertEquals(400, tsuruga?.metresFromPortal)
    }

    @Test
    fun refsToDecision1501Exist() {
        for (row in network.boundaries) {
            val ref = row.ref1501 ?: continue
            val other = TractionPowerNeutralSectionSpec.boundary(ref)
            assertNotNull("${row.id}: no decision 1501 boundary $ref", other)
            assertEquals(row.id, setOf(other!!.sideA, other.sideB), setOf(row.sideA, row.sideB))
        }
    }

    // Depots

    @Test
    fun depots() {
        val hakusan = requireNotNull(network.depots.firstOrNull { it.id == "hakusan-general-depot" })
        assertEquals(22, hakusan.fleetSets)
        assertEquals(264, hakusan.fleetCars)
        assertEquals(120, hakusan.tenthKmOffset)

        val branch = requireNotNull(network.depots.firstOrNull { it.id == "tsuruga-branch-depot" })
        assertEquals(14, branch.accessTrack)
        assertEquals(7, branch.storageTracks)
        assertEquals(10, branch.capacitySets)
    }

    // Region box

    @Test
    fun kurobeNeedsTheWiderBox() {
        val kurobe = station("kurobe-unazukionsen")
        assertEquals(137_481_400, kurobe.lonMicroDeg)
        assertEquals(
            HokurikuPhase5RegionPlacement.BeyondEast(metres = 7249),
            Engine.placement(network, kurobe.id, HokurikuPhase5EastEdgeMode.EAST_PORTAL),
        )
        assertEquals(
            HokurikuPhase5RegionPlacement.Inside,
            Engine.placement(network, kurobe.id, HokurikuPhase5EastEdgeMode.EXTENDED_BOX),
        )
        assertTrue(Engine.needsEastPortal(network, kurobe.id, HokurikuPhase5EastEdgeMode.EAST_PORTAL))
        assertFalse(Engine.needsEastPortal(network, kurobe.id, Spec.CHOSEN_EAST_EDGE))

        val outsideLegacy = network.stations
            .filter { Engine.placement(network, it.id, HokurikuPhase5EastEdgeMode.EAST_PORTAL) != HokurikuPhase5RegionPlacement.Inside }
            .map { it.id }
        assertEquals(listOf("kurobe-unazukionsen"), outsideLegacy)
        assertEquals(137_550_000, network.box("extended")?.eastMicroDeg)
        assertEquals(137_400_000, network.box("legacy")?.eastMicroDeg)

        val legacy = requireNotNull(network.box("legacy"))
        assertEquals(HokurikuPhase5RegionPlacement.Outside, Engine.placement(37_100_000, 137_000_000, legacy))
    }

    // Cases and scenarios

    @Test
    fun referenceCases() {
        assertEquals(16, network.referenceCases.size)
        for (row in network.referenceCases) {
            assertEquals(row.id, row.expected, Engine.evaluate(network, row))
        }
    }

    @Test
    fun scenarios() {
        assertEquals(12, network.scenarios.size)
        for (row in network.scenarios) {
            assertEquals(row.id, row.expected, Engine.evaluate(network, row))
        }
    }

    @Test
    fun pendingAssumptions() {
        val items = network.pendingAssumptions
        assertEquals(31, items.size)
        for (id in listOf("shin-karuizawa-sp", "shin-takada-sp", "shin-itoigawa-sp")) {
            assertTrue(id, HokurikuPhase5PendingItem(scope = id, field = "tenthKmFromTokyo") in items)
        }
        assertTrue(HokurikuPhase5PendingItem(scope = "komatsu", field = "passingTracks") in items)
        assertTrue(HokurikuPhase5PendingItem(scope = "kagayaki", field = "stops") in items)
    }

    // The checker on broken rows

    @Test
    fun checkerCatchesBrokenRows() {
        fun replaceStation(index: Int, transform: (HokurikuPhase5Station) -> HokurikuPhase5Station) =
            { net: HokurikuPhase5Network ->
                net.copy(stations = net.stations.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        fun replaceLine(index: Int, transform: (HokurikuPhase5Line) -> HokurikuPhase5Line) =
            { net: HokurikuPhase5Network ->
                net.copy(lines = net.lines.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        fun replaceBoundary(index: Int, transform: (HokurikuPhase5Boundary) -> HokurikuPhase5Boundary) =
            { net: HokurikuPhase5Network ->
                net.copy(boundaries = net.boundaries.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        fun replaceVehicle(index: Int, transform: (HokurikuPhase5Vehicle) -> HokurikuPhase5Vehicle) =
            { net: HokurikuPhase5Network ->
                net.copy(vehicles = net.vehicles.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        fun replaceService(index: Int, transform: (HokurikuPhase5Service) -> HokurikuPhase5Service) =
            { net: HokurikuPhase5Network ->
                net.copy(services = net.services.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        fun replaceDepot(index: Int, transform: (HokurikuPhase5Depot) -> HokurikuPhase5Depot) =
            { net: HokurikuPhase5Network ->
                net.copy(depots = net.depots.mapIndexed { i, r -> if (i == index) transform(r) else r })
            }

        // All 20 mutations from Swift's testCheckerCatchesBrokenRows:
        assertCaught("kanaOverride:kurobe-unazukionsen", replaceStation(9) { it.copy(kanaOverride = null) })
        assertCaught("kanaOverride:toyama", replaceStation(8) { it.copy(kanaOverride = "トヤマ") })
        assertCaught("enDisplay:awaraonsen", replaceStation(3) { it.copy(enDisplay = "Āwara") })
        assertCaught("tokyoDistance:fukui", replaceStation(2) { it.copy(tenthKmFromTokyo = 5265) })
        assertCaught("passingTracks:fukui", replaceStation(2) { it.copy(passingTracks = 1) })
        assertCaught("outsideExtended:kurobe-unazukionsen", replaceStation(9) { it.copy(lonMicroDeg = 137_600_000) })
        assertCaught("zhPending:echizen-takefu", replaceStation(1) { it.copy(ttsRiskZh = HokurikuPhase5TTSRisk.LOW) })
        assertCaught("sameSides:shin-takada-sp", replaceBoundary(1) { it.copy(sideB = ElectrificationSystem.AC25K_60HZ) })
        assertCaught(
            "changeoverChain:end",
            replaceBoundary(2) { it.copy(sideA = ElectrificationSystem.AC25K_60HZ, sideB = ElectrificationSystem.AC25K_50HZ) },
        )
        assertCaught("deadSectionSides:tsuruga-north-dead-section", replaceBoundary(3) { it.copy(sideA = ElectrificationSystem.AC20K_50HZ) })
        assertCaught("unlistedPending:shin-karuizawa-sp") { net -> net.copy(pendingRows = net.pendingRows.drop(1)) }
        assertCaught("depotAccess:tsuruga-branch-depot", replaceDepot(1) { it.copy(accessTrack = 15) })
        assertCaught("depotFleet:hakusan-general-depot", replaceDepot(0) { it.copy(fleetCars = 260) })
        assertCaught("shinkansenSet:w7", replaceVehicle(0) { it.copy(cars = 10) })
        assertCaught("thirdSectorPower:hapiline-fukui", replaceLine(1) { it.copy(power = ElectrificationSystem.DC1500_OVERHEAD) })
        assertCaught("case:overtake-kagaonsen-pass", replaceStation(4) { it.copy(passingTracks = 0) })
        assertCaught(
            "scenario:225-into-hapiline",
            replaceVehicle(5) { it.copy(systems = listOf(ElectrificationSystem.DC1500_OVERHEAD, ElectrificationSystem.AC20K_60HZ)) },
        )
        assertCaught("serviceStops:kagayaki", replaceService(0) { it.copy(stops = listOf("fukui", "tsuruga")) })
        assertCaught("caseCount:15") { net -> net.copy(referenceCases = net.referenceCases.dropLast(1)) }
        assertCaught("regionBox:missing") { net -> net.copy(regionBoxes = net.regionBoxes.dropLast(1)) }

        // Extra checker branches:
        assertCaught("stationCount:9") { net -> net.copy(stations = net.stations.dropLast(1)) }
        assertCaught("hour14Balance:kanazawa", replaceStation(6) { it.copy(hour14DownMax = 4) })
        assertCaught("tramPower:toyama-tram", replaceLine(10) { it.copy(power = ElectrificationSystem.DC1500_OVERHEAD) })
        assertCaught("pendingScope:ghost") { net -> net.copy(pendingRows = net.pendingRows + HokurikuPhase5PendingItem("ghost", "x")) }
    }

    // Cross-platform zero-drift checks against original Swift sources & Python audit

    private fun repoText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private val specSwiftRaw: String by lazy { repoText("Sources/GamePresentation/HokurikuPhase5NetworkSpec.swift") }
    private val engineSwiftRaw: String by lazy { repoText("Sources/GamePresentation/HokurikuPhase5NetworkEngine.swift") }
    private val specSwift: String by lazy { specSwiftRaw.replace(Regex("//.*"), "") }
    private val engineSwift: String by lazy { engineSwiftRaw.replace(Regex("//.*"), "") }

    @Test
    fun everySwiftConstantMatches() {
        val specDeclared = Regex("""public static let (\w+)(?:: [\w.]+)? = ([^\n\[]+)""")
            .findAll(specSwift)
            .associate { it.groupValues[1] to it.groupValues[2].trim() }
            .filterValues { !it.startsWith("[") && it.isNotEmpty() }

        fun normalize(raw: String): String = when {
            raw.startsWith("\"") && raw.endsWith("\"") -> raw.substring(1, raw.length - 1)
            raw.startsWith("0x") -> raw.drop(2).replace("_", "").toULong(16).toString()
            raw.contains(".") -> raw.substringAfterLast(".")
            else -> raw.replace("_", "")
        }

        val expectedSpecConstants = mapOf(
            "decision" to Spec.DECISION.toString(),
            "task" to Spec.TASK,
            "testDataOnly" to Spec.TEST_DATA_ONLY.toString(),
            "regionID" to Spec.REGION_ID,
            "tsurugaFromTokyoTenthKm" to Spec.TSURUGA_FROM_TOKYO_TENTH_KM.toString(),
            "designKmh" to Spec.DESIGN_KMH.toString(),
            "shinkansenGaugeMm" to Spec.SHINKANSEN_GAUGE_MM.toString(),
            "conventionalGaugeMm" to Spec.CONVENTIONAL_GAUGE_MM.toString(),
            "shinkansenCars" to Spec.SHINKANSEN_CARS.toString(),
            "metresPerDegreeLongitude" to Spec.METRES_PER_DEGREE_LONGITUDE.toString(),
            "chosenEastEdge" to Spec.CHOSEN_EAST_EDGE.rawValue,
            "expectedDigest" to Spec.EXPECTED_DIGEST.toString(),
        )
        assertEquals(expectedSpecConstants, specDeclared.mapValues { (_, v) -> normalize(v) })

        val engineBlock = engineSwift.substringAfter("public enum HokurikuPhase5NetworkEngine {")
        val engineDeclared = Regex("""public static let (\w+)(?:: [\w.]+)? = ([^\n]+)""")
            .findAll(engineBlock)
            .associate { it.groupValues[1] to normalize(it.groupValues[2].trim()) }
        assertEquals(
            mapOf(
                "fnvOffset" to Engine.FNV_OFFSET.toString(),
                "fnvPrime" to Engine.FNV_PRIME.toString(),
            ),
            engineDeclared,
        )
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun enumCases(source: String, name: String): List<String> {
            val body = source.substringAfter("public enum $name:").substringBefore("\n}")
            return Regex("""(?m)^    case (\w+)""").findAll(body).map { it.groupValues[1] }.toList()
        }

        assertEquals(HokurikuPhase5Certainty.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5Certainty"))
        assertEquals(HokurikuPhase5TTSRisk.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5TTSRisk"))
        assertEquals(HokurikuPhase5PlatformForm.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5PlatformForm"))
        assertEquals(HokurikuPhase5LineKind.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5LineKind"))
        assertEquals(HokurikuPhase5BoundaryKind.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5BoundaryKind"))
        assertEquals(HokurikuPhase5Direction.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5Direction"))
        assertEquals(HokurikuPhase5EastEdgeMode.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5EastEdgeMode"))
        assertEquals(HokurikuPhase5CaseKind.entries.map { it.rawValue }, enumCases(specSwift, "HokurikuPhase5CaseKind"))

        assertEquals(
            listOf("passThrough", "bothStop", "noPassingTrack", "terminal", "slowPasses", "unknown"),
            enumCases(engineSwift, "HokurikuPhase5OvertakeVerdict"),
        )
        assertEquals(
            listOf("runs", "selfPowered", "coast", "groundSwitched", "blockedGauge", "blockedNoWire", "blockedSystem", "unknown"),
            enumCases(engineSwift, "HokurikuPhase5RunVerdict"),
        )
        assertEquals(
            listOf("inside", "beyondEast", "outside"),
            enumCases(engineSwift, "HokurikuPhase5RegionPlacement"),
        )
    }

    @Test
    fun everySwiftTableAndTrilingualCopyMatches() {
        fun <E : Enum<E>> byRaw(entries: List<E>, raw: (E) -> String, value: String): E =
            requireNotNull(entries.firstOrNull { raw(it) == value }) { "unknown raw value: $value" }

        fun system(raw: String): ElectrificationSystem =
            byRaw(ElectrificationSystem.entries, { it.raw }, raw)

        val swiftStations = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Station").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Station(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                nameZh = m.str("nameZh"),
                kana = m.str("kana"),
                enDisplay = m.str("enDisplay"),
                tenthKmFromTsuruga = m.int("tenthKmFromTsuruga"),
                tenthKmFromTokyo = m.int("tenthKmFromTokyo"),
                latMicroDeg = m.int("latMicroDeg"),
                lonMicroDeg = m.int("lonMicroDeg"),
                form = byRaw(HokurikuPhase5PlatformForm.entries, { it.rawValue }, m.enumRaw("form")),
                platforms = m.int("platforms"),
                tracks = m.int("tracks"),
                passingTracks = m.int("passingTracks"),
                trackNumbers = m.intList("trackNumbers"),
                isTerminal = m.bool("isTerminal"),
                hour14DownMin = m.int("hour14DownMin"),
                hour14DownMax = m.int("hour14DownMax"),
                ttsRiskJa = byRaw(HokurikuPhase5TTSRisk.entries, { it.rawValue }, m.enumRaw("ttsRiskJa")),
                ttsRiskZh = byRaw(HokurikuPhase5TTSRisk.entries, { it.rawValue }, m.enumRaw("ttsRiskZh")),
                kanaOverride = m.optStr("kanaOverride"),
                misreadings = m.strList("misreadings"),
                zhPending = m.bool("zhPending"),
                jrNumbers = m.strList("jrNumbers"),
                stopCodes = m.strList("stopCodes"),
                interchanges = m.strList("interchanges"),
                platformAboveGroundM = m.int("platformAboveGroundM"),
                buildingHeightM = m.int("buildingHeightM"),
            )
        }
        assertEquals(swiftStations, Spec.stations)

        val swiftLines = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Line").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Line(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                nameZh = m.str("nameZh"),
                kind = byRaw(HokurikuPhase5LineKind.entries, { it.rawValue }, m.enumRaw("kind")),
                gaugeMm = m.int("gaugeMm"),
                power = system(m.enumRaw("power")),
                tenthKm = m.int("tenthKm"),
                designKmh = m.int("designKmh"),
                certainty = byRaw(HokurikuPhase5Certainty.entries, { it.rawValue }, m.enumRaw("certainty")),
            )
        }
        assertEquals(swiftLines, Spec.lines)

        val swiftBoundaries = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Boundary").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Boundary(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                kind = byRaw(HokurikuPhase5BoundaryKind.entries, { it.rawValue }, m.enumRaw("kind")),
                line = m.str("line"),
                sideA = system(m.enumRaw("sideA")),
                sideB = system(m.enumRaw("sideB")),
                gaugeMm = m.int("gaugeMm"),
                tenthKmFromTokyo = m.optInt("tenthKmFromTokyo"),
                metresFromStation = m.optInt("metresFromStation"),
                metresFromPortal = m.optInt("metresFromPortal"),
                insidePhase5 = m.bool("insidePhase5"),
                certainty = byRaw(HokurikuPhase5Certainty.entries, { it.rawValue }, m.enumRaw("certainty")),
                ref1501 = m.optStr("ref1501"),
            )
        }
        assertEquals(swiftBoundaries, Spec.boundaries)

        val swiftVehicles = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Vehicle").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Vehicle(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                gaugeMm = m.int("gaugeMm"),
                systems = m.enumList("systems").map(::system),
                selfPowered = m.bool("selfPowered"),
                maxKmh = m.int("maxKmh"),
                cars = m.int("cars"),
            )
        }
        assertEquals(swiftVehicles, Spec.vehicles)

        val swiftServices = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Service").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Service(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                stops = m.strList("stops"),
                certainty = byRaw(HokurikuPhase5Certainty.entries, { it.rawValue }, m.enumRaw("certainty")),
            )
        }
        assertEquals(swiftServices, Spec.services)

        val swiftDepots = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Depot").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Depot(
                id = m.str("id"),
                nameJa = m.str("nameJa"),
                nearStation = m.str("nearStation"),
                tenthKmOffset = m.int("tenthKmOffset"),
                direction = byRaw(HokurikuPhase5Direction.entries, { it.rawValue }, m.enumRaw("direction")),
                accessTrack = m.optInt("accessTrack"),
                storageTracks = m.int("storageTracks"),
                capacitySets = m.int("capacitySets"),
                fleetSets = m.int("fleetSets"),
                fleetCars = m.int("fleetCars"),
                certainty = byRaw(HokurikuPhase5Certainty.entries, { it.rawValue }, m.enumRaw("certainty")),
            )
        }
        assertEquals(swiftDepots, Spec.depots)

        val swiftBoxes = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5RegionBox").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5RegionBox(
                id = m.str("id"),
                southMicroDeg = m.int("southMicroDeg"),
                northMicroDeg = m.int("northMicroDeg"),
                westMicroDeg = m.int("westMicroDeg"),
                eastMicroDeg = m.int("eastMicroDeg"),
            )
        }
        assertEquals(swiftBoxes, Spec.regionBoxes)

        val swiftCases = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5ReferenceCase").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5ReferenceCase(
                id = m.str("id"),
                kind = byRaw(HokurikuPhase5CaseKind.entries, { it.rawValue }, m.enumRaw("kind")),
                subject = m.str("subject"),
                target = m.str("target"),
                flag = m.bool("flag"),
                expected = m.str("expected"),
            )
        }
        assertEquals(swiftCases, Spec.referenceCases)

        val swiftScenarios = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5Scenario").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5Scenario(
                id = m.str("id"),
                titleZh = m.str("titleZh"),
                kind = byRaw(HokurikuPhase5CaseKind.entries, { it.rawValue }, m.enumRaw("kind")),
                subject = m.str("subject"),
                other = m.str("other"),
                targets = m.strList("targets"),
                flag = m.bool("flag"),
                expected = m.str("expected"),
            )
        }
        assertEquals(swiftScenarios, Spec.scenarios)

        val swiftPending = SwiftCallParser.extractCalls(specSwift, "HokurikuPhase5PendingItem").map { call ->
            val m = SwiftCallParser.parseNamedArgs(call)
            HokurikuPhase5PendingItem(scope = m.str("scope"), field = m.str("field"))
        }
        assertEquals(swiftPending, Spec.pendingRows)
    }

    @Test
    fun pythonAuditAndSwiftTestListMatch() {
        val audit = repoText("tools/japan-corridor/hokuriku_phase5_network_audit.py")
        assertTrue(audit.contains("DECISION = 1574"))
        assertTrue(audit.contains("FNV_OFFSET = 0xCBF29CE484222325"))
        assertTrue(audit.contains("FNV_PRIME = 0x100000001B3"))
        for (system in ElectrificationSystem.entries) {
            assertTrue("audit missing ${system.raw}", audit.contains("\"${system.raw}\":"))
        }

        val swiftTests = repoText("Tests/GamePresentationTests/HokurikuPhase5NetworkTests.swift")
        val swiftTestNames = Regex("""func (test\w+)\(\)""").findAll(swiftTests).map { it.groupValues[1] }.toList()
        assertEquals(
            listOf(
                "testContractIsClean",
                "testDigestMatchesPython",
                "testTenStationsFromTsuruga",
                "testPlatformsAndPassingTracks",
                "testHour14Trains",
                "testReadings",
                "testOvertaking",
                "testSuppliesAndGauges",
                "testRunsAndCrossings",
                "testChangeoversLeavePhase5At60Hz",
                "testRefsToDecision1501Exist",
                "testDepots",
                "testKurobeNeedsTheWiderBox",
                "testReferenceCases",
                "testScenarios",
                "testPendingAssumptions",
                "testCheckerCatchesBrokenRows",
            ),
            swiftTestNames,
        )
    }

    /**
     * Locks the comment- and whitespace-stripped Swift spec and engine sources:
     * if iOS changes any rule or formula, carry the change over and update these hashes.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        fun lock(code: String): String = Engine.fnv1a64(code.replace(Regex("\\s+"), "")).toString(16)
        assertEquals(
            "HokurikuPhase5NetworkSpec.swift changed: carry it over, then update this lock",
            "1f77909ce0d23f30",
            lock(specSwift),
        )
        assertEquals(
            "HokurikuPhase5NetworkEngine.swift changed: carry it over, then update this lock",
            "d7d8e3bed19d3551",
            lock(engineSwift),
        )
    }
}

/** Minimal balanced-parenthesis Swift constructor-call parser for cross-platform drift checks. */
private object SwiftCallParser {
    fun extractCalls(source: String, name: String): List<String> {
        val results = ArrayList<String>()
        var i = 0
        var inQuote = false
        while (i < source.length) {
            val ch = source[i]
            if (ch == '"' && (i == 0 || source[i - 1] != '\\')) {
                inQuote = !inQuote
                i += 1
                continue
            }
            if (!inQuote && source.startsWith("$name(", i) &&
                (i == 0 || !source[i - 1].isLetterOrDigit() && source[i - 1] != '_')
            ) {
                val start = i + name.length + 1
                var j = start
                var depth = 1
                var innerQuote = false
                while (j < source.length && depth > 0) {
                    val c = source[j]
                    if (c == '"' && source[j - 1] != '\\') {
                        innerQuote = !innerQuote
                    } else if (!innerQuote) {
                        if (c == '(') depth += 1 else if (c == ')') depth -= 1
                    }
                    j += 1
                }
                check(depth == 0) { "unterminated $name(" }
                results.add(source.substring(start, j - 1))
                i = j
                continue
            }
            i += 1
        }
        return results
    }

    fun splitTopLevel(text: String): List<String> {
        val parts = ArrayList<String>()
        var depth = 0
        var inQuote = false
        val current = StringBuilder()
        for (index in text.indices) {
            val c = text[index]
            if (c == '"' && (index == 0 || text[index - 1] != '\\')) {
                inQuote = !inQuote
                current.append(c)
            } else if (!inQuote) {
                when (c) {
                    '(', '[' -> {
                        depth += 1
                        current.append(c)
                    }
                    ')', ']' -> {
                        depth -= 1
                        current.append(c)
                    }
                    ',' -> if (depth == 0) {
                        parts.add(current.toString().trim())
                        current.clear()
                    } else {
                        current.append(c)
                    }
                    else -> current.append(c)
                }
            } else {
                current.append(c)
            }
        }
        val tail = current.toString().trim()
        if (tail.isNotEmpty()) parts.add(tail)
        return parts
    }

    fun parseNamedArgs(inner: String): NamedArgs {
        val map = LinkedHashMap<String, String>()
        for (part in splitTopLevel(inner)) {
            val colon = part.indexOf(':')
            require(colon > 0) { "expected label:value in $part" }
            map[part.substring(0, colon).trim()] = part.substring(colon + 1).trim()
        }
        return NamedArgs(map)
    }

    class NamedArgs(private val values: Map<String, String>) {
        private fun raw(key: String): String = requireNotNull(values[key]) { "missing arg $key" }
        fun str(key: String): String = unquote(raw(key))
        fun optStr(key: String): String? = raw(key).let { if (it == "nil") null else unquote(it) }
        fun int(key: String): Int = raw(key).replace("_", "").toInt()
        fun optInt(key: String): Int? = raw(key).let { if (it == "nil") null else it.replace("_", "").toInt() }
        fun bool(key: String): Boolean = raw(key).toBooleanStrict()
        fun enumRaw(key: String): String = raw(key).removePrefix(".")
        fun intList(key: String): List<Int> = parseBracketList(raw(key)).map { it.replace("_", "").toInt() }
        fun strList(key: String): List<String> = parseBracketList(raw(key)).map(::unquote)
        fun enumList(key: String): List<String> = parseBracketList(raw(key)).map { it.removePrefix(".") }

        private fun unquote(text: String): String {
            require(text.startsWith("\"") && text.endsWith("\"")) { "not a quoted string: $text" }
            return text.substring(1, text.length - 1)
        }

        private fun parseBracketList(text: String): List<String> {
            require(text.startsWith("[") && text.endsWith("]")) { "not a list: $text" }
            val inside = text.substring(1, text.length - 1).trim()
            return if (inside.isEmpty()) emptyList() else splitTopLevel(inside)
        }
    }
}
