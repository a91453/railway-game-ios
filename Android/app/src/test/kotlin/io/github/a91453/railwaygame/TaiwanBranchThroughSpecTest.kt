package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TaiwanBranchThroughSpec as Spec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.floor

/**
 * Decision 2109: the Android copy of iOS's decision 1386 & 1402
 * (`Tests/GamePresentationStandaloneTests/TaiwanBranchThroughTests.swift`),
 * plus cross-platform zero-drift checks against `TaiwanBranchThroughSpec.swift`,
 * GameCore / GamePresentation constants, `tra_branch_runs.json` and
 * `tools/taiwan-map/taiwan_branch_through_spec.json`.
 */
class TaiwanBranchThroughSpecTest {
    private val specPath = "Sources/GamePresentation/TaiwanBranchThroughSpec.swift"
    private val swiftTestsPath = "Tests/GamePresentationStandaloneTests/TaiwanBranchThroughTests.swift"
    private val contractJsonPath = "tools/taiwan-map/taiwan_branch_through_spec.json"
    private val saleDataJsonPath = "RailwayGameApp/Resources/RealRailways/tra_branch_runs.json"

    @Suppress("UNCHECKED_CAST")
    private fun obj(value: Any?): Map<String, Any?> = value as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun arr(value: Any?): List<Any?> = value as List<Any?>

    private fun str(value: Any?): String = value as String

    private fun bool(value: Any?): Boolean = value as Boolean

    private fun numInt(value: Any?): Int = (value as StyleJsonNumber).text.toInt()

    private fun numLong(value: Any?): Long = (value as StyleJsonNumber).text.toLong()

    private fun numDouble(value: Any?): Double = (value as StyleJsonNumber).text.toDouble()

    private fun contractJson(): Map<String, Any?> =
        obj(StyleJson.parse(StringsAndWiringTestSources.repositoryFile(contractJsonPath).readText()))

    private fun saleDataJson(): Map<String, Any?> =
        obj(StyleJson.parse(StringsAndWiringTestSources.repositoryFile(saleDataJsonPath).readText()))

    private fun <T> contractKeys(table: Map<String, T>, source: (T) -> Spec.Source): Set<String> =
        table.filterValues { source(it) == Spec.Source.CONTRACT }.keys

    private fun emu3000(): Spec.Consist = checkNotNull(Spec.consists["EMU3000"])

    private fun pushPull(): Spec.Consist = checkNotNull(Spec.consists["PUSHPULL"])

    // Zero drift against the contract JSON

    @Test
    fun headerMatchesContract() {
        val file = contractJson()
        assertEquals(numInt(file["decision"]), Spec.CONTRACT_DECISION)
        assertEquals(str(file["task"]), Spec.CONTRACT_TASK)
        assertEquals(bool(file["testDataOnly"]), Spec.TEST_DATA_ONLY)
    }

    @Test
    fun soldBranchesMatchContract() {
        val branches = obj(contractJson()["soldBranches"])
        assertEquals(branches.keys, contractKeys(Spec.soldBranches) { it.source })
        for ((network, raw) in branches) {
            val row = obj(raw)
            val line = checkNotNull(Spec.soldBranches[network]) { network }
            assertEquals(network, line.network)
            assertEquals(network, arr(row["stops"]).map(::str), line.stops)
            assertEquals(network, arr(row["platformTracks"]).map(::numInt), line.platformTracks)
            assertEquals(network, numInt(row["weeklyPassengerRuns"]), line.weeklyPassengerRuns)
        }
    }

    @Test
    fun segmentsMatchContract() {
        val segments = obj(contractJson()["segments"])
        assertEquals(segments.keys, contractKeys(Spec.segments) { it.source })
        for ((id, raw) in segments) {
            val row = obj(raw)
            val segment = checkNotNull(Spec.segments[id]) { id }
            assertEquals(id, segment.id)
            assertEquals(id, numInt(row["tracks"]), segment.tracks)
            assertEquals(id, bool(row["electrified"]), segment.electrified)
            assertEquals(id, row["stops"]?.let { arr(it).map(::str) }, segment.stops)
            assertEquals(id, row["platformTracks"]?.let { arr(it).map(::numInt) }, segment.platformTracks)
            assertEquals(id, row["blockLimits"]?.let { arr(it).map(::str) }, segment.blockLimits)
        }
    }

    @Test
    fun routesAndTransferMatchContract() {
        val file = contractJson()
        val routes = obj(file["routes"])
        assertEquals(routes.keys, contractKeys(Spec.routes) { it.source })
        for ((id, raw) in routes) {
            val row = obj(raw)
            val route = checkNotNull(Spec.routes[id]) { id }
            assertEquals(id, route.id)
            assertEquals(id, str(row["from"]), route.from)
            assertEquals(id, str(row["to"]), route.to)
            assertEquals(id, arr(row["legs"]).map(::str), route.legs)
            assertEquals(id, arr(row["junctions"]).map(::str), route.junctions)
            assertEquals(id, str(row["stock"]), route.stock)
            assertEquals(id, row["weeklyMatchedRuns"]?.let(::numInt), route.weeklyMatchedRuns)
            assertEquals(id, row["gapSeconds"]?.let { arr(it).map(::numInt) }, route.gapSeconds)
        }
        val transfer = obj(file["transfer"])
        assertEquals(str(transfer["station"]), Spec.transfer.station)
        assertEquals(arr(transfer["between"]).map(::str), Spec.transfer.between)
        assertEquals(bool(transfer["directRun"]), Spec.transfer.directRun)
    }

    @Test
    fun platformsMatchContract() {
        val platforms = obj(contractJson()["platforms"])
        assertEquals(numLong(platforms["unitsPerMetre"]), Spec.UNITS_PER_METRE)
        assertEquals(numLong(platforms["standardPitch"]), Spec.STANDARD_PITCH)
        assertEquals(1402, numInt(platforms["decision"]))
        assertEquals(numInt(platforms["branchCars"]), Spec.BRANCH_CARS)
        assertEquals(numInt(platforms["easternTrunkCars"]), Spec.EASTERN_TRUNK_CARS)
        assertEquals(arr(platforms["easternTrunkLines"]).map(::str), Spec.easternTrunkLines)
        assertEquals(arr(platforms["traOverrides"]).map(::str), Spec.traOverrides)
        assertEquals(arr(platforms["conservative"]).map(::str), Spec.conservative)
        assertEquals(obj(platforms["sources"]).keys - "emu3000Calls", Spec.readingSources.toSet())

        val consists = obj(platforms["consists"])
        assertEquals(consists.keys, Spec.consists.keys)
        for ((code, raw) in consists) {
            val row = obj(raw)
            val consist = checkNotNull(Spec.consists[code]) { code }
            assertEquals(code, consist.code)
            assertEquals(Spec.Source.CONTRACT, consist.source)
            assertEquals(code, numInt(row["cars"]), consist.cars)
            assertEquals(code, numLong(row["pitch"]), consist.pitch)
            assertEquals(code, numLong(row["centreSpan"]), consist.centreSpan)
            assertEquals(code, numDouble(row["overhangEachEnd"]), consist.overhangEachEndHalves.toDouble() / 2.0, 0.0)
            assertEquals(code, numLong(row["required"]), consist.realLength)
            assertEquals(code, numLong(row["acquisition"]), consist.acquisitionPlatform)
            assertEquals(code, numLong(row["shortfall"]), consist.shortfall)
            assertEquals(code, numLong(row["minimumMetres"]), consist.minimumMetres)
        }

        val stations = arr(platforms["stations"]).map(::obj)
        assertEquals(stations.size, Spec.longConsistStations.size)
        for ((station, row) in Spec.longConsistStations.zip(stations)) {
            val name = str(row["name"])
            assertEquals(name, station.name)
            assertEquals(name, str(row["code"]), station.code)
            assertEquals(name, row["passingTracks"]?.let(::numInt), station.passingTracks)
            assertEquals(name, numLong(row["plannedMetres"]), station.plannedMetres)
            assertEquals(name, obj(row["readings"]).mapValues { numDouble(it.value) }, station.readings)
            assertEquals(name, arr(row["shortFor"]).map(::str), station.shortFor)
            assertEquals(name, numInt(row["emu3000Calls"]), station.emu3000Calls)
        }
    }

    // The additions and the game's own numbers

    @Test
    fun branchesMatchBundledSaleData() {
        val sale = arr(saleDataJson()["lines"]).map(::obj).associateBy { str(it["network"]) }
        val realLineSwift = swift("Sources/GamePresentation/RealLineAcquisition.swift")
        val doubleTrackLine = Regex("""static let doubleTrack: Set<String> = \[([^\]]+)]""").find(realLineSwift)!!.groupValues[1]
        val swiftDoubleTrack = Regex(""""([^"]+)"""").findAll(doubleTrackLine).map { it.groupValues[1] }.toSet()

        for ((network, line) in Spec.soldBranches) {
            val row = checkNotNull(sale[network]) { network }
            val stops = arr(row["stops"]).map(::str)
            val tracks = obj(row["tracks"]).mapValues { numInt(it.value) }
            assertEquals(network, stops, line.stops)
            assertEquals(network, stops.map { tracks[it] ?: 0 }, line.platformTracks)
            assertTrue(network, "\"$network\": (" in realLineSwift)
            val segment = checkNotNull(Spec.segments[network]) { network }
            assertEquals(network, network in swiftDoubleTrack, segment.tracks == 2)
        }
        assertEquals(Spec.Source.BUNDLED_SALE_DATA, Spec.soldBranches["JIJI"]?.source)
        assertEquals(Spec.Source.BUNDLED_SALE_DATA, Spec.soldBranches["SHALUN"]?.source)
    }

    @Test
    fun consistsMatchGameCore() {
        val worldCoordSwift = swift("Sources/GameCore/Geometry/WorldCoordinate.swift")
        val trainLengthSwift = swift("Sources/GameCore/Railway/TrainLength.swift")
        val trainCatalogSwift = swift("Sources/GameCore/Railway/TrainTypeCatalog.swift")
        val realLineSwift = swift("Sources/GamePresentation/RealLineAcquisition.swift")

        val unitsPerMetre = Regex("""public static let unitsPerMetre: Int64 = ([\d_]+)""")
            .find(worldCoordSwift)!!.groupValues[1].replace("_", "").toLong()
        val carLength = Regex("""public static let carLength: Int64 = ([\d_]+)""")
            .find(trainLengthSwift)!!.groupValues[1].replace("_", "").toLong()
        val realStandardCarLength = Regex("""public static let realStandardCarLength: Int64 = ([\d_]+)""")
            .find(trainLengthSwift)!!.groupValues[1].replace("_", "").toLong()
        val carsPerTrain = Regex("""static let carsPerTrain = (\d+)""")
            .find(realLineSwift)!!.groupValues[1].toInt()

        fun worldUnits(metres: Long, tenths: Long): Long = ((metres * 10L + tenths) * unitsPerMetre + 5L) / 10L
        assertTrue("EMU3000 20.3 m in TrainTypeCatalog", "performance: .emu3000" in trainCatalogSwift && "carMetres: (20, 3)" in trainCatalogSwift)
        assertTrue("Push-pull 20.3 m in TrainTypeCatalog", "performance: .pushPull" in trainCatalogSwift)

        assertEquals(unitsPerMetre, Spec.UNITS_PER_METRE)
        assertEquals(carLength, Spec.STANDARD_PITCH)
        assertEquals(carsPerTrain, Spec.BRANCH_CARS)
        assertEquals(worldUnits(20, 3), emu3000().pitch)
        assertEquals(worldUnits(20, 3), pushPull().pitch)
        assertEquals(realStandardCarLength, Spec.branchConsist.pitch)

        // Decision 1781: legacy 16 m acquisition formula vs real car lengths.
        assertEquals(13_312L, emu3000().acquisitionPlatform)
        assertEquals(15_360L, pushPull().acquisitionPlatform)
        assertEquals(15_588L, emu3000().realLength)
        assertEquals(18_186L, pushPull().realLength)
    }

    // Platforms

    @Test
    fun longConsistsAtTheAcquisitionPlatform() {
        val standard = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.STANDARD_FORMULA)
        val real = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.REAL_CAR_LENGTH)
        for ((consist, metres, shortfall) in listOf(
            Triple(emu3000(), 208.0, 35.5625),
            Triple(pushPull(), 240.0, 44.15625),
        )) {
            val platform = listOf(TaiwanLongConsistPlatformValidator.Platform(station = "瑞芳", length = consist.acquisitionPlatform))
            assertEquals(metres, consist.acquisitionPlatform.toDouble() / 64.0, 0.0)
            assertTrue(consist.code, standard.check(consist, at = platform).accepted)
            val verdict = real.check(consist, at = platform)
            assertFalse(consist.code, verdict.accepted)
            assertEquals(listOf("瑞芳"), verdict.affectedStations)
            assertEquals(consist.code, shortfall, verdict.minimumExtension.toDouble() / 64.0, 0.0)
        }
        assertEquals(243.5625, real.required(emu3000()).toDouble() / 64.0, 0.0)
        assertEquals(284.15625, real.required(pushPull()).toDouble() / 64.0, 0.0)
        assertEquals(
            36L,
            real.check(emu3000(), at = listOf(TaiwanLongConsistPlatformValidator.Platform("瑞芳", 13_312L))).minimumExtensionMetres,
        )
    }

    @Test
    fun wholeMetreThresholds() {
        val real = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.REAL_CAR_LENGTH)
        fun fits(consist: Spec.Consist, metres: Long): Boolean =
            real.check(consist, at = listOf(TaiwanLongConsistPlatformValidator.Platform("花蓮", metres * 64L))).accepted

        assertFalse(fits(emu3000(), 243L))
        assertTrue(fits(emu3000(), 244L))
        assertFalse(fits(pushPull(), 284L))
        assertTrue(fits(pushPull(), 285L))
    }

    @Test
    fun corridorUpgradedAndAsBought() {
        val real = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.REAL_CAR_LENGTH)
        val names = Spec.longConsistStations.map { it.name }
        assertEquals(28, names.size)
        for (consist in listOf(emu3000(), pushPull())) {
            val bought = real.checkCorridor(consist, upgraded = false)
            assertFalse(consist.code, bought.accepted)
            assertEquals(consist.code, names, bought.affectedStations)
        }
        // Decision 1402's real platforms: EMU3000 misses 3 stations, push-pull misses 7; Fuli's 285 m holds it.
        val emu = real.checkCorridor(emu3000(), upgraded = true)
        assertEquals(listOf("康樂", "金崙", "瀧溪"), emu.affectedStations)
        assertEquals(43.5625, emu.minimumExtension.toDouble() / 64.0, 0.0)
        val pushPullVerdict = real.checkCorridor(pushPull(), upgraded = true)
        assertEquals(listOf("志學", "林榮新光", "關山", "鹿野", "康樂", "金崙", "瀧溪"), pushPullVerdict.affectedStations)
        assertEquals(84.15625, pushPullVerdict.minimumExtension.toDouble() / 64.0, 0.0)
        assertFalse("富里" in pushPullVerdict.affectedStations)
        assertEquals(9_216L, Spec.easternTrunkPlatform)
        assertEquals(99.5625, real.checkCorridor(emu3000(), upgraded = false).minimumExtension.toDouble() / 64.0, 0.0)
        assertEquals(140.15625, real.checkCorridor(pushPull(), upgraded = false).minimumExtension.toDouble() / 64.0, 0.0)
    }

    @Test
    fun stationVerdictsMatchDecision1402() {
        val real = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.REAL_CAR_LENGTH)
        val emu = emu3000()
        val conservative = mutableListOf<String>()
        for (station in Spec.longConsistStations) {
            val platform = listOf(
                TaiwanLongConsistPlatformValidator.Platform(station.name, station.plannedMetres * Spec.UNITS_PER_METRE),
            )
            val short = Spec.consists.keys.sorted().filter { code ->
                Spec.consists[code]?.let { !real.check(it, at = platform).accepted } ?: false
            }
            assertEquals(station.name, short, station.shortFor)
            assertTrue(station.name, station.readings.keys.all { it in Spec.readingSources })
            if (!real.check(emu, at = platform).accepted &&
                station.readings.values.any { it >= emu.minimumMetres.toDouble() }
            ) {
                conservative += station.name
            }
            if (station.readings.isEmpty()) continue
            val official = station.readings.filterKeys { it != "osm" }.values
            val adopted = official.minOrNull() ?: station.readings["osm"] ?: 0.0
            assertEquals(station.name, floor(adopted).toLong(), station.plannedMetres)
        }
        assertEquals(Spec.conservative, conservative)
        val south = Spec.longConsistStations.dropWhile { it.name != "蘇澳新" }
        assertEquals(24, south.size)
        assertTrue(south.all { it.emu3000Calls > 0 && it.readings.isNotEmpty() })
        assertTrue(Spec.longConsistStations.take(4).all { it.readings.isEmpty() && it.plannedMetres == 285L })
    }

    @Test
    fun longConsistsRefusedOnBranchesAndDR1000Fits() {
        for (basis in TaiwanLongConsistPlatformValidator.Basis.entries) {
            val validator = TaiwanLongConsistPlatformValidator(basis)
            for ((network, line) in Spec.soldBranches) {
                for (consist in listOf(emu3000(), pushPull())) {
                    val verdict = validator.check(consist, onBranch = network)
                    assertNotNull("${consist.code} $network", verdict)
                    verdict!!
                    assertFalse("${consist.code} $network", verdict.accepted)
                    assertEquals(network, line.stops, verdict.affectedStations)
                }
                assertEquals(network, true, validator.check(Spec.branchConsist, onBranch = network)?.accepted)
            }
            assertNull(validator.check(Spec.branchConsist, onBranch = "宜蘭線"))
        }
        assertEquals(4_096L, Spec.branchPlatform)
        assertEquals(3_840L, Spec.branchConsist.realLength)
    }

    // Wire

    @Test
    fun electricTrainsBarredFromUnwiredBranches() {
        val validator = TaiwanBranchThroughValidator()
        for (id in Spec.routes.keys) {
            assertEquals(id, TaiwanBranchThroughValidator.Verdict.Compatible, validator.checkOwnStock(route = id))
            assertEquals(id, TaiwanBranchThroughValidator.Verdict.Compatible, validator.check(route = id, stock = "DR1000"))
        }
        assertEquals(
            TaiwanBranchThroughValidator.Verdict.Rejected(unwiredLegs = listOf("PINGXI", "SHENAO"), wireEnds = listOf("三貂嶺", "瑞芳")),
            validator.check(route = "pingxiShenao", stock = "EMU800"),
        )
        assertEquals(
            TaiwanBranchThroughValidator.Verdict.Rejected(unwiredLegs = listOf("NEIWAN"), wireEnds = listOf("竹中")),
            validator.check(route = "hsinchuNeiwan", stock = "EMU3000"),
        )
        assertEquals(
            TaiwanBranchThroughValidator.Verdict.Rejected(unwiredLegs = listOf("JIJI"), wireEnds = listOf("二水")),
            validator.check(route = "ershuiCheting", stock = "PUSHPULL"),
        )
        assertEquals(TaiwanBranchThroughValidator.Verdict.Compatible, validator.check(route = "hsinchuLiujia", stock = "EMU3000"))
        assertEquals(TaiwanBranchThroughValidator.Verdict.Compatible, validator.check(route = "tainanShalun", stock = "EMU3000"))
        assertEquals(TaiwanBranchThroughValidator.Verdict.Unknown("nowhere"), validator.check(route = "nowhere", stock = "EMU800"))
        assertEquals(TaiwanBranchThroughValidator.Verdict.Unknown("nowhere"), validator.checkOwnStock(route = "nowhere"))
        assertEquals(TaiwanBranchThroughValidator.Verdict.Unknown("STEAM"), validator.check(route = "tainanShalun", stock = "STEAM"))
    }

    @Test
    fun routesJoinAtTheirJunctions() {
        fun stops(leg: String): List<String> =
            checkNotNull(Spec.segments[leg]?.stops ?: Spec.soldBranches[leg]?.stops) { leg }

        for ((id, route) in Spec.routes) {
            assertEquals(id, route.legs.size - 1, route.junctions.size)
            assertTrue(id, route.from in stops(route.legs.first()))
            assertTrue(id, route.to in stops(route.legs.last()))
            for ((index, junction) in route.junctions.withIndex()) {
                assertTrue("$id $junction", junction in stops(route.legs[index]))
                assertTrue("$id $junction", junction in stops(route.legs[index + 1]))
            }
        }
        val handovers = Spec.routes.values.flatMap { it.junctions }.toSet()
        assertTrue(handovers.containsAll(listOf("瑞芳", "竹中", "二水", "中洲")))
        assertFalse(Spec.transfer.directRun)
    }

    /** Additional boundary assertions for wholeMetres, shortfall clamping and empty platform lists. */
    @Test
    fun boundaryCalculationsAndEmptyPlatforms() {
        assertEquals(0L, Spec.wholeMetres(0L))
        assertEquals(1L, Spec.wholeMetres(1L))
        assertEquals(1L, Spec.wholeMetres(64L))
        assertEquals(2L, Spec.wholeMetres(65L))
        // DR1000 real length (3,840) <= acquisition platform (4,096): shortfall clamps to 0.
        assertEquals(0L, Spec.branchConsist.shortfall)
        assertEquals(60L, Spec.branchConsist.minimumMetres)
        assertEquals(2_560L, Spec.branchConsist.centreSpan)
        assertEquals(1_280L, Spec.branchConsist.overhangEachEndHalves)
        assertEquals(3_072L, Spec.branchConsist.standardLength)

        val emptyVerdict = TaiwanLongConsistPlatformValidator(TaiwanLongConsistPlatformValidator.Basis.REAL_CAR_LENGTH)
            .check(emu3000(), at = emptyList())
        assertTrue(emptyVerdict.accepted)
        assertEquals(0L, emptyVerdict.minimumExtension)
        assertEquals(0L, emptyVerdict.minimumExtensionMetres)
    }

    // Cross-platform zero-drift checks against Swift sources

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private fun body(source: String, kind: String, name: String, indent: Int = 0): String {
        val pad = " ".repeat(indent)
        val regex = Regex("""^$pad(?:public )?$kind $name\b[^{]*\{\n(.*?)^$pad\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return regex.findAll(source).single().groupValues[1]
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        }
        return hash.toString(16)
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift(swiftTestsPath))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(14, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun swiftEnumsAndStructsMatch() {
        val spec = swift(specPath)

        fun enumCases(text: String) = Regex("""(?m)^ {8}case (\w+)""").findAll(text).map { it.groupValues[1] }.toList()

        assertEquals(enumCases(body(spec, "enum", "Source", indent = 4)), Spec.Source.entries.map { it.rawValue })
        assertEquals(enumCases(body(spec, "enum", "Traction", indent = 4)), Spec.Traction.entries.map { it.rawValue })
        assertEquals(enumCases(body(spec, "enum", "Basis", indent = 4)), TaiwanLongConsistPlatformValidator.Basis.entries.map { it.rawValue })

        val verdictCases = enumCases(body(spec, "enum", "Verdict", indent = 4)).toSet()
        val kotlinVerdictCases = TaiwanBranchThroughValidator.Verdict::class.java.declaredClasses
            .filter { !it.isSynthetic && TaiwanBranchThroughValidator.Verdict::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(verdictCases, kotlinVerdictCases)

        fun checkFields(swiftText: String, type: Class<*>) {
            val swiftFields = Regex("""(?m)^ {8}public let (\w+): [^{\n]+$""").findAll(swiftText).map { it.groupValues[1] }.toList()
            val kotlinFields = type.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(type.simpleName, swiftFields, kotlinFields)
        }
        checkFields(body(spec, "struct", "BranchLine", indent = 4), Spec.BranchLine::class.java)
        checkFields(body(spec, "struct", "Segment", indent = 4), Spec.Segment::class.java)
        checkFields(body(spec, "struct", "Route", indent = 4), Spec.Route::class.java)
        checkFields(body(spec, "struct", "Transfer", indent = 4), Spec.Transfer::class.java)
        checkFields(body(spec, "struct", "Consist", indent = 4), Spec.Consist::class.java)
        checkFields(body(spec, "struct", "LongConsistStation", indent = 4), Spec.LongConsistStation::class.java)
        checkFields(body(spec, "struct", "Platform", indent = 4), TaiwanLongConsistPlatformValidator.Platform::class.java)
        checkFields(body(spec, "struct", "Short", indent = 4), TaiwanLongConsistPlatformValidator.Short::class.java)
        checkFields(body(spec, "struct", "Verdict", indent = 4), TaiwanLongConsistPlatformValidator.Verdict::class.java)
    }

    @Test
    fun swiftConstantsAndTablesMatchRowByRow() {
        val spec = swift(specPath)
        val specBody = body(spec, "enum", "TaiwanBranchThroughSpec")

        assertEquals(Regex("""static let contractDecision = (\d+)""").find(specBody)!!.groupValues[1].toInt(), Spec.CONTRACT_DECISION)
        assertEquals(Regex("""static let contractTask = "([^"]+)"""").find(specBody)!!.groupValues[1], Spec.CONTRACT_TASK)
        assertEquals(Regex("""static let testDataOnly = (true|false)""").find(specBody)!!.groupValues[1] == "true", Spec.TEST_DATA_ONLY)
        assertEquals(Regex("""static let unitsPerMetre: Int64 = ([\d_]+)""").find(specBody)!!.groupValues[1].replace("_", "").toLong(), Spec.UNITS_PER_METRE)
        assertEquals(Regex("""static let standardPitch: Int64 = ([\d_]+)""").find(specBody)!!.groupValues[1].replace("_", "").toLong(), Spec.STANDARD_PITCH)
        assertEquals(Regex("""static let branchCars = (\d+)""").find(specBody)!!.groupValues[1].toInt(), Spec.BRANCH_CARS)
        assertEquals(Regex("""static let easternTrunkCars = (\d+)""").find(specBody)!!.groupValues[1].toInt(), Spec.EASTERN_TRUNK_CARS)

        fun stringList(name: String): List<String> =
            Regex("""static let $name(?:: \[String])? = \[([^\]]*)]""").find(specBody)!!.groupValues[1]
                .let { Regex(""""([^"]+)"""").findAll(it).map { m -> m.groupValues[1] }.toList() }

        assertEquals(stringList("easternTrunkLines"), Spec.easternTrunkLines)
        assertEquals(stringList("traOverrides"), Spec.traOverrides)
        assertEquals(stringList("conservative"), Spec.conservative)
        assertEquals(stringList("readingSources"), Spec.readingSources)

        // All 6 soldBranches, 10 segments, 5 routes, 2 consists, 4 traction entries, 28 longConsistStations.
        fun mapKeys(name: String): Set<String> {
            val block = Regex("""static let $name: \[String: \w+] = \[(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
                .find(specBody)!!.groupValues[1]
            return Regex(""""([^"]+)": """).findAll(block).map { it.groupValues[1] }.toSet()
        }
        assertEquals(mapKeys("soldBranches"), Spec.soldBranches.keys)
        assertEquals(mapKeys("segments"), Spec.segments.keys)
        assertEquals(mapKeys("routes"), Spec.routes.keys)
        assertEquals(mapKeys("consists"), Spec.consists.keys)

        val tractionBlock = Regex("""static let traction: \[String: Traction] = \[(.*?)]""", RegexOption.DOT_MATCHES_ALL)
            .find(specBody)!!.groupValues[1]
        val swiftTraction = Regex(""""([^"]+)": \.(\w+)""").findAll(tractionBlock).associate { m ->
            m.groupValues[1] to Spec.Traction.entries.first { it.rawValue == m.groupValues[2] }
        }
        assertEquals(swiftTraction, Spec.traction)

        val branchConsistMatch = Regex(
            """static let branchConsist = Consist\(code: "([^"]+)", cars: (\d+), pitch: ([\d_]+), traction: \.(\w+),\s*source: \.(\w+)\)""",
        ).find(specBody)!!
        assertEquals(
            Spec.Consist(
                code = branchConsistMatch.groupValues[1],
                cars = branchConsistMatch.groupValues[2].toInt(),
                pitch = branchConsistMatch.groupValues[3].replace("_", "").toLong(),
                traction = Spec.Traction.entries.first { it.rawValue == branchConsistMatch.groupValues[4] },
                source = Spec.Source.entries.first { it.rawValue == branchConsistMatch.groupValues[5] },
            ),
            Spec.branchConsist,
        )

        val stationsBlock = Regex("""static let longConsistStations: \[LongConsistStation] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
            .find(specBody)!!.groupValues[1]
        val swiftStations = Regex(
            """LongConsistStation\(name: "([^"]+)", code: "([^"]+)", passingTracks: (nil|\d+), plannedMetres: (\d+),\s*readings: \[([^\]]*)], shortFor: \[([^\]]*)], emu3000Calls: (\d+)\)""",
        ).findAll(stationsBlock).map { m ->
            val readings = Regex(""""([^"]+)": ([\d.]+)""").findAll(m.groupValues[5])
                .associate { it.groupValues[1] to it.groupValues[2].toDouble() }
            val shortFor = Regex(""""([^"]+)"""").findAll(m.groupValues[6]).map { it.groupValues[1] }.toList()
            Spec.LongConsistStation(
                name = m.groupValues[1],
                code = m.groupValues[2],
                passingTracks = m.groupValues[3].takeIf { it != "nil" }?.toInt(),
                plannedMetres = m.groupValues[4].toLong(),
                readings = readings,
                shortFor = shortFor,
                emu3000Calls = m.groupValues[7].toInt(),
            )
        }.toList()
        assertEquals(swiftStations, Spec.longConsistStations)
    }

    @Test
    fun swiftSourceHashLockMatches() {
        val compact = swift(specPath).replace(Regex("\\s+"), "")
        assertEquals(
            "TaiwanBranchThroughSpec.swift changed: port changes to Kotlin, then update this lock",
            "6b2cf853495c7341",
            fnv1a64(compact),
        )
    }
}
