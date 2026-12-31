package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.NagoyaWave2NetworkGaugeEngine as Engine
import io.github.a91453.railwaygame.NagoyaWave2NetworkGaugeSpec as Spec

/**
 * Decision 2101: Android 1:1 test suite for [NagoyaWave2NetworkGaugeSpec] and
 * [NagoyaWave2NetworkGaugeEngine] (port of iOS decision 1575
 * `Tests/GamePresentationTests/NagoyaWave2NetworkGaugeTests.swift`):
 * all 17 iOS logic tests, extra edge/precondition assertions, and
 * cross-platform zero-drift checks reading the original Swift sources and
 * Python audit script.
 */
class NagoyaWave2NetworkGaugeEngineTest {
    private val subwaySTK = listOf("nagoyasubway:S", "nagoyasubway:T", "nagoyasubway:K")

    private fun stock(key: String): NagoyaWave2RollingStock =
        requireNotNull(Engine.train(key)) { "no train $key" }

    private fun envelope(id: String): NagoyaWave2LineEnvelope =
        requireNotNull(Engine.envelope(id)) { "no line $id" }

    private fun codes(blockers: List<NagoyaWave2DispatchBlocker>): List<String> =
        blockers.map { it.code }

    // The seven lines

    @Test
    fun wave2HasSevenLinesAllOnCapeGauge() {
        assertEquals(
            listOf("nagoyasubway:S", "nagoyasubway:T", "nagoyasubway:K", "meitetsu:NH", "meitetsu:IY", "jrcentral:CJ", "jrcentral:CG"),
            Spec.lines.map { it.id },
        )
        for (item in Spec.lines) {
            assertEquals(item.id, 1_067, item.traction.gaugeMm)
        }
        assertEquals(7, Spec.lines.map { it.id }.toSet().size)
        assertEquals(listOf(191, 204, 8, 998, 268, 599, 1_892), Spec.lines.map { it.lengthTenthKm })
        assertEquals(listOf(21, 20, 2, 60, 17, 18, null), Spec.lines.map { it.stationCount })
    }

    @Test
    fun theTakayamaLineIsWhollyUnwired() {
        val cg = requireNotNull(Spec.lines.firstOrNull { it.id == "jrcentral:CG" })
        assertEquals(NagoyaWave2TractionClass.CAPE_NONELECTRIFIED, cg.traction)
        assertEquals(0, cg.traction.volts)
        assertEquals(NagoyaWave2Collection.NONE, cg.traction.collection)
        for (item in Spec.lines) {
            if (item.id != "jrcentral:CG") {
                assertEquals(item.id, NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, item.traction)
            }
        }
    }

    // The subway's split by line code

    @Test
    fun lineCodesParse() {
        assertEquals(NagoyaWave2LineCode("nagoyasubway", "S"), NagoyaWave2LineCode.parse("nagoyasubway:S"))
        assertNull(NagoyaWave2LineCode.parse("nagoyasubway"))
        assertNull(NagoyaWave2LineCode.parse(":S"))
        assertNull(NagoyaWave2LineCode.parse("nagoyasubway:"))
        assertNull(NagoyaWave2LineCode.parse("a:b:c"))
    }

    @Test
    fun theSubwayIsNeverOneGauge() {
        for (code in listOf("H", "M", "E")) {
            val traction = Engine.subwayTraction(code)
            assertEquals(code, NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL, traction)
            assertEquals(code, 1_435, traction?.gaugeMm)
            assertEquals(code, 600, traction?.volts)
            assertEquals(code, NagoyaWave2Collection.THIRD_RAIL, traction?.collection)
            assertEquals(code, NagoyaWave2TractionClass.STANDARD_DC600_THIRD_RAIL, Engine.traction("nagoyasubway:$code"))
        }
        for (code in listOf("S", "T", "K")) {
            val traction = Engine.subwayTraction(code)
            assertEquals(code, NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, traction)
            assertEquals(code, 1_067, traction?.gaugeMm)
            assertEquals(code, 1_500, traction?.volts)
            assertEquals(code, NagoyaWave2Collection.OVERHEAD, traction?.collection)
            assertEquals(code, NagoyaWave2TractionClass.CAPE_DC1500_OVERHEAD, Engine.traction("nagoyasubway:$code"))
        }
        assertNull(Engine.subwayTraction("Z"))
        assertNull(Engine.traction("nagoyasubway:Z"))
        assertNull(Engine.traction("invalid"))
        assertNull(Engine.traction("nowhere:X"))
        assertEquals(NagoyaWave2TractionClass.STANDARD_DC1500_OVERHEAD, Engine.traction("kintetsu:E"))
        assertEquals(NagoyaWave2TractionClass.CAPE_NONELECTRIFIED, Engine.traction("jrcentral:CG"))
        assertEquals(listOf(1_067, 1_435), Engine.gauges("nagoyasubway"))
        assertEquals(listOf(1_067), Engine.gauges("meitetsu"))
        assertEquals(listOf(1_435), Engine.gauges("kintetsu"))

        // Every subway row of the tables agrees with the code table.
        for (item in Engine.envelopes) {
            val parsed = NagoyaWave2LineCode.parse(item.id) ?: continue
            if (parsed.operatorKey != Spec.SUBWAY_OPERATOR) continue
            assertEquals(item.id, Engine.subwayTraction(parsed.code), item.traction)
            assertTrue(item.id, item.combustionBan)
        }
    }

    // The loading-gauge guard

    @Test
    fun jrWideBodiesAreRefusedFromTheSubwayTunnelsThoughGaugeAndPowerMatch() {
        for (key in listOf("jrcentral-313", "jrcentral-315")) {
            val train = stock(key)
            assertEquals(2_978, train.widthMm)
            for (id in subwaySTK) {
                val line = envelope(id)
                assertEquals(Spec.SUBWAY_TUNNEL_MAX_WIDTH_MM, line.maxCarWidthMm)
                val cars = line.allowedCars.first()
                val found = codes(Engine.dispatchBlockers(train, line, cars))
                assertFalse(id, "gauge" in found)
                assertFalse(id, found.any { it.startsWith("traction:") })
                assertTrue("$key on $id: ${found.joinToString(";")}", "width:228" in found)
            }
            // The same train is welcome on the JR line itself.
            val cj = envelope("jrcentral:CJ")
            assertEquals(emptyList<NagoyaWave2DispatchBlocker>(), Engine.dispatchBlockers(train, cj, 4))
        }
    }

    @Test
    fun subwayAndMeitetsuThroughStockFitsTheTunnels() {
        for (key in listOf("nagoyasubway-6000", "nagoyasubway-n3000", "nagoyasubway-7000", "meitetsu-100-200", "meitetsu-300")) {
            val train = stock(key)
            assertTrue(key, train.widthMm <= Spec.SUBWAY_TUNNEL_MAX_WIDTH_MM)
            assertEquals(key, 1_067, train.gaugeMm)
            assertEquals(key, NagoyaWave2Propulsion.DC1500_PANTOGRAPH, train.propulsion)
        }
        val s6000 = stock("nagoyasubway-6000")
        assertEquals(listOf(20_000, 2_746, 4_140, 4, 3), listOf(s6000.lengthMm, s6000.widthMm, s6000.heightMm, s6000.doors, s6000.pantographs))
        val n3000 = stock("nagoyasubway-n3000")
        assertEquals(listOf(20_000, 2_746, 4_067, 4, 3), listOf(n3000.lengthMm, n3000.widthMm, n3000.heightMm, n3000.doors, n3000.pantographs))
    }

    // Same gauge, other supply

    @Test
    fun sameGaugeOtherSupplyStaysApart() {
        val kintetsu = stock("kintetsu-nagoya-commuter")
        val n1000 = stock("nagoyasubway-n1000")
        for (id in listOf("nagoyasubway:H", "nagoyasubway:M", "nagoyasubway:E")) {
            val found = codes(Engine.dispatchBlockers(kintetsu, envelope(id), 6))
            assertFalse(id, "gauge" in found)
            assertTrue(id, "traction:volts" in found)
            assertTrue(id, "traction:collection" in found)
        }
        val found = codes(Engine.dispatchBlockers(n1000, envelope("kintetsu:E"), 6))
        assertEquals(listOf("traction:volts", "traction:collection"), found)
        // A 1,067 mm subway train on a 1,435 mm line fails on every count.
        val n3000 = stock("nagoyasubway-n3000")
        assertEquals(
            listOf("gauge", "traction:volts", "traction:collection", "width:196"),
            codes(Engine.dispatchBlockers(n3000, envelope("nagoyasubway:H"), 6)),
        )
    }

    // Unwired line, fuel in tunnels

    @Test
    fun theUnwiredLineTakesOnlyTrainsThatCarryTheirPower() {
        val cg = envelope("jrcentral:CG")
        for (key in listOf("jrcentral-hc85", "jrcentral-kiha25", "jrcentral-kiha75")) {
            val train = stock(key)
            assertTrue(key, train.propulsion.burnsFuel)
            assertEquals(key, emptyList<NagoyaWave2DispatchBlocker>(), Engine.dispatchBlockers(train, cg, 2))
        }
        for (key in listOf("jrcentral-313", "jrcentral-315")) {
            val train = stock(key)
            val cars = train.formations.first { it in cg.allowedCars }
            assertEquals(key, listOf("traction:noWire"), codes(Engine.dispatchBlockers(train, cg, cars)))
        }
        assertEquals(0, stock("jrcentral-hc85").pantographs)
    }

    @Test
    fun fuelIsRefusedInSubwayTunnelsButNotUnderOpenWire() {
        val kiha75 = stock("jrcentral-kiha75")
        for (id in subwaySTK) {
            assertTrue(id, "traction:combustion" in codes(Engine.dispatchBlockers(kiha75, envelope(id), 4)))
        }
        assertEquals(emptyList<NagoyaWave2DispatchBlocker>(), Engine.dispatchBlockers(kiha75, envelope("jrcentral:CJ"), 4))
    }

    @Test
    fun formationsAreCheckedAgainstLineAndTrain() {
        val n3000 = stock("nagoyasubway-n3000")
        assertEquals(listOf("formationLine:8", "formationTrain:8"), codes(Engine.dispatchBlockers(n3000, envelope("nagoyasubway:T"), 8)))
        assertEquals(listOf("formationTrain:5"), codes(Engine.dispatchBlockers(n3000, envelope("nagoyasubway:S"), 5)))
        assertEquals(emptyList<NagoyaWave2DispatchBlocker>(), Engine.dispatchBlockers(n3000, envelope("nagoyasubway:T"), 6))
    }

    // Through running

    @Test
    fun throughRunningNeedsAJunction() {
        assertTrue(Engine.hasJunction("meitetsu:IY", "nagoyasubway:T"))
        assertTrue(Engine.hasJunction("nagoyasubway:K", "meitetsu:KM"))
        assertTrue(Engine.hasJunction("jrcentral:CG", "jrcentral:CA"))
        assertFalse(Engine.hasJunction("nagoyasubway:S", "meitetsu:IY"))
        assertEquals(
            "rejected:junction:nagoyasubway:S~meitetsu:IY;meitetsu:IY/formationLine:5",
            Engine.throughVerdict(listOf("nagoyasubway:S", "meitetsu:IY"), "nagoyasubway-6000", 5).code,
        )
        assertEquals(
            "rejected:unknownLine:nowhere:X",
            Engine.throughVerdict(listOf("nowhere:X"), "nagoyasubway-6000", 5).code,
        )
        assertEquals(
            "rejected:unknownTrain:ghost",
            Engine.throughVerdict(listOf("nagoyasubway:S"), "ghost", 5).code,
        )
        assertEquals(
            "rejected:noLegs",
            Engine.throughVerdict(emptyList(), "nagoyasubway-6000", 5).code,
        )
    }

    @Test
    fun theTwelveScenariosGiveTheirVerdicts() {
        assertEquals(12, Spec.scenarios.size)
        assertEquals(12, Spec.scenarios.map { it.id }.toSet().size)
        val verdicts = Engine.scenarioVerdicts()
        for ((scenario, row) in Spec.scenarios.zip(verdicts)) {
            assertEquals(scenario.id, row.id)
            assertEquals(scenario.id, scenario.expected, row.verdict.code)
        }
        assertEquals(6, verdicts.count { it.verdict.accepted })
    }

    // Standard cases and arithmetic

    @Test
    fun headwaysRoundHalfUpInTenthsOfAMinute() {
        assertEquals(46, Engine.headwayTenthMin(13))
        assertEquals(86, Engine.headwayTenthMin(7))
        assertEquals(100, Engine.headwayTenthMin(6))
        assertEquals(55, Engine.headwayTenthMin(11))
        assertEquals(38, Engine.headwayTenthMin(16))
        assertEquals(1_073, Engine.averageSpacingMetres(204, 20))
        assertThrows(IllegalArgumentException::class.java) { Engine.headwayTenthMin(0) }
        assertThrows(IllegalArgumentException::class.java) { Engine.averageSpacingMetres(204, 1) }
    }

    @Test
    fun theSixteenStandardCases() {
        val got = Engine.standardCases()
        assertEquals(16, got.size)
        assertEquals(Engine.expectedStandardCases, got)
    }

    // The fact ledger

    @Test
    fun everyMissingValueHasAPendingRow() {
        assertEquals(Spec.facts.size, Spec.facts.map { it.key }.toSet().size)
        for (evidence in NagoyaWave2Evidence.entries) {
            assertTrue(evidence.rawValue, Spec.facts.any { it.evidence == evidence })
        }
        for (item in Spec.lines) {
            if (item.stationCount == null) assertTrue(item.id, Spec.isPending("line.${item.id}.stationCount"))
            if (item.offpeakTph == null) assertTrue(item.id, Spec.isPending("line.${item.id}.offpeakTph"))
            if (item.maxKmh == null) assertTrue(item.id, Spec.isPending("line.${item.id}.maxKmh"))
        }
        for (item in Spec.rollingStock) {
            if (item.lengthMm == null || item.heightMm == null || item.doors == null) {
                assertTrue(item.key, Spec.isPending("train.${item.key}.dimensions"))
            }
        }
        assertEquals(48, Spec.pendingItems.size)
        assertFalse("the 2,978 mm width is sourced", Spec.isPending("train.jrcentral-313.widthMm"))
    }

    // Digest

    @Test
    fun fnv1a64KnownValues() {
        assertEquals(0xCBF2_9CE4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals(0xAF63_DC4C_8601_EC8CuL, Engine.fnv1a64("a"))
        assertEquals("000000000000000A", Engine.hex(0xAuL))
    }

    @Test
    fun theDigestIsPinnedHereAndInTheAudit() {
        assertEquals("digest 0x${Engine.hex(Engine.digest())}", Engine.CANONICAL_DIGEST, Engine.digest())
        val audit = repoText("tools/nagoya-map/nagoya_wave2_network_gauge_audit.py")
        assertTrue("the audit pins another digest", audit.contains("DIGEST_PINNED = 0x${Engine.hex(Engine.CANONICAL_DIGEST)}"))
        val lines = Engine.canonicalLines()
        assertEquals("decision|1575|NAGOYA-WAVE2-NETWORK-GAUGE-SPEC", lines.first())
        assertTrue("line|nagoyasubway:S|capeDc1500Overhead|1067|1500|191|21|吹上→今池:13:5|6|75|2750|5|1" in lines)
    }

    // Cross-platform zero-drift checks against original Swift sources & Python audit

    private fun repoText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private val specSwiftRaw: String by lazy { repoText("Sources/GamePresentation/NagoyaWave2NetworkGaugeSpec.swift") }
    private val engineSwiftRaw: String by lazy { repoText("Sources/GamePresentation/NagoyaWave2NetworkGaugeEngine.swift") }
    private val specSwift: String by lazy { specSwiftRaw.replace(Regex("//.*"), "") }
    private val engineSwift: String by lazy { engineSwiftRaw.replace(Regex("//.*"), "") }

    @Test
    fun everySwiftConstantMatches() {
        val specScalar = Regex("""public static let (\w+)(?:: [\w.]+)? = ([^\n\[]+)""")
            .findAll(specSwift)
            .associate { it.groupValues[1] to it.groupValues[2].trim() }
            .filterValues { !it.startsWith("[") && it.isNotEmpty() }

        fun normalize(raw: String): String = when {
            raw.startsWith("\"") && raw.endsWith("\"") -> raw.substring(1, raw.length - 1)
            raw.startsWith("0x") -> raw.drop(2).replace("_", "").toULong(16).toString()
            else -> raw.replace("_", "")
        }

        assertEquals(
            mapOf(
                "decision" to Spec.DECISION.toString(),
                "task" to Spec.TASK,
                "subwayOperator" to Spec.SUBWAY_OPERATOR,
                "subwayTunnelMaxWidthMm" to Spec.SUBWAY_TUNNEL_MAX_WIDTH_MM.toString(),
                "hidaDailyRoundTrips" to Spec.HIDA_DAILY_ROUND_TRIPS.toString(),
            ),
            specScalar.mapValues { (_, v) -> normalize(v) },
        )

        val subwayDictBlock = specSwift.substringAfter("subwayCodeTraction: [String: NagoyaWave2TractionClass] = [")
            .substringBefore("]")
        val swiftSubwayCodes = Regex(""""(\w+)":\s*\.(\w+)""").findAll(subwayDictBlock)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(Spec.subwayCodeTraction.mapValues { it.value.rawValue }, swiftSubwayCodes)

        val engineDigestMatch = Regex("""public static let canonicalDigest: UInt64 = (0x[0-9A-Fa-f_]+)""").find(engineSwift)
        assertEquals(Engine.CANONICAL_DIGEST.toString(), normalize(requireNotNull(engineDigestMatch).groupValues[1]))
    }

    @Test
    fun everySwiftEnumAndPropertiesMatch() {
        fun enumCases(source: String, name: String): List<String> {
            val body = source.substringAfter("public enum $name:").substringBefore("\n}")
            return Regex("""(?m)^    case (\w+)""").findAll(body).map { it.groupValues[1] }.toList()
        }

        assertEquals(NagoyaWave2Evidence.entries.map { it.rawValue }, enumCases(specSwift, "NagoyaWave2Evidence"))
        assertEquals(NagoyaWave2Collection.entries.map { it.rawValue }, enumCases(specSwift, "NagoyaWave2Collection"))
        assertEquals(NagoyaWave2TractionClass.entries.map { it.rawValue }, enumCases(specSwift, "NagoyaWave2TractionClass"))
        assertEquals(NagoyaWave2Propulsion.entries.map { it.rawValue }, enumCases(specSwift, "NagoyaWave2Propulsion"))

        assertEquals(
            listOf("gauge", "combustionInSubway", "noWire", "volts", "collection", "width", "formationNotOnLine", "formationNotBuilt"),
            enumCases(engineSwift, "NagoyaWave2DispatchBlocker"),
        )
        assertEquals(
            listOf("onLine", "noJunction", "unknownLine", "unknownTrain", "noLegs"),
            enumCases(engineSwift, "NagoyaWave2RouteBlocker"),
        )

        // Verify TractionClass and Propulsion switch mappings against Swift source.
        fun switchMap(source: String, enumName: String, prop: String): Map<String, String> {
            val enumBody = source.substringAfter("public enum $enumName:").substringBefore("\n}")
            val propBody = enumBody.substringAfter("var $prop:").substringBefore("\n    }")
            val map = LinkedHashMap<String, String>()
            for (match in Regex("""case ([^:\n]+):\s*([^\n]+)""").findAll(propBody)) {
                val value = match.groupValues[2].trim().removePrefix(".").replace("_", "")
                for (c in match.groupValues[1].split(",")) {
                    map[c.trim().removePrefix(".")] = value
                }
            }
            return map
        }

        assertEquals(
            NagoyaWave2TractionClass.entries.associate { it.rawValue to it.gaugeMm.toString() },
            switchMap(specSwift, "NagoyaWave2TractionClass", "gaugeMm"),
        )
        assertEquals(
            NagoyaWave2TractionClass.entries.associate { it.rawValue to it.volts.toString() },
            switchMap(specSwift, "NagoyaWave2TractionClass", "volts"),
        )
        assertEquals(
            NagoyaWave2TractionClass.entries.associate { it.rawValue to it.collection.rawValue },
            switchMap(specSwift, "NagoyaWave2TractionClass", "collection"),
        )
        assertEquals(
            NagoyaWave2Propulsion.entries.associate { it.rawValue to it.volts.toString() },
            switchMap(specSwift, "NagoyaWave2Propulsion", "volts"),
        )
        assertEquals(
            NagoyaWave2Propulsion.entries.associate { it.rawValue to it.collection.rawValue },
            switchMap(specSwift, "NagoyaWave2Propulsion", "collection"),
        )
    }

    @Test
    fun everySwiftTableAndCopyMatches() {
        fun <E : Enum<E>> byRaw(entries: List<E>, raw: (E) -> String, value: String): E =
            requireNotNull(entries.firstOrNull { raw(it) == value }) { "unknown raw value: $value" }

        fun parsePeakSegments(rawList: String): List<NagoyaWave2PeakSegment> =
            NagoyaSwiftParser.extractCalls(rawList, "NagoyaWave2PeakSegment").map { call ->
                val parts = NagoyaSwiftParser.splitTopLevel(call)
                val label = NagoyaSwiftParser.unquote(parts[0])
                val named = NagoyaSwiftParser.parseNamedArgs(parts.drop(1))
                NagoyaWave2PeakSegment(
                    label = label,
                    tph = named.int("tph"),
                    cars = named.optIntOrNull("cars"),
                )
            }

        val swiftLines = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2Line").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2Line(
                id = m.str("id"),
                nameJA = m.str("nameJA"),
                from = m.str("from"),
                to = m.str("to"),
                traction = byRaw(NagoyaWave2TractionClass.entries, { it.rawValue }, m.enumRaw("traction")),
                lengthTenthKm = m.int("lengthTenthKm"),
                stationCount = m.optInt("stationCount"),
                peak = parsePeakSegments(m.raw("peak")),
                offpeakTph = m.optInt("offpeakTph"),
                maxKmh = m.optInt("maxKmh"),
                maxCarWidthMm = m.int("maxCarWidthMm"),
                allowedCars = m.intList("allowedCars"),
                combustionBan = m.bool("combustionBan"),
            )
        }
        assertEquals(swiftLines, Spec.lines)

        val swiftNeighbours = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2NeighbourLine").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2NeighbourLine(
                id = m.str("id"),
                nameJA = m.str("nameJA"),
                traction = byRaw(NagoyaWave2TractionClass.entries, { it.rawValue }, m.enumRaw("traction")),
                maxCarWidthMm = m.int("maxCarWidthMm"),
                allowedCars = m.intList("allowedCars"),
                combustionBan = m.bool("combustionBan"),
            )
        }
        assertEquals(swiftNeighbours, Spec.neighbours)

        val swiftRollingStock = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2RollingStock").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2RollingStock(
                key = m.str("key"),
                nameJA = m.str("nameJA"),
                gaugeMm = m.int("gaugeMm"),
                propulsion = byRaw(NagoyaWave2Propulsion.entries, { it.rawValue }, m.enumRaw("propulsion")),
                lengthMm = m.optInt("lengthMm"),
                widthMm = m.int("widthMm"),
                heightMm = m.optInt("heightMm"),
                doors = m.optInt("doors"),
                formations = m.intList("formations"),
                pantographs = m.optInt("pantographs"),
            )
        }
        assertEquals(swiftRollingStock, Spec.rollingStock)

        val swiftJunctions = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2Junction").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2Junction(
                station = m.str("station"),
                lineA = m.str("lineA"),
                lineB = m.str("lineB"),
            )
        }
        assertEquals(swiftJunctions, Spec.junctions)

        val swiftScenarios = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2Scenario").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2Scenario(
                id = m.str("id"),
                legs = m.strList("legs"),
                trainKey = m.str("trainKey"),
                cars = m.int("cars"),
                expected = m.str("expected"),
            )
        }
        assertEquals(swiftScenarios, Spec.scenarios)

        val swiftFacts = NagoyaSwiftParser.extractCalls(specSwift, "NagoyaWave2Fact").map { call ->
            val parts = NagoyaSwiftParser.splitTopLevel(call)
            NagoyaWave2Fact(
                key = NagoyaSwiftParser.unquote(parts[0]),
                evidence = byRaw(NagoyaWave2Evidence.entries, { it.rawValue }, parts[1].removePrefix(".")),
                note = NagoyaSwiftParser.unquote(parts[2]),
            )
        }
        assertEquals(swiftFacts, Spec.facts)

        val expectedCasesBlock = engineSwift.substringAfter("expectedStandardCases: [NagoyaWave2StandardCase] = [")
            .substringBefore("]")
        val swiftExpectedCases = NagoyaSwiftParser.extractCalls(expectedCasesBlock, "NagoyaWave2StandardCase").map { call ->
            val m = NagoyaSwiftParser.parseNamedArgs(NagoyaSwiftParser.splitTopLevel(call))
            NagoyaWave2StandardCase(id = m.str("id"), value = m.int("value"))
        }
        assertEquals(swiftExpectedCases, Engine.expectedStandardCases)
    }

    @Test
    fun swiftTestListMatches() {
        val swiftTests = repoText("Tests/GamePresentationTests/NagoyaWave2NetworkGaugeTests.swift")
        val swiftTestNames = Regex("""func (test\w+)\(\)""").findAll(swiftTests).map { it.groupValues[1] }.toList()
        assertEquals(
            listOf(
                "testWave2HasSevenLinesAllOnCapeGauge",
                "testTheTakayamaLineIsWhollyUnwired",
                "testLineCodesParse",
                "testTheSubwayIsNeverOneGauge",
                "testJRWideBodiesAreRefusedFromTheSubwayTunnelsThoughGaugeAndPowerMatch",
                "testSubwayAndMeitetsuThroughStockFitsTheTunnels",
                "testSameGaugeOtherSupplyStaysApart",
                "testTheUnwiredLineTakesOnlyTrainsThatCarryTheirPower",
                "testFuelIsRefusedInSubwayTunnelsButNotUnderOpenWire",
                "testFormationsAreCheckedAgainstLineAndTrain",
                "testThroughRunningNeedsAJunction",
                "testTheTwelveScenariosGiveTheirVerdicts",
                "testHeadwaysRoundHalfUpInTenthsOfAMinute",
                "testTheSixteenStandardCases",
                "testEveryMissingValueHasAPendingRow",
                "testFNV1a64KnownValues",
                "testTheDigestIsPinnedHereAndInTheAudit",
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
            "NagoyaWave2NetworkGaugeSpec.swift changed: carry it over, then update this lock",
            "c7487c3189ebef69",
            lock(specSwift),
        )
        assertEquals(
            "NagoyaWave2NetworkGaugeEngine.swift changed: carry it over, then update this lock",
            "a0cef870e1550db6",
            lock(engineSwift),
        )
    }
}

/** Minimal balanced-parenthesis Swift constructor-call parser for cross-platform drift checks. */
private object NagoyaSwiftParser {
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

    fun unquote(text: String): String {
        require(text.startsWith("\"") && text.endsWith("\"")) { "not a quoted string: $text" }
        return text.substring(1, text.length - 1)
    }

    fun parseNamedArgs(parts: List<String>): NamedArgs {
        val map = LinkedHashMap<String, String>()
        for (part in parts) {
            val colon = part.indexOf(':')
            require(colon > 0) { "expected label:value in $part" }
            map[part.substring(0, colon).trim()] = part.substring(colon + 1).trim()
        }
        return NamedArgs(map)
    }

    class NamedArgs(private val values: Map<String, String>) {
        fun raw(key: String): String = requireNotNull(values[key]) { "missing arg $key" }
        fun str(key: String): String = unquote(raw(key))
        fun int(key: String): Int = raw(key).replace("_", "").toInt()
        fun optInt(key: String): Int? = raw(key).let { if (it == "nil") null else it.replace("_", "").toInt() }
        fun optIntOrNull(key: String): Int? = values[key]?.let { if (it == "nil") null else it.replace("_", "").toInt() }
        fun bool(key: String): Boolean = raw(key).toBooleanStrict()
        fun enumRaw(key: String): String = raw(key).removePrefix(".")
        fun intList(key: String): List<Int> = parseBracketList(raw(key)).map { it.replace("_", "").toInt() }
        fun strList(key: String): List<String> = parseBracketList(raw(key)).map(::unquote)

        private fun parseBracketList(text: String): List<String> {
            require(text.startsWith("[") && text.endsWith("]")) { "not a list: $text" }
            val inside = text.substring(1, text.length - 1).trim()
            return if (inside.isEmpty()) emptyList() else splitTopLevel(inside)
        }
    }
}
