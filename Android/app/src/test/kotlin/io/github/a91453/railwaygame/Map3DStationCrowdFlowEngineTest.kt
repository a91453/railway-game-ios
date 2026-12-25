package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStationCrowdDensityLevel.BUSY
import io.github.a91453.railwaygame.Map3DStationCrowdDensityLevel.COMFORTABLE
import io.github.a91453.railwaygame.Map3DStationCrowdDensityLevel.CROWDED
import io.github.a91453.railwaygame.Map3DStationCrowdDensityLevel.CRUSH_WARNING
import io.github.a91453.railwaygame.Map3DStationCrowdDensityLevel.SPARSE
import io.github.a91453.railwaygame.Map3DStationCrowdLOD.ANIMATED_FULL
import io.github.a91453.railwaygame.Map3DStationCrowdLOD.CULLED
import io.github.a91453.railwaygame.Map3DStationCrowdLOD.STATIC_BILLBOARD_OR_LOW_POLY
import io.github.a91453.railwaygame.Map3DStationCrowdQueueFile.DOUBLE_FILE
import io.github.a91453.railwaygame.Map3DStationCrowdQueueFile.NARROW_PLATFORM_SINGLE_FILE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.Map3DStationCrowdFlowEngine as Engine
import io.github.a91453.railwaygame.Map3DStationCrowdFlowError as Failure
import io.github.a91453.railwaygame.Map3DStationCrowdFlowRegistry as Registry

/**
 * Decision 2048: the Android copy of iOS's decision 1518. First iOS's own cases
 * (`Tests/GamePresentationTests/Map3DStationCrowdFlowTests.swift`) with the same
 * numbers, then Android's: the Swift files read as text and held to the Kotlin
 * tables, and checksums of what the Swift engine answers to 80,000 random
 * questions.
 */
class Map3DStationCrowdFlowEngineTest {
    private fun input(
        waiting: Int, area: Int = 100, width: Int = 9_000, island: Boolean = true, cars: Int = 4, doors: Int = 4,
    ) = Map3DStationCrowdPlatformInput(waiting, area, width, island, cars, doors)

    private fun station(id: String, actors: Int = 1, distance: Int = 1, focused: Boolean = false) =
        Map3DStationCrowdSceneStation(id, actors, distance, focused)

    private fun expectError(expected: Failure, body: () -> Unit) {
        val refused = try {
            body()
            null
        } catch (e: Map3DStationCrowdFlowException) {
            e.error
        }
        assertEquals(expected, refused)
    }

    // iOS's cases: the registry

    @Test
    fun registryIsComplete() {
        assertEquals(Map3DStationCrowdDensityLevel.entries, Registry.DENSITY_THRESHOLDS.map { it.level })
        assertEquals(listOf(0, 25, 80, 160, 280), Registry.DENSITY_THRESHOLDS.map { it.fromPer100Sqm })
        assertEquals(Map3DStationCrowdDeviceTier.entries, Registry.DEVICE_BUDGETS.map { it.tier })
        assertEquals(listOf(240, 420, 720, 1_200), Registry.DEVICE_BUDGETS.map { it.maxScenePedestrians })
        assertEquals(96, Registry.MAX_PLATFORM_ACTORS)
        assertEquals(800, Registry.YELLOW_LINE_SETBACK_MM)
        assertEquals(1_200, Registry.MIN_SAFE_QUEUE_DEPTH_MM)
        assertEquals(550, Registry.QUEUE_SPACING_MM)
        assertEquals(400, Registry.MIN_FOCUSED_STATION_SHARE_PERMILLE)
        assertEquals(12, Registry.SCENARIOS.size)
        assertEquals(12, Registry.SCENARIOS.map { it.id }.toSet().size)
        assertEquals(Map3DStationCrowdRegion.entries.toSet(), Registry.SCENARIOS.map { it.region }.toSet())
        assertTrue(Registry.SCENARIOS.all { it.status == Map3DStationCrowdValueStatus.GAME_DEFAULT })
        assertEquals((1..16).map { if (it < 10) "C0$it" else "C$it" }, Registry.CASES.map { it.id })
        assertEquals(10, Registry.CASES.count { it.kind == Map3DStationCrowdCaseKind.PLATFORM })
        assertEquals(2, Registry.CASES.count { it.kind == Map3DStationCrowdCaseKind.SCENE })
        assertEquals(4, Registry.CASES.count { it.kind == Map3DStationCrowdCaseKind.LOD })
        assertEquals(Registry.TUNABLES.size, Registry.TUNABLES.map { it.key }.toSet().size)
        assertEquals(20, Registry.pending.size)
        assertTrue(Registry.FORMULAS.all { it.status == Map3DStationCrowdValueStatus.EXACT_MATH })
        for (key in listOf("maxPlatformActors", "yellowLineSetbackMm", "gb4MaxScenePedestrians", "gb12PlusMaxScenePedestrians")) {
            assertTrue(key, Registry.pending.any { it.key == key })
        }
    }

    // iOS's cases: 1. density and figures

    @Test
    fun densityLevelBoundaries() {
        val pairs = listOf(
            0 to SPARSE, 24 to SPARSE, 25 to COMFORTABLE, 79 to COMFORTABLE, 80 to BUSY, 159 to BUSY,
            160 to CROWDED, 279 to CROWDED, 280 to CRUSH_WARNING, 10_000 to CRUSH_WARNING,
        )
        for ((density, level) in pairs) {
            assertEquals("$density", level, Engine.densityLevel(density))
            // The same density from people on exactly 100 m².
            val result = Engine.evaluatePlatform(input(density))
            assertEquals(density, result.densityPer100Sqm)
            assertEquals(level, result.level)
            assertEquals(level == CRUSH_WARNING, result.platformOvercrowded)
        }
        assertEquals(233, Engine.densityPer100Sqm(7, 3))
        expectError(Failure.AreaOutOfRange(0)) { Engine.densityPer100Sqm(1, 0) }
        expectError(Failure.WaitingOutOfRange(-1)) { Engine.densityPer100Sqm(-1, 10) }
    }

    @Test
    fun representativeFigures() {
        val figures = mapOf(0 to 0, 3 to 3, 12 to 12, 20 to 20, 21 to 20, 24 to 21, 323 to 95, 324 to 96, 1_000_000 to 96)
        for ((waiting, actors) in figures) assertEquals("$waiting", actors, Engine.desiredActors(waiting))
        var previous = 0
        for (waiting in 0..2_000) {
            val actors = Engine.desiredActors(waiting)
            assertTrue("$waiting", actors >= previous)
            assertTrue("$waiting", actors <= minOf(waiting, Registry.MAX_PLATFORM_ACTORS))
            previous = actors
        }
    }

    // iOS's cases: 2. yellow line and doors

    @Test
    fun yellowLineSetbackBoundary() {
        // Island: two setbacks of 800 mm; side: one.
        val island1199 = Engine.evaluatePlatform(input(30, width = 2_799, island = true))
        val island1200 = Engine.evaluatePlatform(input(30, width = 2_800, island = true))
        val side1199 = Engine.evaluatePlatform(input(30, width = 1_999, island = false))
        val side1200 = Engine.evaluatePlatform(input(30, width = 2_000, island = false))
        assertEquals(1_199, island1199.queueDepthMm)
        assertEquals(NARROW_PLATFORM_SINGLE_FILE, island1199.queueFile)
        assertEquals(listOf(1_075), island1199.laneCenterOffsetsMm)
        assertEquals(1_200, island1200.queueDepthMm)
        assertEquals(DOUBLE_FILE, island1200.queueFile)
        assertEquals(listOf(1_075, 1_625), island1200.laneCenterOffsetsMm)
        assertEquals(NARROW_PLATFORM_SINGLE_FILE, side1199.queueFile)
        assertEquals(DOUBLE_FILE, side1200.queueFile)
        for (result in listOf(island1199, island1200, side1199, side1200)) {
            assertTrue(result.withinYellowLine)
            assertTrue(result.laneCenterOffsetsMm.all { it - Registry.QUEUE_SPACING_MM / 2 >= Registry.YELLOW_LINE_SETBACK_MM })
        }
        // Not even one file between the lines.
        expectError(Failure.PlatformTooNarrowForQueue(549)) { Engine.evaluatePlatform(input(1, width = 2_149, island = true)) }
        Engine.evaluatePlatform(input(1, width = 2_150, island = true))
        expectError(Failure.CarCountOutOfRange(17)) { Engine.evaluatePlatform(input(1, cars = 17)) }
        expectError(Failure.DoorsPerCarOutOfRange(1)) { Engine.evaluatePlatform(input(1, doors = 1)) }
        expectError(Failure.DoorsPerCarOutOfRange(5)) { Engine.evaluatePlatform(input(1, doors = 5)) }
    }

    @Test
    fun doorZonesConserveEveryFigure() {
        assertEquals(listOf(1_250, 1_250), Engine.doorZoneWeightsPermille(1, 2))
        assertEquals(listOf(800, 800, 1_250, 1_250, 800, 800), Engine.doorZoneWeightsPermille(3, 2))
        assertEquals(listOf(800, 800, 1_250, 1_250, 1_250, 1_250, 800, 800), Engine.doorZoneWeightsPermille(4, 2))
        for (waiting in 0..1_200 step 13) {
            for (cars in Registry.CAR_COUNT_RANGE) {
                for (doors in Registry.DOORS_PER_CAR_RANGE) {
                    val result = Engine.evaluatePlatform(input(waiting, cars = cars, doors = doors))
                    assertEquals(cars * doors, result.doorZoneActors.size)
                    assertEquals(result.desiredActors, result.doorZoneActors.sum())
                    assertFalse(result.doorZoneActors.any { it < 0 })
                }
            }
        }
        assertEquals(listOf(3, 2, 2), Engine.partition(7, listOf(1, 1, 1)))
        assertEquals(listOf(0, 0), Engine.partition(0, listOf(5, 5)))
    }

    // iOS's cases: 3. scene budget and distance

    @Test
    fun distanceLODBoundaries() {
        assertEquals(ANIMATED_FULL, Engine.lod(0))
        assertEquals(ANIMATED_FULL, Engine.lod(139))
        assertEquals(STATIC_BILLBOARD_OR_LOW_POLY, Engine.lod(140))
        assertEquals(STATIC_BILLBOARD_OR_LOW_POLY, Engine.lod(379))
        assertEquals(CULLED, Engine.lod(380))
    }

    @Test
    fun fourGigabyteSceneKeepsTheCapAndTheFocusFloor() {
        val stations = List(8) { station("s$it", 96, 20 + it * 40, it == 5) }
        val result = Engine.allocateScene(Map3DStationCrowdDeviceTier.GB4, stations)
        assertEquals(240, result.drawn)
        assertEquals(96, result.focusFloor)
        assertTrue(result.focusDrawn * 1_000 >= 400 * 240)
        assertEquals("s5", result.allocations.first().stationID)
        for (allocation in result.allocations) {
            assertTrue(allocation.drawnActors <= if (allocation.lod == CULLED) 0 else allocation.desiredActors)
        }
    }

    @Test
    fun everyTierStaysWithinItsCap() {
        for (tier in Map3DStationCrowdDeviceTier.entries) {
            val cap = Registry.maxScenePedestrians(tier)
            for (count in listOf(1, 3, 7, 16)) {
                val stations = List(count) { station("st-$it", 37 + (it * 53) % 300, (it * 61) % 420, it == count / 2) }
                val result = Engine.allocateScene(tier, stations)
                assertTrue(result.drawn <= cap)
                assertEquals(minOf(cap.toLong(), result.totalDemand), result.drawn.toLong())
                assertTrue(result.focusDrawn >= result.focusFloor)
                assertEquals(result.drawn, result.animatedDrawn + result.staticDrawn)
                // The order of the input does not matter.
                assertEquals(result, Engine.allocateScene(tier, stations.reversed()))
            }
        }
        expectError(Failure.MultipleFocusedStations) {
            Engine.allocateScene(Map3DStationCrowdDeviceTier.GB4, listOf(station("a", focused = true), station("b", focused = true)))
        }
        expectError(Failure.DuplicateStationID("a")) {
            Engine.allocateScene(Map3DStationCrowdDeviceTier.GB4, listOf(station("a"), station("a", distance = 2)))
        }
    }

    // iOS's cases: 4. the 16 cases

    @Test
    fun sixteenStandardCasesMatchCharacterForCharacter() {
        for (standardCase in Registry.CASES) assertEquals(standardCase.id, standardCase.expected, Engine.format(standardCase))
        assertEquals(emptyList<String>(), Engine.selfCheck())
        fun platform(id: String) = Engine.evaluatePlatform(Registry.CASES.first { it.id == id }.platform!!)
        val shinjuku = platform("C01")
        assertEquals(CRUSH_WARNING, shinjuku.level)
        assertEquals(96, shinjuku.desiredActors)
        assertEquals(40, shinjuku.totalDoorZones)
        assertEquals(6, platform("C05").desiredActors)
        assertEquals(List(64) { 0 }, platform("C09").doorZoneActors)
    }

    /** Decision 1518's block and the audit's own copy of the inputs say the same as Kotlin. */
    @Test
    fun decision1518AndItsAuditAgreeWithKotlin() {
        val markdown = StringsAndWiringTestSources.repositoryFile("docs/decisions/1518.md").readText()
        val block = markdown.substringAfter("<!-- crowd-cases:begin -->", "").substringBefore("<!-- crowd-cases:end -->")
        assertEquals(Registry.CASES.map { it.expected }, block.lines().filter { it.startsWith("C") })

        val python = StringsAndWiringTestSources.repositoryFile("tools/map3d-preview/station_crowd_flow_audit.py").readText()
        fun flag(value: Boolean) = if (value) "True" else "False"
        fun has(row: String) = assertTrue(row, row in python)
        for (standardCase in Registry.CASES) {
            when (standardCase.kind) {
                Map3DStationCrowdCaseKind.PLATFORM -> {
                    val p = standardCase.platform!!
                    val scenario = standardCase.scenarioID?.let { "\"$it\"" } ?: "None"
                    has(
                        "\"${standardCase.id}\": ($scenario, ${p.waitingPassengers}, ${p.usableAreaSqm}, " +
                            "${p.platformWidthMm}, ${flag(p.isIslandPlatform)}, ${p.carCount}, ${p.doorsPerCar}),",
                    )
                }
                Map3DStationCrowdCaseKind.SCENE -> for (s in standardCase.stations) {
                    has("(\"${s.stationID}\", ${s.desiredActors}, ${s.cameraDistanceM}, ${flag(s.isFocusedStation)}),")
                }
                Map3DStationCrowdCaseKind.LOD -> has("\"${standardCase.id}\": ${standardCase.distanceM!!}")
            }
        }
        for (tunable in Registry.TUNABLES) {
            has("\"${tunable.key}\": ${tunable.value}")
            assertTrue(tunable.key, "- `${tunable.key}` = ${tunable.value}" in markdown)
        }
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. Neither file has `//` in a string. */
    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val spec = swift("Map3DStationCrowdFlowSpec.swift")
    private val engine = swift("Map3DStationCrowdFlowEngine.swift")

    /** `yellowLineSetbackMm` is `YELLOW_LINE_SETBACK_MM`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private val tableNames = listOf("densityThresholds", "deviceBudgets", "scenarios", "cases", "tunables", "formulas")

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val constants = Regex("""public static let (\w+)(?:: [\w\[\]]+)? = (.+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].trim() }
        assertEquals("a declaration this test cannot read", Regex("""\bstatic (let|var)\b""").findAll(spec).count() - 1, constants.size)
        assertEquals(25, constants.size)
        val fields = Registry::class.java.declaredFields
            .filter { !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }.associateBy { it.name }
        assertEquals("the same constants on both sides", constants.keys.map(::kotlinName).toSet(), fields.keys)
        for ((name, literal) in constants) {
            if (name in tableNames) continue
            val field = fields.getValue(kotlinName(name)).apply { isAccessible = true }
            val value = when (val value = field.get(null)) {
                is IntRange -> "${value.first}...${value.last}"
                else -> "$value"
            }
            assertEquals(name, literal.replace("_", ""), value)
        }
    }

    /** `1200` as Swift writes it: `1_200`. */
    private fun number(value: Int) = value.toString().replace(Regex("(?<=\\d)(?=(\\d{3})+$)"), "_")

    private fun platformArguments(p: Map3DStationCrowdPlatformInput) =
        "waiting: ${number(p.waitingPassengers)}, areaSqm: ${number(p.usableAreaSqm)}, widthMm: ${number(p.platformWidthMm)}, " +
            "island: ${p.isIslandPlatform}, cars: ${p.carCount}, doors: ${p.doorsPerCar}"

    private fun swiftCase(case: Map3DStationCrowdCase): String {
        val expected = "expected: \"${case.expected}\""
        return when (case.kind) {
            Map3DStationCrowdCaseKind.PLATFORM -> {
                val scenario = case.scenarioID?.let { "\"$it\"" } ?: "nil"
                "platformCase(\n\"${case.id}\", scenario: $scenario, ${platformArguments(case.platform!!)},\n$expected\n),"
            }
            Map3DStationCrowdCaseKind.SCENE -> {
                val stations = case.stations.joinToString("\n") {
                    "station(\"${it.stationID}\", actors: ${it.desiredActors}, distanceM: ${it.cameraDistanceM}, focused: ${it.isFocusedStation}),"
                }
                "sceneCase(\n\"${case.id}\", tier: .${case.tier!!.rawValue}, stations: [\n$stations\n],\n$expected\n),"
            }
            Map3DStationCrowdCaseKind.LOD -> "lodCase(\"${case.id}\", distanceM: ${case.distanceM}, $expected),"
        }
    }

    /** Every row of every table, written out as Swift and compared with the file. */
    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val kotlin = mapOf(
            "densityThresholds" to Registry.DENSITY_THRESHOLDS.map { "threshold(.${it.level.rawValue}, from: ${it.fromPer100Sqm})," },
            "deviceBudgets" to Registry.DEVICE_BUDGETS.map {
                "budget(.${it.tier.rawValue}, maxScenePedestrians: ${number(it.maxScenePedestrians)}),"
            },
            "scenarios" to Registry.SCENARIOS.map {
                "scenario(\"${it.id}\", \"${it.nameZh}\", .${it.region.rawValue}, ${platformArguments(it.input)}),"
            },
            "cases" to Registry.CASES.map(::swiftCase),
            "tunables" to Registry.TUNABLES.map {
                "tunable(\"${it.key}\", ${number(it.value)}, unit: \"${it.unit}\", .${it.status.rawValue}),"
            },
            "formulas" to Registry.FORMULAS.map { "formula(\"${it.key}\", \"${it.expression}\", .${it.status.rawValue})," },
        )
        assertEquals(tableNames.toSet(), kotlin.keys)
        for ((name, rows) in kotlin) {
            val table = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)
            assertNotNull(name, table)
            assertEquals(name, table!!.groupValues[1].lines().joinToString("\n") { it.trim() }, rows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = mapOf(
            "Map3DStationCrowdDensityLevel" to Map3DStationCrowdDensityLevel.entries.map { it.name to it.rawValue },
            "Map3DStationCrowdQueueFile" to Map3DStationCrowdQueueFile.entries.map { it.name to it.rawValue },
            "Map3DStationCrowdDeviceTier" to Map3DStationCrowdDeviceTier.entries.map { it.name to it.rawValue },
            "Map3DStationCrowdLOD" to Map3DStationCrowdLOD.entries.map { it.name to it.rawValue },
            "Map3DStationCrowdValueStatus" to Map3DStationCrowdValueStatus.entries.map { it.name to it.rawValue },
            "Map3DStationCrowdRegion" to Map3DStationCrowdRegion.entries.map { it.name to it.rawValue },
            "Kind" to Map3DStationCrowdCaseKind.entries.map { it.name to it.rawValue },
        )
        val declared = Regex("""public enum (\w+): String, [^{]*\{\s*case ([\w, ]+)\s*\}""").findAll(spec)
            .associate { found -> found.groupValues[1] to found.groupValues[2].split(",").map { it.trim() } }
        assertEquals(declared, kotlin.mapValues { (_, cases) -> cases.map { it.second } })
        for ((name, rawValue) in kotlin.values.flatten()) assertEquals(kotlinName(rawValue), name)
    }

    /** The errors, by what each one prints: Swift's names, labels and number of values. */
    @Test
    fun everySwiftErrorIsHereAndPrintsTheSame() {
        val kotlin = listOf(
            Failure.WaitingOutOfRange(7), Failure.AreaOutOfRange(7), Failure.WidthOutOfRange(7), Failure.CarCountOutOfRange(7),
            Failure.DoorsPerCarOutOfRange(7), Failure.PlatformTooNarrowForQueue(7), Failure.EmptyStationID,
            Failure.DuplicateStationID("a"), Failure.MultipleFocusedStations, Failure.DesiredActorsOutOfRange("a", 7),
            Failure.DistanceOutOfRange("a", 7), Failure.CaseInputMissing("a"),
        )
        val body = engine.substringAfter("public enum Map3DStationCrowdFlowError").substringBefore("\n}")
        val declared = Regex("""(?m)^ {4}case (.+)$""").findAll(body)
            .map { it.groupValues[1].trim().replace("Int", "7").replace("String", "\"a\"") }.toList()
        assertEquals(declared, kotlin.map { "$it" })
        assertEquals("areaOutOfRange(0)", Map3DStationCrowdFlowException(Failure.AreaOutOfRange(0)).message)
    }

    /** The stored fields of every type, in Swift's order. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val kotlin = listOf(
            Map3DStationCrowdDensityThreshold::class, Map3DStationCrowdDeviceBudget::class, Map3DStationCrowdPlatformInput::class,
            Map3DStationCrowdScenario::class, Map3DStationCrowdSceneStation::class, Map3DStationCrowdCase::class,
            Map3DStationCrowdTunable::class, Map3DStationCrowdFormula::class, Map3DStationCrowdPlatformResult::class,
            Map3DStationCrowdSceneAllocation::class, Map3DStationCrowdSceneResult::class,
        ).associate { type -> type.java.simpleName to type.java.declaredFields.filter { !it.isSynthetic && !it.name.startsWith("$") }.map { it.name } }
        val declared = Regex("""public struct (\w+): [^{]*\{(.*?)\n\}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + engine)
            .associate { found ->
                found.groupValues[1] to Regex("""(?m)^ {4}public let (\w+):""").findAll(found.groupValues[2]).map { it.groupValues[1] }.toList()
            }
        assertEquals(declared, kotlin)
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        return hash.toString(16)
    }

    /**
     * What no table shows: the engine's formulas, and the spec's code outside its
     * tables (what a helper fills in, `pending`). Without comments and white space
     * they have these FNV-1a: when they do not, iOS has changed. Carry the change
     * over, work out [swiftAnswers] again (decision 2048 §4) and only then write
     * the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals("Map3DStationCrowdFlowEngine.swift changed: port it, then update this lock", "5b75cdd85b420a40", lock(engine))
        val functions = Regex("""static func maxScenePedestrians.*?\n {4}\}""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.value +
            Regex("""static func scenario\(id.*?\n {4}\}""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.value +
            "public static var pending" + spec.substringAfter("public static var pending")
        assertEquals("Map3DStationCrowdFlowSpec.swift's functions changed: port them, then update this lock", "41c115250def63ba", lock(functions))
    }

    // Android: the answers of the Swift engine itself

    /** The generator of the Swift program that worked out [swiftAnswers]. */
    private class Random(private var state: ULong) {
        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> pick(list: List<T>): T = list[next(list.size)]

        fun waiting(): Int = when (next(20)) {
            0 -> pick(listOf(-1, 0, 1, 20, 21, 323, 324, 325, 1_000_000, 1_000_001))
            in 1..3 -> next(1_000_001)
            else -> next(1_500)
        }

        fun area(): Int = when (next(20)) {
            0 -> pick(listOf(-1, 0, 1, 1_000_000, 1_000_001))
            in 1..3 -> 1 + next(1_000_000)
            else -> 1 + next(900)
        }
    }

    private fun answer(body: () -> String): String = try {
        body()
    } catch (e: Map3DStationCrowdFlowException) {
        "${e.error}"
    }

    /** Swift's own é, Å and 가 are one character or two, and the same id either way. */
    private val prefixes = listOf(
        "st-", "st-", "st-", "\u00E9", "e\u0301", "\u00C5", "\u212B", "\uD83D\uDE89", "\uFF01", "\uAC00", "\u1100\u1161", "\u7AD9",
    )

    /** One random question of a kind and what the engine says to it. */
    private fun line(kind: String, r: Random): String = when (kind) {
        "density" -> {
            val waiting = r.waiting()
            val area = r.area()
            val head = "${Engine.desiredActors(waiting)} ${Engine.densityLevel(r.next(400) - 20).rawValue}"
            "$head ${answer { "${Engine.densityPer100Sqm(waiting, area)}" }}"
        }
        "platform" -> {
            val waiting = r.waiting()
            val area = r.area()
            val width = when {
                r.next(20) == 0 -> r.pick(listOf(-1, 0, 1, 50_000, 50_001))
                r.next(2) == 0 -> 1_300 + r.next(1_600)
                else -> 1 + r.next(14_000)
            }
            val island = r.next(2) == 0
            val cars = if (r.next(30) == 0) r.pick(listOf(-1, 0, 17)) else 1 + r.next(16)
            val doors = if (r.next(30) == 0) r.pick(listOf(-1, 1, 5)) else 2 + r.next(3)
            answer {
                val x = Engine.evaluatePlatform(Map3DStationCrowdPlatformInput(waiting, area, width, island, cars, doors))
                "${x.densityPer100Sqm} ${x.level.rawValue} ${x.platformOvercrowded} ${x.desiredActors} ${x.queueDepthMm} " +
                    "${x.queueFile.rawValue} ${x.laneCenterOffsetsMm.joinToString(",")} ${x.totalDoorZones} " +
                    "${x.doorZoneActors.joinToString(",")} ${x.maxQueueRows} ${x.withinYellowLine}"
            }
        }
        "partition" -> {
            val total = if (r.next(2) == 0) r.next(200) else r.next(1_000_001)
            val count = r.next(41)
            val top = r.pick(listOf(1, 3, 1_250, 1_000_000))
            Engine.partition(total, List(count) { 1 + r.next(top) }).joinToString(",")
        }
        "scene" -> {
            val tier = Map3DStationCrowdDeviceTier.entries[r.next(4)]
            val count = if (r.next(5) == 0) r.next(60) else r.next(9)
            val most = r.pick(listOf(12, 97, 97, 10_001))
            val focus = r.next(count + 1)
            val stations = List(count) { i ->
                val prefix = r.pick(prefixes)
                val id = if (r.next(400) == 0) "" else prefix + r.next(count * 40)
                val actors = if (r.next(400) == 0) r.pick(listOf(-1, 10_000, 10_001)) else r.next(most)
                val distance = if (r.next(400) == 0) {
                    r.pick(listOf(-1, 100_000, 100_001))
                } else {
                    r.pick(listOf(20, 139, 140, 379, 380, 60 + r.next(400)))
                }
                station(id, actors, distance, i == focus || r.next(400) == 0)
            }
            answer {
                val x = Engine.allocateScene(tier, stations)
                "${x.tier.rawValue} ${x.maxScenePedestrians} ${x.totalDemand} ${x.drawn} ${x.focusFloor} ${x.focusDrawn} " +
                    "${x.animatedDrawn} ${x.staticDrawn} " +
                    x.allocations.joinToString(",") { "${it.stationID}:${it.drawnActors}/${it.desiredActors}:${it.lod.rawValue}" }
            }
        }
        else -> error(kind)
    }

    /**
     * What the Swift engine answered to 20,000 questions of each kind, out-of-range
     * ones among them, the generator started at 2048: the FNV-1a of every 1,000
     * lines. Worked out by running the Swift files, not by this code.
     */
    private val swiftAnswers = mapOf(
        "density" to listOf(
            "db400238fa124dc0", "6b4531b2986a05f6", "b3d6c69733983bed", "221e62c9d39ade7c",
            "65e20ff44d7b9635", "ecf4567ef3a6ebf", "1e1a19f7b592a05c", "da661c694bdda617",
            "f577b84ce1cee62e", "889597bb1017432b", "10c35b235ba4df91", "a2b5866e23fb8c2e",
            "cad1c9ac2b8a78d4", "6bf1e72c7644f93c", "aadf2a287d9d64d", "5ec86bced4af8ed8",
            "d69bbb6ab765485d", "b01f34bef0d40c81", "509a2057796a8df0", "b56fc0b18c96ac95",
        ),
        "platform" to listOf(
            "717bc81c4bd0e1b1", "f802fa5533871d14", "b54795ef5ef50aa2", "4970abc4462b31d3",
            "df4e4b3833b1cf7a", "4cefba167a6693e7", "d210ae84803918d6", "18cc28d6f38ea627",
            "faf0aa0395ba658e", "9f93c8e25ffa111", "fb22f7ec6d0ace49", "b7e9fccd03da1519",
            "5bfdaf3df78c706b", "e3373f9720147138", "188f0fd59e0c0ca0", "137ee1e5f19c453b",
            "96b65f9f35169c0e", "9a28d546866cb1dd", "f3c44b893bd68f34", "de2263d5b6550a85",
        ),
        "partition" to listOf(
            "55fd2ba5d7a74d6b", "5924586fe536df51", "5d66f4a03b6f4978", "975639f22dc8916c",
            "ac840390df70008c", "d02f4d88c9f5960d", "e157007d64dc91e9", "3c935301a93ad27e",
            "9ab69ec33fa2faf8", "194f03617ec58538", "c9fb9c05da70dd5", "1a8a50fe34f149fb",
            "c4d9151da3f6221b", "cb49c68a5ab016fb", "9823af02f176ab19", "69dac4ceefc89d61",
            "d52794f44004c56f", "b620ae7ec52339b7", "d1f7c2edb1e00e01", "bde92320bbf1cb6e",
        ),
        "scene" to listOf(
            "e0fb5fbe150759fa", "64df7c69d6c02952", "ba5895c610b12b57", "b062b3415e924bb2",
            "cf743be148f0bd61", "edf23624ba604047", "81328133b2c5a33e", "f3067aac9a676146",
            "1b7343451f0b4725", "6afaa7e0309f1809", "f0d27c3506be9abf", "7e9aa17780821898",
            "f715711fd2e835eb", "48489836e42286ad", "7cab83acb8ca34a9", "be1019a933329ba7",
            "f3f38767b3cf6635", "7a6a345b08618ac7", "35477742fd27d34c", "110e693ecb2efdca",
        ),
    )

    @Test
    fun answersEightyThousandRandomQuestionsAsSwiftDoes() {
        for ((kind, sums) in swiftAnswers) {
            val random = Random(2048uL)
            assertEquals(20, sums.size)
            for ((block, sum) in sums.withIndex()) {
                val lines = buildString { repeat(1_000) { append(line(kind, random)).append('\n') } }
                assertEquals("$kind, questions ${block * 1_000} on", sum, fnv1a64(lines))
            }
        }
    }

    /** Every train of 0–40 cars with 0–6 doors, and every distance from -5 m to past the limit. */
    @Test
    fun everyDoorWeightAndEveryDistanceIsSwifts() {
        val weights = buildString {
            for (cars in 0..40) for (doors in 0..6) append(Engine.doorZoneWeightsPermille(cars, doors).joinToString(",")).append('\n')
        }
        assertEquals("ecfb72c387c6573b", fnv1a64(weights))
        val lods = buildString { for (distance in -5..100_001) append(Engine.lod(distance).rawValue).append('\n') }
        assertEquals("d153b6367ad3e29b", fnv1a64(lods))
    }

    // Android: what the ported cases and the random questions do not reach

    /**
     * More people wanted than 32 bits hold, which Swift's `Int` adds up. In 32
     * bits this sum comes round to 2,704, and the shares with it.
     */
    @Test
    fun aDemandPast32BitsIsAddedUp() {
        val stations = List(429_497) { station("s$it", 10_000, 10, it == 0) }
        val result = Engine.allocateScene(Map3DStationCrowdDeviceTier.GB12_PLUS, stations)
        assertEquals(4_294_970_000L, result.totalDemand)
        assertEquals(1_200, result.drawn)
        assertEquals(480, result.focusFloor)
        assertEquals(1, result.allocations.drop(1).maxOf { it.drawnActors })
        assertEquals(result, Engine.allocateScene(Map3DStationCrowdDeviceTier.GB12_PLUS, stations.reversed()))
    }

    @Test
    fun anEmptySceneAndACulledFocusDrawNobody() {
        val empty = Engine.allocateScene(Map3DStationCrowdDeviceTier.GB8, emptyList())
        assertEquals(Map3DStationCrowdSceneResult(Map3DStationCrowdDeviceTier.GB8, 720, 0L, 0, 0, 0, 0, 0, emptyList()), empty)
        val far = Engine.allocateScene(Map3DStationCrowdDeviceTier.GB4, listOf(station("a", 90, 380, true), station("b", 300, 20)))
        assertEquals(listOf("a" to 0, "b" to 240), far.allocations.map { it.stationID to it.drawnActors })
        assertEquals(0, far.focusFloor)
    }

    @Test
    fun aCaseWithoutItsInputIsRefused() {
        for (standardCase in Registry.CASES) {
            val bare = standardCase.copy(platform = null, tier = null, distanceM = null)
            expectError(Failure.CaseInputMissing(standardCase.id)) { Engine.format(bare) }
        }
    }

    /** [Engine.selfCheck] is empty for the registry; here is that it is not for a broken one. */
    @Test
    fun selfCheckTellsEveryProblem() {
        val cases = Registry.CASES
        val scenarios = Registry.SCENARIOS
        assertEquals(emptyList<String>(), Engine.selfCheck(cases, scenarios))
        assertEquals(
            listOf("C16: C16 lod distance=380 level=culled != x"),
            Engine.selfCheck(cases.dropLast(1) + cases.last().copy(expected = "x"), scenarios),
        )
        assertEquals(
            listOf("C15: caseInputMissing(\"C15\")"),
            Engine.selfCheck(cases.map { if (it.id == "C15") it.copy(distanceM = null) else it }, scenarios),
        )
        assertEquals(listOf("case ids [\"C01\"] are not C01...C16"), Engine.selfCheck(cases.take(1), scenarios))
        val narrow = scenarios.first().copy(input = scenarios.first().input.copy(platformWidthMm = 2_149))
        assertEquals(
            listOf(
                "C01: inputs differ from scenario shinjuku-chuo-rapid-am-peak",
                "shinjuku-chuo-rapid-am-peak: platformTooNarrowForQueue(queueDepthMm: 549)",
            ),
            Engine.selfCheck(cases, listOf(narrow) + scenarios.drop(1)),
        )
        val unique = listOf("the registry does not hold 12 unique scenarios")
        assertEquals(unique, Engine.selfCheck(cases, scenarios.filter { it.id != "fuli-offpeak" }))
        assertEquals(unique, Engine.selfCheck(cases, scenarios.map { if (it.id == "fuli-offpeak") scenarios.first() else it }))
        assertEquals(unique, Engine.selfCheck(cases, scenarios + scenarios.first()))
        assertEquals(Registry.SCENARIOS[4], Registry.scenario("guanshan-offpeak"))
        assertEquals(null, Registry.scenario("nowhere"))
    }

    @Test
    fun bothFilesArePlainIntegerKotlin() {
        for (name in listOf("Map3DStationCrowdFlowSpec.kt", "Map3DStationCrowdFlowEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name).replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("\"[^\"\n]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it == "java.text.Normalizer" || it.startsWith("io.github.a91453.railwaygame.Map3DStationCrowd") })
            assertFalse("$name has a floating-point number", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names a platform type", Regex("""\b(android|androidx)\.""").containsMatchIn(code))
        }
    }
}
