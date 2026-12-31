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
import io.github.a91453.railwaygame.Map3DShadowProxySubgridCaseKind as CaseKind
import io.github.a91453.railwaygame.Map3DShadowProxySubgridDeviceClass as DeviceClass
import io.github.a91453.railwaygame.Map3DShadowProxySubgridEngine as Engine
import io.github.a91453.railwaygame.Map3DShadowProxySubgridLedgerState as State
import io.github.a91453.railwaygame.Map3DShadowProxySubgridRangeMode as RangeMode
import io.github.a91453.railwaygame.Map3DShadowProxySubgridRegistry as Registry
import io.github.a91453.railwaygame.Map3DShadowProxySubgridScenario as Scenario

/**
 * Decision 2056: the Android copy of iOS's decision 1576. First iOS's own cases
 * (`Tests/GamePresentationTests/Map3DShadowProxySubgridTests.swift`) with the
 * same numbers, then Android's: the two Swift files read as text and held to the
 * Kotlin ones, and checksums of what the Swift engine answers to 90,000 random
 * questions.
 */
class Map3DShadowProxySubgridEngineTest {
    private fun text(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun scenario(slug: String): Scenario = Registry.SCENARIOS.first { it.slug == slug }

    // iOS: the registry

    @Test
    fun theRegistryHasNoProblems() {
        assertEquals(emptyList<String>(), Registry.problems())
        assertEquals(12, Registry.SCENARIOS.size)
        assertEquals(16, Registry.CASES.size)
        assertEquals(listOf(DeviceClass.GB4, DeviceClass.GB6, DeviceClass.GB8, DeviceClass.GB12_PLUS), Registry.DEVICE_BUDGETS.map { it.device })
    }

    @Test
    fun theConstantsAreTheContract() {
        val values = Registry.CONSTANTS.associate { it.name to it.value }
        assertEquals(512L, values["chunkSizeMeters"])
        assertEquals(64L, values["subgridCellMeters"])
        assertEquals(64L, values["subgridCellCount"])
        assertEquals(36L, values["singleBoxIndices"])
        assertEquals(72L, values["steppedBoxIndices"])
        assertEquals(4L, values["maxMergedRanges"])
        assertEquals(32L, values["hysteresisMiB"])
        assertEquals(4_000L, values["dropSliceBudgetUs"])
        assertEquals(6_000L, values["emergencyDropSliceBudgetUs"])
        assertEquals(6_000L, values["rebuildSliceBudgetUs"])
        assertEquals("512 / 8 = 64", Registry.SUBGRID_CELL_METERS, Registry.CHUNK_SIZE_METERS / Registry.SUBGRID_CELLS_PER_SIDE)
        assertEquals("Map3DPackedVertex", 3L * 4 + 4 + 4 + 2 * 4 + 4, Registry.SCENE_VERTEX_STRIDE_BYTES)
        assertEquals(
            listOf(listOf(600L, 200L, 260L, 320L), listOf(900L, 280L, 380L, 460L), listOf(1_200L, 360L, 520L, 620L), listOf(1_600L, 480L, 720L, 860L)),
            Registry.DEVICE_BUDGETS.map { listOf(it.bodyRadiusMeters, it.detailRadiusMeters, it.thresholdMiB, it.hardCeilingMiB) },
        )
    }

    @Test
    fun onlyTheMeasurableValuesAreGameDefaults() {
        val kinds = Registry.CONSTANTS.associate { it.name to it.kind }
        for (name in listOf(
            "chunkSizeMeters", "subgridCellsPerSide", "subgridCellMeters", "subgridCellCount", "mortonBitsPerAxis",
            "singleBoxIndices", "steppedBoxIndices", "shadowExtentMinMeters", "shadowExtentMaxMeters",
        )) assertEquals(name, Map3DShadowProxySubgridValueKind.EXACT_MATH, kinds[name])
        for (name in listOf(
            "maxMergedRanges", "hysteresisMiB", "dropSliceBudgetUs", "emergencyDropSliceBudgetUs",
            "rebuildSliceBudgetUs", "prefetchLookaheadSeconds", "residencyHysteresisMeters",
        )) assertEquals(name, Map3DShadowProxySubgridValueKind.GAME_DEFAULT, kinds[name])
        val pending = Registry.PENDING_ASSUMPTIONS
        assertEquals(kinds.values.count { it == Map3DShadowProxySubgridValueKind.GAME_DEFAULT } + 4 * Registry.DEVICE_BUDGETS.size, pending.size)
        assertTrue(pending.all { it.endsWith("(gameDefault)") })
        assertTrue("gb4.thresholdMiB = 260 MiB (gameDefault)" in pending)
        assertTrue("dropSliceBudgetUs = 4000 us (gameDefault)" in pending)
    }

    @Test
    fun theBoundariesStillHoldInTheExistingCode() {
        for (boundary in Registry.BOUNDARIES) {
            val declared = text(boundary.file).lines().map { it.trim() }
                .any { it.startsWith("public static let ${boundary.name}") && it.endsWith("= ${boundary.literal}") }
            assertTrue("${boundary.symbol} is no longer ${boundary.literal}", declared)
        }
        val values = Registry.BOUNDARIES.associate { it.name to it.value }
        assertEquals(Registry.CHUNK_SIZE_METERS, values["chunkSize"])
        assertEquals(Registry.SUBGRID_CELLS_PER_SIDE, values["cells"])
        assertEquals(Registry.SHADOW_EXTENT_MIN_METERS, values["nearest"])
        assertEquals(Registry.SHADOW_EXTENT_MAX_METERS, values["farthest"])
        assertEquals(Registry.MAP_DETAIL_RADIUS_METERS, values["detailRadius"])
    }

    // iOS: 1. Morton order

    @Test
    fun mortonIsABijectionOnTheGrid() {
        val seen = mutableSetOf<Long>()
        for (row in 0L..<8) {
            for (column in 0L..<8) {
                val code = Engine.mortonEncode(column, row)!!
                assertTrue(code in 0..<64)
                seen.add(code)
                assertEquals(Engine.Square(column, row), Engine.mortonDecode(code))
            }
        }
        assertEquals(64, seen.size)
        assertNull(Engine.mortonEncode(8, 0))
        assertNull(Engine.mortonEncode(0, -1))
        assertNull(Engine.mortonDecode(64))
        assertNull(Engine.mortonDecode(-1))
        assertEquals(27L, Engine.mortonEncode(5, 3))
    }

    /** The first 16 codes are the north-west 4 x 4 quadrant, each 4 a 2 x 2 block. */
    @Test
    fun mortonOrderKeepsEachQuadrantTogether() {
        for (code in 0L..<64) {
            val (column, row) = Engine.mortonDecode(code)!!
            assertEquals("$code", (row / 4) * 2 + column / 4, code / 16)
            assertEquals("$code", (row % 4 / 2) * 2 + column % 4 / 2, code % 16 / 4)
        }
    }

    @Test
    fun theProxyBufferIsSortedAndContiguous() {
        val first = scenario("taipei-main-station-gb4-follow")
        val chunk = Engine.chunk(first, first.originColumn, first.originRow)
        assertEquals((0L..<64).toList(), chunk.cells.map { it.mortonCode })
        var next = 0L
        for (cell in chunk.cells) {
            assertEquals("slices follow each other with no gap", next, cell.indexStart)
            next += cell.indexCount
        }
        assertEquals(next, chunk.proxyIndices)
        assertEquals(chunk.lots.sortedBy { it.id }.sortedBy { it.mortonCode }, chunk.lots)
        assertEquals(chunk.lots.sumOf { if (it.stepped) 72L else 36L }, chunk.proxyIndices)
        for (lot in chunk.lots) {
            val cell = chunk.cells[lot.mortonCode.toInt()]
            assertTrue(cell.minX <= lot.minX && cell.maxX >= lot.maxX && cell.minZ <= lot.minZ && cell.maxZ >= lot.maxZ)
            assertTrue(lot.heightMeters <= cell.maxHeightMeters)
            assertTrue(lot.minX in 0..512 && lot.maxZ in 0..512)
        }
        assertTrue("the proxy is a small fraction of the bodies", chunk.proxyBytes < chunk.bodyBytes / 4)
    }

    @Test
    fun emptySquaresBuildNothing() {
        val river = scenario("riverside-holes-merge-gb6")
        val chunk = Engine.chunk(river, river.originColumn, river.originRow)
        for (row in 0L..<8) {
            for (column in 3L..4) {
                val code = Engine.mortonEncode(column, row)!!
                assertEquals("the river's squares are empty", 0L, chunk.cells[code.toInt()].indexCount)
            }
        }
    }

    // iOS: 1. The shadow pass

    @Test
    fun theShadowProxySavesIndicesInEveryScenario() {
        for (scenario in Registry.SCENARIOS) {
            val shadow = Engine.run(scenario).shadow
            assertTrue(scenario.id, shadow.baselineIndices > 0)
            assertTrue(scenario.id, shadow.exactIndices <= shadow.drawnIndices)
            assertTrue("${scenario.id}: against the full meshes", shadow.savingsPermille >= 900)
            assertTrue("${scenario.id}: against the bodies alone", shadow.bodyOnlySavingsPermille in 600..850)
        }
    }

    @Test
    fun aSmallerShadowSquareChoosesFewerSquares() {
        val hover = scenario("taipei-xinyi-hover-gb6")
        val chunk = Engine.chunk(hover, hover.originColumn, hover.originRow)
        val x = hover.originColumn * 512 + 256
        val z = hover.originRow * 512 + 256
        val chosen = listOf(100L, 220L, 400L, 700L, 1_000L, 1_800L, 4_000L).map { Engine.selectedCells(chunk, x, z, Engine.cover(it)).size }
        assertEquals(chosen.sorted(), chosen)
        assertEquals("a square 3 km off chooses nothing", emptyList<Long>(), Engine.selectedCells(chunk, x + 3_000, z, Engine.cover(220)))
        assertEquals(220L, Engine.clampExtent(100))
        assertEquals(1_800L, Engine.clampExtent(5_000))
    }

    @Test
    fun mergedRangesStayWithinFourAndCoverEveryChosenSquare() {
        var state = 0x1576uL
        var start = 0L
        val cells = (0L..<64).map { code ->
            val count = if (code % 5 == 0L) 0 else 36 * (1 + code % 3)
            Map3DShadowProxySubgridCell(code, start, count, 0, 0, 0, 0, 0).also { start += count }
        }
        repeat(200) {
            val drawn = Engine.splitMix(state)
            state = drawn.state
            val selected = (0L..<64).filter { code -> (drawn.value shr code.toInt()) and 1uL == 1uL }
            val merged = Engine.ranges(cells, selected, RangeMode.MERGED_RANGES)
            val single = Engine.ranges(cells, selected, RangeMode.SINGLE_DRAW_RANGE)
            assertTrue(merged.ranges.size <= Registry.MAX_MERGED_RANGES)
            assertTrue(single.ranges.size <= 1)
            assertEquals(selected.sumOf { cells[it.toInt()].indexCount }, merged.exactIndices)
            assertTrue(merged.drawnIndices >= merged.exactIndices)
            assertTrue("one range never draws less", single.drawnIndices >= merged.drawnIndices)
            if (merged.rawRuns <= Registry.MAX_MERGED_RANGES) {
                assertEquals("nothing merged, nothing wasted", merged.exactIndices, merged.drawnIndices)
            }
            for (cell in selected.map { cells[it.toInt()] }.filter { it.indexCount > 0 }) {
                assertTrue(merged.ranges.any { it.start <= cell.indexStart && cell.indexStart + cell.indexCount <= it.end })
            }
            assertTrue("ranges are sorted and apart", merged.ranges.zipWithNext().all { (a, b) -> a.end < b.start })
        }
    }

    @Test
    fun rangesWithManyHolesAgainstOneRange() {
        val merged = Engine.run(scenario("riverside-holes-merge-gb6")).shadow
        val single = Engine.run(scenario("riverside-single-draw-range-gb6")).shadow
        assertEquals(merged.exactIndices, single.exactIndices)
        assertTrue("the river's holes are skipped", merged.drawnIndices < single.drawnIndices)
        assertTrue(merged.ranges > single.ranges)
    }

    // iOS: 2. Body and detail

    @Test
    fun theRadiiOfEachDeviceAndState() {
        for (budget in Registry.DEVICE_BUDGETS) {
            val normal = Engine.radii(budget.device, State.NORMAL)
            val shedding = Engine.radii(budget.device, State.SHEDDING_ACTIVE)
            val emergency = Engine.radii(budget.device, State.EMERGENCY_SHEDDING)
            assertEquals(Engine.Radii(budget.bodyRadiusMeters, budget.detailRadiusMeters), normal)
            assertTrue(emergency.body <= shedding.body && shedding.body <= normal.body)
            assertTrue(emergency.detail <= shedding.detail && shedding.detail <= normal.detail)
            assertTrue(normal.detail < normal.body)
            assertTrue("never past Map3DScene.detailRadius", normal.body <= 2_000)
        }
    }

    @Test
    fun droppedDetailReplaysTheSameLots() {
        for (scenario in Registry.SCENARIOS) {
            val chunk = Engine.chunk(scenario, scenario.originColumn + 1, scenario.originRow)
            assertEquals(scenario.id, chunk.digest, Engine.replayDigest(Engine.detailSummary(chunk, scenario), scenario))
            assertEquals(64L + 8 * chunk.lots.size, chunk.summaryBytes)
            assertTrue("${scenario.id}: the summary is under 1 % of the detail", chunk.summaryBytes * 100 < chunk.detailBytes)
        }
        val first = scenario("taipei-main-station-gb4-follow")
        val other = first.copy(seed = first.seed xor 1uL)
        assertNotEquals("another seed is other detail", Engine.chunk(first, 20, 20).digest, Engine.chunk(other, 20, 20).digest)
    }

    // iOS: 3. The ledger

    @Test
    fun theGateAtEachDevicesLimits() {
        val mib = Registry.MEBIBYTE_BYTES
        for (budget in Registry.DEVICE_BUDGETS) {
            fun from(state: State, totalBytes: Long) = Engine.transition(budget.device, state, totalBytes)
            val threshold = budget.thresholdMiB * mib
            val hard = budget.hardCeilingMiB * mib
            val release = (budget.thresholdMiB - 32) * mib
            assertEquals("at the threshold is not over", State.NORMAL, from(State.NORMAL, threshold))
            assertEquals(State.SHEDDING_ACTIVE, from(State.NORMAL, threshold + 1))
            assertEquals(State.EMERGENCY_SHEDDING, from(State.NORMAL, hard + 1))
            assertEquals(State.SHEDDING_ACTIVE, from(State.SHEDDING_ACTIVE, release + 1))
            assertEquals(State.NORMAL, from(State.SHEDDING_ACTIVE, release))
            assertEquals(State.EMERGENCY_SHEDDING, from(State.EMERGENCY_SHEDDING, hard - 32 * mib + 1))
            assertEquals(State.SHEDDING_ACTIVE, from(State.EMERGENCY_SHEDDING, hard - 32 * mib))
            assertEquals(State.NORMAL, from(State.EMERGENCY_SHEDDING, release))
        }
    }

    @Test
    fun theBandStopsAHoveringSceneFromThrashing() {
        val hover = scenario("threshold-hover-hysteresis-gb6")
        val banded = Engine.run(hover)
        val bare = Engine.run(hover, hysteresisMiB = 0)
        assertTrue("the spikes do cross the threshold", banded.transitions > 0)
        assertTrue("with no band the gate flips three times as often", bare.transitions >= banded.transitions * 3)
        assertTrue("and loads and drops less", banded.loads + banded.drops < bare.loads + bare.drops)

        // A ledger swinging 21 MiB about the threshold stays shedding.
        var state = State.NORMAL
        var moves = 0
        for (step in 0..<100) {
            val next = Engine.transition(DeviceClass.GB6, state, (if (step % 2 == 0) 381 else 360) * Registry.MEBIBYTE_BYTES)
            if (next != state) moves += 1
            state = next
        }
        assertEquals(1, moves)
    }

    @Test
    fun anEmergencyShrinksFurtherAndRecovers() {
        val run = Engine.run(scenario("hong-kong-kowloon-gb4-emergency"))
        assertTrue(State.EMERGENCY_SHEDDING in run.states)
        assertEquals("back to normal once the spike is gone", State.NORMAL, run.state)
        assertTrue(run.finalBytes <= 260 * Registry.MEBIBYTE_BYTES)
    }

    // iOS: 4. Frame slices

    @Test
    fun theDropSliceStopsAtFourMilliseconds() {
        fun taken(vararg costs: Long) = Engine.slice(costs.toList(), 4_000).taken
        assertEquals(2L, taken(1_500, 1_500, 1_500))
        assertEquals("exactly at the budget fits", 3L, taken(1_500, 1_500, 1_000))
        assertEquals("the queue stops at the first that does not fit", 1L, taken(1_500, 3_000, 100))
        assertEquals("the first is always taken, so the queue moves", 1L, taken(5_000, 100))
        assertEquals(0L, taken())
        for (scenario in Registry.SCENARIOS) {
            val run = Engine.run(scenario)
            val budget = if (State.EMERGENCY_SHEDDING in run.states) Registry.EMERGENCY_DROP_SLICE_BUDGET_US else Registry.DROP_SLICE_BUDGET_US
            assertTrue(scenario.id, run.dropUsMax <= budget)
            assertTrue(scenario.id, run.rebuildUsMax <= Registry.REBUILD_SLICE_BUDGET_US)
        }
    }

    @Test
    fun aLongRebuildGoesOnInTheNextFrame() {
        assertEquals(8_600L, Engine.rebuildCost(201_600))
        assertEquals(listOf(6_000L, 4_050L), Engine.rebuildFrames(listOf(201_600, 30_000)))
        val vertices = listOf(400_000L, 400_000L, 10_000L)
        val frames = Engine.rebuildFrames(vertices)
        assertTrue(frames.all { it <= 6_000 })
        assertEquals(vertices.sumOf(Engine::rebuildCost), frames.sum())
    }

    @Test
    fun theLookaheadKeepsDetailAheadOfA300KmhTrain() {
        assertEquals(833L, Engine.lookaheadMeters(300))
        assertEquals(1_333L, Engine.positionMillimetres(300, 1))
        assertEquals("no drift over a minute", 4_800_000L, Engine.positionMillimetres(300, 3_600))
        for (slug in listOf("thsr-300kmh-taichung-gb6", "thsr-300kmh-dense-gb4-prefetch")) {
            val ahead = Engine.run(scenario(slug))
            val blind = Engine.run(scenario(slug), lookahead = false)
            assertEquals(slug, 0L, ahead.detailMisses)
            assertTrue("$slug: without the lookahead the detail comes late", blind.detailMisses > 0)
            assertEquals("$slug: the prefetch stays under the threshold", 0L, ahead.sheddingFrames)
        }
    }

    // iOS: verbatim

    @Test
    fun everyScenarioAndCaseMatchesVerbatim() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        for (check in Registry.CASES) assertEquals(check.id, check.expected, Engine.outcome(check))
    }

    @Test
    fun theDigestIsTheRegistrysTheDecisionsAndTheAudits() {
        val lines = Engine.lines()
        assertEquals(Registry.EXPECTED_DIGEST, Engine.digest(lines))
        assertEquals(Registry.SCENARIOS.map { "${it.id} ${it.expected}" } + Registry.CASES.map { "${it.id} ${it.expected}" }, lines)
        assertEquals(0xCBF2_9CE4_8422_2325uL, Engine.fnv1a64(""))
        assertEquals("00000000000000ab", Engine.hex(0xABuL))

        assertTrue("\ndigest=${Registry.EXPECTED_DIGEST}\n" in text("docs/decisions/1576.md"))
        val audit = text(AUDIT)
        assertTrue("EXPECTED_DIGEST = \"${Registry.EXPECTED_DIGEST}\"" in audit)
        for (constant in Registry.CONSTANTS) {
            assertTrue(constant.name, "\"${constant.name}\": (${constant.value}, \"${constant.kind.rawValue}\")" in audit)
        }
        for (scenario in Registry.SCENARIOS) assertTrue(scenario.slug, "\"${scenario.slug}\"" in audit)
    }

    /** iOS skips this without a Python; the Mac and the runners of the Android jobs have one, so here it must be there. */
    @Test
    fun thePythonAuditComputesTheSameDigest() {
        val script = StringsAndWiringTestSources.repositoryFile(AUDIT).path
        val process = ProcessBuilder("/usr/bin/python3", "-I", "-B", script, "--check").redirectErrorStream(true).start()
        val output = process.inputStream.bufferedReader().readText()
        assertEquals(output, 0, process.waitFor())
        assertTrue(output, "digest=${Engine.digest(Engine.lines())}" in output)
        val pending = ProcessBuilder("/usr/bin/python3", "-I", "-B", script, "--pending").start()
        assertEquals(Registry.PENDING_ASSUMPTIONS, pending.inputStream.bufferedReader().readLines().drop(1).map { it.trim() })
    }

    @Test
    fun theDecisionWritesTheSameLines() {
        val decision = text("docs/decisions/1576.md")
        val title = "### 1576. Map3D 64 m Morton 建築陰影代理子格、body/detail 雙段分離與 GPU 記憶體帳本／時間切片卸載合約（MAP3D-SHADOW-PROXY-64M-BUDGET-SPEC）"
        assertEquals(title, decision.lines().first())
        val lines = Regex("""(?m)^([SC]\d\d) (.+)$""").findAll(decision).associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(Registry.SCENARIOS.associate { it.id to it.expected } + Registry.CASES.associate { it.id to it.expected }, lines)
    }

    /** iOS's `testTheTablesRoundTripAndRunTheSameTwice` without its JSON: nothing here is stored or sent. */
    @Test
    fun aScenarioRunsTheSameTwice() {
        val first = scenario("thsr-300kmh-taichung-gb6")
        assertEquals(Engine.run(first), Engine.run(first))
    }

    // Android: the Swift files say the same

    /** Swift code with its comments gone. Neither file has `//` in a string. */
    private fun swift(name: String): String = text("Sources/GamePresentation/$name").replace(Regex("//.*"), "")

    private val spec = swift("Map3DShadowProxySubgridSpec.swift")
    private val engine = swift("Map3DShadowProxySubgridEngine.swift")
    private val kotlinFiles = listOf("Map3DShadowProxySubgridSpec.kt", "Map3DShadowProxySubgridEngine.kt")

    /** `hysteresisMiB` as Kotlin writes a constant: `HYSTERESIS_MIB`. */
    private fun kotlinName(swift: String) = swift.replace("MiB", "Mib").replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private val tables = mapOf(
        "constants" to Registry.CONSTANTS, "deviceBudgets" to Registry.DEVICE_BUDGETS, "boundaries" to Registry.BOUNDARIES,
        "scenarios" to Registry.SCENARIOS, "cases" to Registry.CASES,
    )

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val declared = Regex("""public static let (\w+)(?:: UInt64)? = (?!\[)(.+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].trim().replace("_", "") }
        assertEquals(58, declared.size)
        val lists = Regex("""public static let (\w+): \[\w+] = """).findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(tables.keys + "pendingAssumptions", lists.toSet())
        assertEquals("a declaration this test cannot read", Regex("""\bstatic (let|var)\b""").findAll(spec + engine).count(), declared.size + lists.size)
        val fields = Registry::class.java.declaredFields
            .filter { !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }.associateBy { it.name }
        assertEquals("the same constants on both sides", (declared.keys + lists).map(::kotlinName).toSet(), fields.keys)
        for ((name, literal) in declared) {
            val value = fields.getValue(kotlinName(name)).apply { isAccessible = true }.get(null)
            val expected: Any = if (literal.startsWith("0x")) literal.drop(2).toULong(16).toLong() else literal.trim('"')
            assertEquals(name, "$expected", "$value")
        }
        for (constant in Registry.CONSTANTS) assertEquals(constant.name, declared[constant.name], "${constant.value}")
    }

    /** A Kotlin row written out as Swift, field by field in order. */
    private fun swiftLiteral(name: String, value: Any?): String = when (value) {
        is String -> "\"$value\""
        is List<*> -> value.joinToString(", ", "[", "]")
        is Enum<*> -> "." + value.javaClass.getMethod("getRawValue").invoke(value)
        is Long -> if (name == "seed" || name == "emptyCellMask") "${value.toULong()}" else "$value"
        else -> error("no Swift for $value")
    }

    private fun swiftInit(row: Any): String = row.javaClass.declaredFields
        .filter { !it.isSynthetic && !Modifier.isStatic(it.modifiers) }
        .joinToString(", ", ".init(", ")") { field ->
            field.isAccessible = true
            "${field.name}: ${swiftLiteral(field.name, field.get(row))}"
        }

    /** Every row of the five tables, compared with the file but for its line breaks and how it writes a number. */
    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val number = Regex("""(?<![\w"])0x[0-9A-F]+|(?<=\d)_(?=\d)""")
        for ((name, rows) in tables) {
            val table = Regex("""static let $name: \[\w+] = \[\n(.*?)\n? {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)!!.groupValues[1]
            val swiftRows = table.split(Regex("""(?m)^ {8}(?=\.init\()""")).drop(1).map { row ->
                // A boundary's literal is text and keeps its `_`.
                val quoted = Regex("literal: \"[^\"]*\"").find(row)?.value
                val plain = row.trim().removeSuffix(",").replace(Regex("\\s+"), " ")
                    .replace(number) { if (it.value == "_") "" else "${it.value.drop(2).toULong(16)}" }
                if (quoted == null) plain else plain.replace(quoted.replace("_", ""), quoted)
            }
            val kotlinRows = rows.map(::swiftInit).map { row ->
                if (name == "constants") row.replace(Regex("""name: "(\w+)", value: \d+"""), "name: \"$1\", value: $1") else row
            }
            assertEquals(name, swiftRows.joinToString("\n"), kotlinRows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = listOf(
            DeviceClass.entries, State.entries, RangeMode.entries, Map3DShadowProxySubgridSegment.entries,
            Map3DShadowProxySubgridValueKind.entries, CaseKind.entries,
        ).associate { entries -> entries.first().javaClass.simpleName to entries.map { swiftLiteral("", it).drop(1) to it.name } }
        val declared = Regex("""public enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + engine)
            .associate { found ->
                found.groupValues[1] to Regex("""(?m)^ *case (\w+)$""").findAll(found.groupValues[2])
                    .map { it.groupValues[1] to kotlinName(it.groupValues[1]) }.toList()
            }
        assertEquals(6, declared.size)
        assertEquals(declared, kotlin)
    }

    /** The stored fields of every type, with their types, in Swift's order. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val declared = Regex("""(?ms)^public struct (\w+):[^{]*\{\n(.*?)\n}$""").findAll(spec + engine).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ {4}public var (\w+)(?:: ([\w\[\]]+)(?: = .+)?| = (\w+).*)$""").findAll(found.groupValues[2])
                .map { "${it.groupValues[1]}: ${it.groupValues[2].ifEmpty { it.groupValues[3].replace("0", "Int") }}" }.toList()
        }
        assertEquals(12, declared.size)
        val nested = "ClosedOpenRange" to listOf("start: Int", "end: Int")
        val short = mapOf("State" to "Map3DShadowProxySubgridLedgerState", "Long" to "Int", "ULong" to "UInt64", "Boolean" to "Bool")
        val sources = kotlinFiles.joinToString("\n") { StringsAndWiringTestSources.source(it) }
        val kotlin = Regex("""(?ms)^ *(?:internal )?data class (\w+)\(\n(.*?)\n *\)""").findAll(sources).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ *val (\w+): (.+),$""").findAll(found.groupValues[2]).map {
                val type = it.groupValues[2].replace(Regex("List<(\\w+)>"), "[$1]").replace(Regex("\\w+")) { word -> short[word.value] ?: word.value }
                "${it.groupValues[1]}: $type"
            }.toList()
        }
        assertEquals(nested.second, kotlin[nested.first])
        assertTrue("struct ClosedOpenRange: Sendable, Equatable {\n        public var start: Int\n        public var end: Int\n" in engine)
        assertEquals(declared, kotlin - nested.first)
    }

    /**
     * The rules are in Swift's functions, which no table shows. Each one's FNV-1a
     * without comments and white space: when one differs, iOS changed it. Carry
     * the change over to Kotlin, work out [swiftAnswers] again (decision 2056 §4)
     * and only then write the new number here.
     */
    private val swiftFunctions = mapOf(
        "budget" to "48f1d4c73475fa50",
        "problems" to "04157572e6419211",
        "drawnIndices" to "3c32ac73a6a0ac77",
        "mortonEncode" to "6bf5609f457913ce",
        "mortonDecode" to "4676e0810d7fbc2b",
        "splitMix" to "e4a35ad43eda0478",
        "chunkSeed" to "f4e4338fa46601bf",
        "lots" to "1e691b95bfdefbd7",
        "proxyShape" to "74cd7dd5935f493c",
        "chunk" to "0d7e77fa84882163",
        "lotDigest" to "7361b58ed582f6fa",
        "detailSummary" to "cd055d5b3a5539c1",
        "replayDigest" to "e38f1bf585a43520",
        "clampExtent" to "5a7f1efea74a695a",
        "cover" to "c3553e4d1b91a3c9",
        "casterMargin" to "f13f2c65e1f81522",
        "meetsRegion" to "67342322ffacaf79",
        "selectedCells" to "c6cf9d90a575b8ca",
        "ranges" to "f57a850dbd7bd2cb",
        "radii" to "9399405fef4ae995",
        "transition" to "4db7685b31de6e61",
        "admission" to "f85c26695294753e",
        "slice" to "2235e1ddf9867087",
        "dropCost" to "83c48a1db5848eaf",
        "rebuildCost" to "9f6de1500ee08e15",
        "rebuildFrames" to "d9c70135d12cee9d",
        "lookaheadMeters" to "c92fa095e2065b1a",
        "positionMillimetres" to "420c0b671608d1e6",
        "nearestSquared" to "bff353382b81ee4d",
        "spikeMiB" to "ba8ab207db8497f3",
        "run" to "8bfc86252a77613d",
        "summary" to "f63bea268e0a4922",
        "codes" to "8b051bbed2727ece",
        "joined" to "533a039a005340de",
        "outcome" to "09515a929b1f9d3c",
        "fnv1a64" to "f7e72337a15bea58",
        "hex" to "55d6c97014ff465d",
        "lines" to "30703d01ab709103",
        "digest" to "fa63aaecaae66001",
        "mismatches" to "68c68f6c75bd8dca",
        "pendingAssumptions" to "235380821be32365",
    )

    @Test
    fun everySwiftFunctionIsTheOneThisWasPortedFrom() {
        val functions = Regex("""(?ms)^ {4}(?:public |private )?static func (\w+)\b.*?\n {4}}$|^ {4}public var (drawnIndices): .*?$""")
            .findAll(spec + engine).map { (it.groupValues[1] + it.groupValues[2]) to hash(it.value) }.toList() +
            ("pendingAssumptions" to hash(spec.substringAfter("static let pendingAssumptions").substringBefore("public static func problems")))
        assertEquals("a name twice", functions.size, functions.toMap().size)
        assertEquals("a function this test cannot read", Regex("""\bstatic func\b""").findAll(spec + engine).count(), functions.size - 2)
        assertEquals(
            "iOS changed a rule: port it, then update this lock (decision 2056 §4)",
            swiftFunctions.entries.joinToString("\n") { "${it.key} ${it.value}" }, functions.joinToString("\n") { "${it.first} ${it.second}" },
        )
    }

    /** This file's own FNV-1a, so that a fault in the engine's cannot hide itself. */
    private fun fnv(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        return hash.toString(16).padStart(16, '0')
    }

    private fun hash(code: String): String = fnv(code.replace(Regex("\\s+"), ""))

    // Android: the Swift engine's own answers

    /** The generator of the Swift program in decision 2056 §4. */
    private class Random(private var state: ULong = 2056uL) {
        fun bits(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun next(bound: Long): Long = ((bits() shr 33) % bound.toULong()).toLong()

        fun flag(): Boolean = next(2) == 0L

        /** Swift works out every element of the list first, so the random ones among them always draw. */
        fun pick(vararg list: Long): Long = list[next(list.size.toLong()).toInt()]

        fun <T> pick(list: List<T>): T = list[next(list.size.toLong()).toInt()]

        fun list(most: Long, value: Random.() -> Long): List<Long> = List(next(most).toInt()) { value() }
    }

    private fun randomScenario(r: Random): Scenario {
        val budget = r.pick(Registry.DEVICE_BUDGETS)
        val column = r.next(200)
        val row = r.next(200)
        val columns = 1 + r.next(4)
        val rows = 1 + r.next(4)
        val seed = r.bits()
        val lots = r.next(60)
        val stepped = r.next(1_101) - 50
        val mask = r.pick(listOf(r.bits(), ULong.MAX_VALUE, 0uL, 0uL, 0uL, 0uL, 0uL, 0uL))
        val single = 12 + r.next(4_000)
        val double = 24 + r.next(8_000)
        val detail = r.next(6_000)
        val height = 8 + r.next(250)
        val x = column * 512 - 512 + r.next(columns * 512 + 1_024)
        val z = row * 512 - 512 + r.next(rows * 512 + 1_024)
        val headingX = r.next(3) - 1
        val headingZ = r.next(3) - 1
        val speed = r.pick(0, 130, 300, r.next(20_000))
        val frames = r.next(90)
        val extent = r.next(2_200)
        val mode = r.pick(RangeMode.entries)
        val fixed = budget.thresholdMiB - r.next(250)
        val spike = r.next(2) * r.next(200)
        val from = r.next(60)
        val until = from + r.next(60)
        val period = r.next(2) * r.next(80)
        return Scenario(
            "", "", "", budget.device, column, row, columns, rows, seed, lots, stepped, mask, single, double, detail, height, x, z, headingX,
            headingZ, speed, frames, extent, mode, fixed, spike, from, until, period, "",
        )
    }

    private fun gridLine(r: Random): String {
        val column = r.next(12) - 2
        val row = r.next(12) - 2
        val code = r.next(70) - 3
        val far = r.bits().toLong()
        val drawn = Engine.splitMix(r.bits())
        val seed = Engine.chunkSeed(r.bits(), column = r.next(1_000_000), row = r.next(1_000_000))
        val square = Engine.mortonDecode(code)
        return "${Engine.mortonEncode(column, row) ?: -1} ${square?.column ?: -1} ${square?.row ?: -1} " +
            "${Engine.mortonEncode(far, 0) ?: -1} ${Engine.mortonDecode(far)?.row ?: -1} ${drawn.state} ${drawn.value} $seed"
    }

    private fun chunkLine(r: Random): String {
        val s = randomScenario(r)
        val c = Engine.chunk(s, column = r.next(5_000), row = r.next(5_000))
        val cells = c.cells.joinToString(" ") {
            "${it.mortonCode},${it.indexStart},${it.indexCount},${it.minX},${it.minZ},${it.maxX},${it.maxZ},${it.maxHeightMeters}"
        }
        val summary = Engine.detailSummary(c, s)
        val numbers = listOf(
            c.column, c.row, c.lots.size, c.proxyIndices, c.proxyBytes, c.bodyBytes, c.detailBytes, c.detailVertices, c.baselineIndices,
            c.bodyIndices, c.maxHeightMeters, c.summaryBytes, summary.lots, summary.detailTriangles,
        )
        return "${numbers.joinToString(",")} $cells ${Engine.hex(c.digest)} ${Engine.replayDigest(summary, s)}"
    }

    /** Most cameras stand where the shadow square just meets, or just misses, the chunk or one of its squares. */
    private fun shadowLine(r: Random): String {
        val c = Engine.chunk(randomScenario(r), column = r.next(200), row = r.next(200))
        val cover = Engine.cover(r.next(2_400))
        val cell = r.pick(c.cells)
        val west = c.column * 512
        val north = c.row * 512
        val whole = 2 * c.maxHeightMeters
        val own = 2 * cell.maxHeightMeters
        val x = r.pick(
            west - whole - cover, west + 512 + whole + cover, west + cell.minX - own - cover, west + cell.maxX + own + cover,
            west + r.next(6_000) - 3_000,
        ) + r.next(3) - 1
        val z = r.pick(
            north - whole - cover, north + 512 + whole + cover, north + cell.minZ - own - cover, north + cell.maxZ + own + cover,
            north + r.next(6_000) - 3_000,
        ) + r.next(3) - 1
        val nearX = if (r.flag()) x else west + r.next(512)
        val nearZ = if (r.flag()) z else north + r.next(512)
        return "$cover ${Engine.casterMargin(r.next(700) - 100)} ${Engine.meetsRegion(c, nearX, nearZ, cover)} " +
            "${Engine.selectedCells(c, nearX, nearZ, cover).joinToString(",")} ${Engine.nearestSquared(c, nearX, nearZ)}"
    }

    private fun rangesLine(r: Random): String {
        var start = r.next(3) * 1_000
        val cells = (0L..<64).map { code ->
            val count = if (r.next(3) == 0L) 0 else 36 * (1 + r.next(5))
            Map3DShadowProxySubgridCell(code, start, count, 0, 0, 0, 0, 0).also { start += count }
        }
        val selected = r.list(48) { next(64) }
        val plan = Engine.ranges(cells, selected, if (r.next(4) == 0L) RangeMode.SINGLE_DRAW_RANGE else RangeMode.MERGED_RANGES)
        return "${plan.rawRuns} ${plan.exactIndices} ${plan.drawnIndices} ${plan.ranges.joinToString(",") { "${it.start}..${it.end}" }}"
    }

    /** Totals within two bytes of a limit. */
    private fun ledgerLine(r: Random): String {
        val budget = r.pick(Registry.DEVICE_BUDGETS)
        val state = r.pick(State.entries)
        val band = r.pick(32, 32, 0, 1, 80, r.next(300))
        val limit = r.pick(budget.thresholdMiB, budget.hardCeilingMiB, budget.thresholdMiB - band, budget.hardCeilingMiB - band, r.next(1_000))
        val total = limit * 1_048_576 + r.next(5) - 2
        val near = r.flag()
        val radii = Engine.radii(budget.device, state)
        return "${radii.body} ${radii.detail} ${Engine.transition(budget.device, state, total, band).rawValue} " +
            "${Engine.transition(budget.device, state, total).rawValue} " +
            "${Engine.admission(budget.device, near, band)} ${Engine.admission(budget.device, near)}"
    }

    private fun slicesLine(r: Random): String {
        val budget = r.next(60) * 100
        val taken = Engine.slice(r.list(9) { next(40) * 100 }, budget)
        val frames = Engine.rebuildFrames(r.list(7) { pick(0, 23, 24, 139_199, 139_200, 139_224, next(900_000)) })
        val s = randomScenario(r)
        return "${taken.taken} ${taken.spent} ${frames.joinToString(",")} ${Engine.dropCost(r.next(2_000_000_000))} " +
            "${Engine.rebuildCost(r.next(5_000_000))} ${Engine.lookaheadMeters(r.next(2_000) - 500)} " +
            "${Engine.positionMillimetres(r.next(2_000) - 500, r.next(2_000_000_000))} ${Engine.spikeMiB(s, r.next(200))}"
    }

    private fun outcomeLine(r: Random): String {
        fun word() = ((r.bits() shr 32) and (r.bits() shr 32)).toLong()
        val kind = r.pick(CaseKind.entries)
        val inputs = when (kind) {
            CaseKind.MORTON_ENCODE -> listOf(r.next(12) - 2, r.next(12) - 2)
            CaseKind.MORTON_DECODE -> listOf(r.next(70) - 3)
            CaseKind.MORTON_BIJECTION -> emptyList()
            CaseKind.PROXY_BOX -> listOf(r.next(100_000), r.next(100_000))
            CaseKind.RANGE_MERGE ->
                listOf(r.next(2), r.next(4) * 36, word(), word(), word() or word(), word() or word())
                    .take(7 - r.pick(1, 1, 1, 1, 7, 6, 5, 4, 3, 2).toInt())
            CaseKind.EXTENT_CLAMP -> r.list(6) { pick(219, 220, 221, 1_799, 1_800, 1_801, next(4_000) - 1_000) }
            CaseKind.RESIDENCY -> listOf(r.next(4), r.next(3)) + r.list(14) { pick(0, 1, 1, next(1_800)) }
            CaseKind.LEDGER -> listOf(r.next(4)) + r.list(12) { next(1_000) }
            CaseKind.DROP_SLICE -> listOf(r.next(60) * 100) + r.list(9) { next(40) * 100 }
            CaseKind.REBUILD_SLICE -> r.list(6) { next(900_000) }
            CaseKind.LOOKAHEAD -> r.list(6) { next(1_000) - 200 }
        }
        return Engine.outcome(Map3DShadowProxySubgridCase("", "", kind, inputs, ""))
    }

    /** Heavy chunks round a camera on their corners and middles, and great spikes: queues longer than a slice, many as far off. */
    private fun crowdedScenario(r: Random): Scenario {
        val s = randomScenario(r)
        val columns = 1 + r.next(6)
        val rows = 1 + r.next(6)
        val lots = 1 + r.next(4)
        val mask = if (r.flag()) 0uL else r.bits()
        val frames = r.next(60)
        val body = 12 + r.next(300_000)
        val detail = r.pick(0, 46_400, 23_200, r.next(3_000), r.next(400_000))
        val x = s.originColumn * 512 + r.next(2 * columns + 1) * 256
        val z = s.originRow * 512 + r.next(2 * rows + 1) * 256
        val speed = r.pick(0, 0, r.next(5_000), r.next(60_000))
        val fixed = Registry.budget(s.device).thresholdMiB - r.next(5_000)
        val spike = r.next(6_000)
        val until = s.spikeFromFrame + r.next(12)
        val period = r.next(30)
        return s.copy(
            columns = columns, rows = rows, lots = lots, emptyCellMask = mask, frames = frames, bodyTrianglesSingle = body,
            bodyTrianglesStepped = body, detailTriangles = detail, startX = x, startZ = z, speedKmh = speed, fixedResidentMiB = fixed,
            spikeMiB = spike, spikeUntilFrame = until, spikePeriodFrames = period,
        )
    }

    private fun runLine(asked: Scenario, r: Random): String {
        val x = Engine.run(asked, lookahead = r.next(3) > 0, hysteresisMiB = r.pick(32, 32, 0, r.next(64)))
        val s = x.shadow
        val numbers = listOf(
            x.chunks, x.lots, s.selectedCells, s.nonEmptyCells, s.ranges, s.drawnIndices, s.exactIndices, s.baselineIndices, s.bodyIndices,
            s.savingsPermille, s.bodyOnlySavingsPermille, x.peakBytes, x.finalBytes, x.transitions, x.sheddingFrames, x.loads, x.drops,
            x.dropUsMax, x.dropDeferredFrames, x.rebuilds, x.rebuildUsMax, x.rebuildDeferredFrames, x.detailMisses, x.summaryBytes,
        )
        return "${x.firstChunkDigest} ${numbers.joinToString(",")} ${x.state.rawValue} ${x.states.joinToString("") { it.rawValue.take(1) }}"
    }

    private val questions = mapOf<String, (Random) -> String>(
        "grid" to ::gridLine, "chunk" to ::chunkLine, "shadow" to ::shadowLine, "ranges" to ::rangesLine, "ledger" to ::ledgerLine,
        "slices" to ::slicesLine, "outcome" to ::outcomeLine, "run" to { runLine(randomScenario(it), it) },
        "queue" to { runLine(crowdedScenario(it), it) },
    )

    /**
     * What the Swift engine answered to 10,000 questions of each kind: the
     * FNV-1a of every 1,000 lines. Worked out by running the Swift files with
     * the program in decision 2056 §4, not by this code.
     */
    private val swiftAnswers = mapOf(
        "grid" to listOf(
            "2771267ac1c4ca6f", "1ec0afbe21b45c76", "222c51549a9f5e96", "a644644adb7bc46a", "bd38b769d835455b",
            "81eb4ee3d3d08238", "330587e74a33de9d", "e87023278e31030a", "31e51fcef5227b91", "c6ca9bd3a1375c66",
        ),
        "chunk" to listOf(
            "8b692a9c08cf776e", "38f114c580cd28c3", "2b206711e8e76458", "b32c1f9df238828c", "de956c3c71d2a950",
            "851d96672a09fa9f", "9a3e8a4e7cfbbfa8", "8347026397e2662f", "8b4f729e7da5fdce", "99e77e7f64d793e8",
        ),
        "shadow" to listOf(
            "363538da91289bfe", "ecfb4e481decb9c5", "768fb08254849756", "c2636cf6ae985540", "b8aabeb8c9c8c8ec",
            "12c91da43d6961b1", "ac25ed010ceed893", "b81aba16d7207129", "0c7d5e702316fb6d", "5c0e773da723e3c6",
        ),
        "ranges" to listOf(
            "d3b163a2f261a7ff", "5f96c9dbde64c48a", "7e02c4ade4be88eb", "1045dc31acc4ecf3", "9990553f035ae356",
            "75685db89d6ff65d", "6c2fd52a3f33d213", "5f95fc9e6b89abdd", "c616901559f41d64", "3518d548fa6a4086",
        ),
        "ledger" to listOf(
            "2e10250bfc2d688c", "ca1006e5dc47dfb9", "33d559ad2b33b69f", "538fd0cda73e2c8b", "704b0feada840793",
            "f573e19f1599e1bc", "f8abe133c4fd9d36", "7a40f5b8e0f7c228", "26d23bb428f63a3c", "c7c4622f569324cd",
        ),
        "slices" to listOf(
            "1a211e0aff18a833", "0cd5f14e360cd66b", "3e34fabb73aded02", "ea9130b34aec89c4", "a1c0caa111d38ccd",
            "7a2370cf1a4159dc", "1a32bd50b15923cc", "29e80d20c016e83a", "8545f44590cfc5a0", "7a0dc3e8fb1f6772",
        ),
        "outcome" to listOf(
            "4f709042d765807c", "31602f5826999116", "22126850af6b9bd1", "228cba69ff3f476d", "0f48f73c3e30cd7f",
            "73dd6e742abe0799", "58ec9d6c671aff81", "02fe331fe4066329", "0ee4dd7749a0cf77", "1228cc36b8f1ca8c",
        ),
        "run" to listOf(
            "7ed1019a9644875e", "5ced60201e038012", "c696d5cdbca3b2f7", "7ac3da673c6277ff", "d2cde15870500d22",
            "ba6e8f9792203d84", "8281d769231c7cc5", "88c15a8b8a69bc8a", "58e2f89d2af88656", "7769b812fdb09ecc",
        ),
        "queue" to listOf(
            "18ffe4d113c43318", "bde59de71d29ca18", "1638c0d7316af2af", "2c53da3e17d24442", "89467232479442c5",
            "531d7c588ec6a3fb", "79e60eab4a8fef45", "6fd0848478d699b3", "7e1620a0575f00ab", "9fbc87d38bc8554a",
        ),
    )

    @Test
    fun answersNinetyThousandRandomQuestionsAsSwiftDoes() {
        assertEquals(questions.keys, swiftAnswers.keys)
        for ((kind, sums) in swiftAnswers) {
            val random = Random()
            assertEquals(10, sums.size)
            for ((block, sum) in sums.withIndex()) {
                val lines = buildString { repeat(1_000) { append(questions.getValue(kind)(random)).append('\n') } }
                assertEquals("$kind, questions ${block * 1_000} on", sum, fnv(lines))
            }
        }
    }

    // Android: what the ported cases and the random questions do not reach

    /** Where Swift stops the app, an exception, never a figure. */
    @Test
    fun whatStopsSwiftIsRefused() {
        val first = Registry.SCENARIOS.first()
        val refused = listOf<() -> Unit>(
            { Engine.chunkSeed(0uL, column = -1, row = 0) },
            { Engine.chunkSeed(0uL, column = 0, row = -1) },
            { Engine.chunk(first.copy(lots = -1), 0, 0) },
            { Engine.chunk(first.copy(maxHeightMeters = 6), 0, 0) },
            { Engine.run(first.copy(columns = -1)) },
            { Engine.run(first.copy(rows = -1)) },
            { Engine.run(first.copy(frames = -1)) },
            { Engine.spikeMiB(first.copy(spikeMiB = 1, spikeFromFrame = 2, spikeUntilFrame = 1), 0) },
            { Engine.outcome(Registry.CASES[4].copy(inputs = listOf(0, 36, -1))) },
        )
        for ((index, body) in refused.withIndex()) assertThrows("$index", IllegalArgumentException::class.java) { body() }
        assertThrows(ArithmeticException::class.java) { Engine.chunk(first.copy(maxHeightMeters = 7), 0, 0) }
        val cells = Engine.chunk(first, 0, 0).cells
        assertThrows(IndexOutOfBoundsException::class.java) { Engine.ranges(cells, listOf(64), RangeMode.MERGED_RANGES) }
        assertThrows(ArithmeticException::class.java) { Engine.ranges(cells, listOf(1L shl 32), RangeMode.MERGED_RANGES) }
        assertThrows(ArithmeticException::class.java) { Engine.outcome(Registry.CASES[11].copy(inputs = listOf(1L shl 32, 1))) }
    }

    /**
     * One building whose body and detail fill the ledger to the byte: a detail
     * may bring it up to the threshold and no further. A 1 MiB spike keeps it
     * out of the first build, so it comes by the rebuild queue.
     */
    @Test
    fun aRebuildMayFillTheLedgerToTheByte() {
        val tight = Registry.SCENARIOS.first().copy(
            columns = 1, rows = 1, lots = 1, steppedPermille = 0, bodyTrianglesSingle = 12, detailTriangles = 58_240, startX = 10_496,
            startZ = 10_496, speedKmh = 0, frames = 4, fixedResidentMiB = 254, spikeMiB = 1, spikeFromFrame = 0, spikeUntilFrame = 1,
        )
        val full = Engine.run(tight)
        assertEquals(1L, full.rebuilds)
        assertEquals(260 * Registry.MEBIBYTE_BYTES, full.finalBytes)
        assertEquals(0L, Engine.run(tight.copy(detailTriangles = 58_241)).rebuilds)
    }

    /** The camera 200 m from one chunk and 312 m from another, both details too large for one slice: the farther goes first. */
    @Test
    fun theFartherDetailIsReleasedFirst() {
        val asked = Registry.SCENARIOS.first().copy(
            device = DeviceClass.GB12_PLUS, columns = 3, rows = 1, lots = 30, emptyCellMask = 0x5555_5555_5555_5555uL, detailTriangles = 400_000,
            startX = 21 * 512 + 200, startZ = 20 * 512 + 256, headingX = 0, frames = 2, fixedResidentMiB = -4_000, spikeMiB = 6_000,
            spikeFromFrame = 1, spikeUntilFrame = 2,
        )
        val (near, _, far) = (20L..22).map { Engine.chunk(asked, it, 20) }
        assertNotEquals(near.summaryBytes, far.summaryBytes)
        val run = Engine.run(asked)
        assertEquals(listOf(State.NORMAL, State.EMERGENCY_SHEDDING), run.states)
        assertEquals(1L, run.drops)
        assertEquals(1L, run.dropDeferredFrames)
        assertEquals(far.summaryBytes, run.summaryBytes)
    }

    @Test
    fun aCostStepsAtAWholeMicrosecond() {
        assertEquals(listOf(120L, 120L, 121L), listOf(0L, 65_535L, 65_536L).map(Engine::dropCost))
        assertEquals(listOf(200L, 200L, 201L), listOf(0L, 23L, 24L).map(Engine::rebuildCost))
    }

    /** With no spike Swift never looks at its frames. */
    @Test
    fun noSpikeIsNothingWhateverItsFrames() {
        val none = Registry.SCENARIOS.first().copy(spikeMiB = 0, spikeFromFrame = 2, spikeUntilFrame = 1)
        assertEquals(0L, Engine.spikeMiB(none, 0))
    }

    @Test
    fun theDigestTakesTextOfAnyLanguage() {
        assertEquals(fnv("台北 é 🚉"), Engine.hex(Engine.fnv1a64("台北 é 🚉")))
    }

    /** No chunks and no frames are asked for: Swift answers, and so does this. */
    @Test
    fun aRunOverNothingIsEmpty() {
        val first = Registry.SCENARIOS.first()
        val nothing = Engine.run(first.copy(rows = 0, frames = 2))
        assertEquals(0L, nothing.chunks)
        assertEquals(0uL, nothing.firstChunkDigest)
        assertEquals(150 * Registry.MEBIBYTE_BYTES, nothing.peakBytes)
        assertEquals(listOf(State.NORMAL, State.NORMAL), nothing.states)
        assertEquals(Map3DShadowProxySubgridShadowTotals(0, 0, 0, 0, 0, 0, 0, 0, 0), nothing.shadow)
        val still = Engine.run(first.copy(frames = 0))
        assertEquals(emptyList<State>(), still.states)
        assertEquals(still.peakBytes, still.finalBytes)
    }

    /** Figures past 32 bits, which Swift's `Int` holds. */
    @Test
    fun figuresPast32BitsAreKept() {
        val far = Engine.chunk(Registry.SCENARIOS.first(), column = 0, row = 0)
        assertEquals(2 * 3_000_000_000L * 3_000_000_000L, Engine.nearestSquared(far, x = 3_000_000_512, z = 3_000_000_512))
        assertEquals(1_333_333_333_333L, Engine.positionMillimetres(speedKmh = 300, frames = 1_000_000_000))
        assertEquals(860 * 1_048_576L * 8, Engine.admission(DeviceClass.GB12_PLUS, near = false, hysteresisMiB = 720 - 860 * 8))
    }

    /** iOS tests that nothing is wrong with the tables; here is that each fault is told. */
    @Test
    fun problemsTellsEveryFault() {
        fun <T> List<T>.with(index: Int, change: (T) -> T) = mapIndexed { i, row -> if (i == index) change(row) else row }
        val constants = Registry.CONSTANTS
        val budgets = Registry.DEVICE_BUDGETS
        val scenarios = Registry.SCENARIOS
        val cases = Registry.CASES
        assertEquals(listOf("a constant is listed twice"), Registry.problems(constants = constants + constants.first()))
        assertEquals(listOf("the device order"), Registry.problems(deviceBudgets = budgets.dropLast(1)))
        for ((said, change) in listOf<Pair<List<String>, (Map3DShadowProxySubgridDeviceBudget) -> Map3DShadowProxySubgridDeviceBudget>>(
            listOf("gb4: detail reaches past body", "gb6: not above gb4") to { it.copy(detailRadiusMeters = 600) },
            emptyList<String>() to { it.copy(thresholdMiB = 33) },
            listOf("gb4: the threshold is inside the band") to { it.copy(thresholdMiB = 32) },
            emptyList<String>() to { it.copy(thresholdMiB = 287) },
            listOf("gb4: the hard ceiling is inside the band") to { it.copy(thresholdMiB = 288) },
            listOf("gb6: not above gb4") to { it.copy(bodyRadiusMeters = 900) },
            listOf("gb6: not above gb4") to { it.copy(detailRadiusMeters = 280) },
            listOf("gb6: not above gb4") to { it.copy(thresholdMiB = 380, hardCeilingMiB = 459) },
            listOf("gb6: not above gb4") to { it.copy(hardCeilingMiB = 460) },
        )) assertEquals(said, Registry.problems(deviceBudgets = budgets.with(0, change)))
        assertEquals(emptyList<String>(), Registry.problems(deviceBudgets = budgets.with(3) { it.copy(bodyRadiusMeters = 2_000) }))
        assertEquals(
            listOf("gb12Plus: body reaches past Map3DScene.detailRadius"),
            Registry.problems(deviceBudgets = budgets.with(3) { it.copy(bodyRadiusMeters = 2_001) }),
        )
        assertEquals(listOf("the scenarios are not S01 to S12"), Registry.problems(scenarios = scenarios.drop(1)))
        assertEquals(listOf("the scenarios are not S01 to S12"), Registry.problems(scenarios = scenarios.dropLast(1)))
        assertEquals(listOf("a scenario slug is used twice"), Registry.problems(scenarios = scenarios.with(1) { it.copy(slug = scenarios[0].slug) }))
        for ((what, change) in listOf<Pair<String?, (Scenario) -> Scenario>>(
            "heading" to { it.copy(headingX = 2) }, "heading" to { it.copy(headingX = -2) },
            "heading" to { it.copy(headingZ = 2) }, "heading" to { it.copy(headingZ = -2) },
            "sizes" to { it.copy(frames = 0) }, "sizes" to { it.copy(columns = 0) }, "sizes" to { it.copy(rows = 0) }, "sizes" to { it.copy(lots = 0) },
            null to { it.copy(maxHeightMeters = 8) }, "height" to { it.copy(maxHeightMeters = 7) },
            "spike" to { it.copy(spikeFromFrame = 1) },
            null to { it.copy(bodyTrianglesSingle = 12, bodyTrianglesStepped = 24) },
            "a body lighter than its proxy" to { it.copy(bodyTrianglesSingle = 11) },
            "a body lighter than its proxy" to { it.copy(bodyTrianglesStepped = 23) },
        )) assertEquals(listOfNotNull(what).map { "S01: $it" }, Registry.problems(scenarios = scenarios.with(0, change)))
        assertEquals(listOf("the cases are not C01 to C16"), Registry.problems(cases = cases + cases.last()))
        assertEquals(listOf("the cases are not C01 to C16"), Registry.problems(cases = cases + cases.last().copy(id = "C17")))
        assertEquals(listOf("a case kind has no case"), Registry.problems(cases = cases.with(0) { it.copy(kind = CaseKind.LEDGER) }))
        assertEquals(
            listOf("S02", "C16"),
            Engine.mismatches(scenarios.take(2).with(1) { it.copy(expected = "x") }, cases.with(15) { it.copy(expected = "x") }),
        )
    }

    @Test
    fun bothFilesArePlainIntegerKotlin() {
        for (name in kotlinFiles) {
            val code = StringsAndWiringTestSources.source(name).replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("\"[^\"\n]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("kotlin.math.", "io.github.a91453.railwaygame.Map3DShadowProxySubgrid")
            assertTrue("$name imports $imports", imports.all { line -> allowed.any(line::startsWith) })
            assertFalse("$name has a floating-point number", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(code))
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }

    private companion object {
        const val AUDIT = "tools/map3d-preview/map3d_shadow_proxy_64m_audit.py"
    }
}
