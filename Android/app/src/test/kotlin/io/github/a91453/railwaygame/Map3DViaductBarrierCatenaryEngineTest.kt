package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.Map3DViaductBarrierCatenaryRegistry as Registry
import io.github.a91453.railwaygame.VBCBarrierSelector as Selector
import io.github.a91453.railwaygame.VBCBarrierType as Barrier
import io.github.a91453.railwaygame.VBCCatenaryPlanner as Masts
import io.github.a91453.railwaygame.VBCDeckStructure as Deck
import io.github.a91453.railwaygame.VBCHoodPlanner as Hoods
import io.github.a91453.railwaygame.VBCLineClass as LineClass
import io.github.a91453.railwaygame.VBCNeutralSection as Neutral
import io.github.a91453.railwaygame.VBCSensitivity as Beside
import io.github.a91453.railwaygame.VBCStandardCaseRunner as Runner

/**
 * Decision 2062: the Android copy of iOS's decision 1530. First iOS's own cases
 * (`Tests/GamePresentationTests/Map3DViaductBarrierCatenaryTests.swift`) by the
 * same names with the same numbers, then Android's: the numbers at both ends of 64
 * bits, the Swift files read as text and held to the Kotlin ones, and checksums of
 * what the Swift engine answers to 100,000 random questions.
 */
class Map3DViaductBarrierCatenaryEngineTest {
    private fun catenary(
        lineClass: LineClass = LineClass.ELEVATED_TRUNK,
        traction: VBCTraction = VBCTraction.OVERHEAD_CATENARY,
        tracks: Long = 2,
        radius: Long = 0,
        length: Long = 500,
        neutral: Neutral? = null,
    ): VBCCatenaryResult = Masts.plan(lineClass, traction, tracks, radius, length, neutral)

    private fun tunnel(length: Long, bed: VBCTrackBed = VBCTrackBed.SLAB, turnout: Long? = null, platform: Long? = null) =
        VBCTunnelInput(length, bed, turnout, platform)

    private fun sides(lineClass: LineClass, speed: Long, left: Beside, right: Beside, deck: Deck = Deck.CONCRETE_VIADUCT, cap: Long? = null) =
        Selector.select(lineClass, speed, VBCViaductInput(deck, left, right, cap)) as VBCBarrierResult.Placed

    // region iOS's cases

    @Test
    fun constantsAndTablesAreComplete() {
        for (name in listOf(
            "maxStaggerDevCm", "cmPerMetre", "sagittaDivisor", "portalMinTracks", "maxTracks", "conventionalMaxKmh",
            "fullTubeMinSpeedKmh", "hoodTurnoutClearM", "hoodPlatformClearM",
        )) {
            assertTrue(name, Registry.constant(name) > 0)
        }
        assertEquals(30, Registry.constant("maxStaggerDevCm"))
        assertEquals(100, Registry.constant("cmPerMetre"))
        assertEquals(8, Registry.constant("sagittaDivisor"))
        assertEquals(Registry.constants.size, Registry.constants.map { it.name }.toSet().size)
        assertEquals(Barrier.entries, Registry.barrierRules.map { it.type })
        assertEquals((0L until 5).toList(), Registry.barrierRules.map { it.rank })
        val heights = Registry.barrierRules.map { it.heightCm }
        assertEquals(heights.sorted(), heights)
        assertEquals(110L, Registry.barrierRule(Barrier.LOW_PARAPET110CM)?.heightCm)
        assertEquals(240L, Registry.barrierRule(Barrier.ABSORPTIVE_WALL240CM)?.heightCm)
        assertEquals(360L, Registry.barrierRule(Barrier.SEMI_ENCLOSED_HOOD360CM)?.heightCm)
        assertEquals(LineClass.entries.size * Beside.entries.size, Registry.barrierMatrix.size)
        assertFalse(Registry.barrierMatrix.any { it.barrier == Barrier.FULL_ACOUSTIC_TUBE || it.barrier == Barrier.NONE })
        assertEquals(listOf<Long>(34, 22, 12, 0), Registry.hoodLadderM)
        assertEquals(Registry.spanLadderM.sortedDescending(), Registry.spanLadderM)
        assertEquals(50L, Registry.lineClassRule(LineClass.ELEVATED_TRUNK)?.baseSpanM)
        assertEquals(55L, Registry.lineClassRule(LineClass.HIGH_SPEED)?.baseSpanM)
        assertEquals((1..12).map { "S" + "$it".padStart(2, '0') }, Registry.scenarios.map { it.id })
        assertEquals((1..16).map { "C" + "$it".padStart(2, '0') }, Registry.standardCases.map { it.id })
    }

    /** Nothing is saved on Android: what is left of iOS's case is the names it saves under, and equal values. */
    @Test
    fun registryRoundTripsThroughJSON() {
        val first = Registry.scenarios[0]
        assertEquals("highSpeed", first.lineClass.rawValue)
        assertEquals("hospitalSchoolDense", first.viaduct?.left?.rawValue)
        assertEquals(Registry.scenarios, Registry.scenarios.map { it.copy(viaduct = it.viaduct?.copy(), tunnel = it.tunnel?.copy()) })
        assertEquals(Registry.standardCases, Registry.standardCases.map { it.copy() })
    }

    @Test
    fun thirdRailNeverGetsAMast() {
        for (tracks in listOf<Long>(0, 1, 2, 4, 9)) {
            for (radius in listOf<Long>(-5, 0, 100, 300, 5_000)) {
                val result = catenary(LineClass.URBAN_CONVENTIONAL, VBCTraction.THIRD_RAIL, tracks, radius, neutral = Neutral(100, 120))
                assertEquals(VBCMastKind.THIRD_RAIL, result.kind)
                assertEquals(emptyList<Long>(), result.mastPositionsM)
                assertEquals(emptyList<Long>(), result.anchorsM)
                assertEquals(0, result.posts)
                assertEquals("catenary(thirdRail,masts=0,posts=0,anchors=none)", result.formatted)
            }
        }
    }

    @Test
    fun oneTrackIsCantileverAndTwoToFourArePortalGantries() {
        val single = catenary(tracks = 1)
        assertEquals(VBCMastKind.CANTILEVER_SINGLE, single.kind)
        assertEquals(single.mastPositionsM.size.toLong(), single.posts)
        for (tracks in 2L..4) {
            val gantry = catenary(tracks = tracks)
            assertEquals("$tracks", VBCMastKind.PORTAL_GANTRY, gantry.kind)
            assertEquals(gantry.mastPositionsM.size * 2L, gantry.posts)
        }
        assertEquals("catenary(invalid,tracks=0)", catenary(tracks = 0).formatted)
        assertEquals("catenary(invalid,tracks=5)", catenary(tracks = 5).formatted)
        assertEquals("catenary(invalid,R=-1)", catenary(radius = -1).formatted)
        assertEquals("catenary(invalid,section=0)", catenary(length = 0).formatted)
        assertEquals("catenary(invalid,neutral=400-600)", catenary(neutral = Neutral(400, 600)).formatted)
    }

    @Test
    fun sagittaFormulaIsExactCeiling() {
        assertEquals(0, Masts.sagittaCm(55, 0))
        assertEquals(27, Masts.sagittaCm(25, 300))
        assertEquals(38, Masts.sagittaCm(30, 300))
        assertEquals(30, Masts.sagittaCm(25, 261))
        assertEquals(31, Masts.sagittaCm(25, 260))
        // 100 x 40² / (8 x 500) = 40 exactly: no rounding up.
        assertEquals(40, Masts.sagittaCm(40, 500))
    }

    @Test
    fun curveSpanKeepsSagittaWithinThePantographOnEveryRadius() {
        val limit = Registry.constant("maxStaggerDevCm")
        for (lineClass in LineClass.entries) {
            val base = Registry.lineClassRule(lineClass)!!.baseSpanM
            var previous = 0L
            for (radius in 100L..6_000 step 7) {
                val span = Masts.span(lineClass, radius)
                if (span == null) {
                    assertTrue(Masts.sagittaCm(25, radius) > limit)
                    continue
                }
                assertTrue(Masts.sagittaCm(span, radius) <= limit)
                assertTrue(span <= base)
                assertTrue("a wider curve never needs closer masts", span >= previous)
                previous = span
                // The next longer span on the ladder would pass the limit.
                Masts.ladder(lineClass).lastOrNull { it > span }?.let { assertTrue(Masts.sagittaCm(it, radius) > limit) }
            }
        }
        assertEquals(50L, Masts.span(LineClass.ELEVATED_TRUNK, 0))
        assertEquals(55L, Masts.span(LineClass.HIGH_SPEED, 0))
    }

    @Test
    fun taiwanEastRadius300IsDensifiedTo25Metres() {
        val result = catenary(LineClass.ELEVATED_TRUNK, tracks = 1, radius = 300, length = 300)
        assertEquals(VBCMastKind.CANTILEVER_SINGLE, result.kind)
        assertEquals(25, result.spanM)
        assertEquals(27, result.sagittaCm)
        assertTrue(result.sagittaCm < 30)
        assertEquals((0L..300 step 25).toList(), result.mastPositionsM)
    }

    @Test
    fun radiusBoundaryAt261And260() {
        val ok = catenary(tracks = 1, radius = 261, length = 200)
        assertEquals(25, ok.spanM)
        assertEquals(30, ok.sagittaCm)
        val tight = catenary(tracks = 1, radius = 260, length = 200)
        assertEquals(VBCMastKind.RADIUS_TOO_TIGHT, tight.kind)
        assertEquals("catenary(radiusTooTight,R=260m,sag25=31cm,masts=0)", tight.formatted)
    }

    @Test
    fun neutralSectionEndsAreAnchorMasts() {
        val result = catenary(length = 1_000, neutral = Neutral(480, 520))
        assertEquals(listOf<Long>(480, 520), result.anchorsM)
        assertTrue(result.mastPositionsM.containsAll(result.anchorsM))
        assertEquals(22, result.mastPositionsM.size)
        assertEquals("ascending, none twice", result.mastPositionsM.toSortedSet().toList(), result.mastPositionsM)
        assertTrue(result.mastPositionsM.zipWithNext().all { (a, b) -> b - a <= result.spanM })
        // A neutral section at the very start or end does not add a mast twice.
        assertEquals(listOf<Long>(0, 50, 100), catenary(length = 100, neutral = Neutral(0, 50)).mastPositionsM)
        assertEquals(listOf<Long>(0, 50, 100), catenary(length = 100, neutral = Neutral(50, 100)).mastPositionsM)
    }

    @Test
    fun barrierSidesAreIndependent() {
        val (left, right) = sides(LineClass.ELEVATED_TRUNK, 130, Beside.HOSPITAL_SCHOOL_DENSE, Beside.INDUSTRIAL_OPEN)
        assertEquals(Barrier.SEMI_ENCLOSED_HOOD360CM, left.type)
        assertEquals(280L + 120, left.clearanceCm)
        assertEquals(Barrier.LOW_PARAPET110CM, right.type)
        assertEquals(280, right.clearanceCm)
    }

    @Test
    fun fullTubeNeedsBothSidesAndSpeed() {
        fun both(lineClass: LineClass, speed: Long) = sides(lineClass, speed, Beside.HOSPITAL_SCHOOL_DENSE, Beside.HOSPITAL_SCHOOL_DENSE)
        val tube = both(LineClass.HIGH_SPEED, 300)
        assertEquals(Barrier.FULL_ACOUSTIC_TUBE, tube.left.type)
        assertEquals(Barrier.FULL_ACOUSTIC_TUBE, tube.right.type)
        assertEquals(Barrier.SEMI_ENCLOSED_HOOD360CM, both(LineClass.HIGH_SPEED, 299).left.type)
        assertEquals(Barrier.SEMI_ENCLOSED_HOOD360CM, both(LineClass.ELEVATED_TRUNK, 300).left.type)
    }

    @Test
    fun steelTrussNeverCarriesAnOutwardHood() {
        for (lineClass in LineClass.entries) for (left in Beside.entries) for (right in Beside.entries) {
            val placed = sides(lineClass, 320, left, right, Deck.STEEL_TRUSS_BRIDGE)
            for (side in listOf(placed.left, placed.right)) {
                assertTrue(Selector.rank(side.type) <= Selector.rank(Barrier.LOW_PARAPET110CM))
                assertEquals(false, Registry.barrierRule(side.type)?.outwardHood)
            }
        }
    }

    @Test
    fun airportCapStepsDown() {
        for (cap in listOf<Long>(0, 50, 109, 110, 239, 240, 300, 359, 360, 1_000)) {
            val (left, right) = sides(LineClass.ELEVATED_TRUNK, 130, Beside.HOSPITAL_SCHOOL_DENSE, Beside.GENERAL_RESIDENTIAL, cap = cap)
            assertTrue("$cap", left.heightCm <= cap && right.heightCm <= cap)
        }
        val refused = VBCViaductInput(Deck.CONCRETE_VIADUCT, Beside.HOSPITAL_SCHOOL_DENSE, Beside.GENERAL_RESIDENTIAL, -1)
        assertEquals("barrier(invalid,cap=-1)", Selector.select(LineClass.ELEVATED_TRUNK, 130, refused).formatted)
    }

    @Test
    fun hoodTableAndLongTunnelAt300() {
        assertEquals(34, Hoods.tableLength(300, 7_360))
        assertEquals(22, Hoods.tableLength(300, 4_999))
        assertEquals(12, Hoods.tableLength(260, 300))
        assertEquals(22, Hoods.tableLength(259, 5_000))
        assertEquals(0, Hoods.tableLength(200, 999))
        assertEquals(0, Hoods.tableLength(199, 20_000))
        assertEquals(0, Hoods.tableLength(130, 20_000))
        assertEquals(VBCHoodResult(34, 34, 34, VBCHoodReason.FIT), Hoods.plan(300, tunnel(7_360)))
        assertEquals(22, Hoods.plan(300, tunnel(7_360, VBCTrackBed.BALLAST)).wantM)
    }

    @Test
    fun hoodNeverEntersTheTurnoutThroat() {
        val clear = Registry.constant("hoodTurnoutClearM")
        for (distance in 0L..80) {
            val result = Hoods.plan(300, tunnel(7_360, turnout = distance))
            if (result.lengthM > 0) assertTrue("$distance", result.lengthM + clear <= distance)
            if (result.lengthM < result.wantM) assertEquals(VBCHoodReason.TURNOUT_THROAT, result.reason)
        }
        for ((distance, length) in listOf<Pair<Long, Long>>(30L to 0, 31L to 0, 32L to 12, 42L to 22)) {
            assertEquals(length, Hoods.plan(300, tunnel(3_000, turnout = distance)).lengthM)
        }
    }

    @Test
    fun turnoutReasonWinsOverPlatform() {
        val both = Hoods.plan(300, tunnel(7_360, turnout = 40, platform = 40))
        assertEquals(VBCHoodReason.TURNOUT_THROAT, both.reason)
        assertEquals(12, both.lengthM)
        val platform = Hoods.plan(300, tunnel(7_360, platform = 40))
        assertEquals(VBCHoodReason.PLATFORM_END, platform.reason)
        assertEquals(22, platform.lengthM)
    }

    /** The registry's lines, decision 1530's table and the outputs iOS's test holds for the Python audit are one. */
    @Test
    fun sixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        val results = Runner.runAll()
        assertEquals(16, results.size)
        for (result in results) assertEquals(result.id, result.expected, result.actual)
        assertTrue(Runner.allMatch)
        val answers = results.map { listOf(it.id, it.actual) }
        assertEquals(all("""(?m)^        "(C\d+)": "(.+)",$""", iosTests), answers)
        assertEquals(all("""(?m)^\| (C\d+) \| S\d+ \| `(.+?)` \|""", decision1530), answers)
        assertEquals("viaduct-barrier-catenary-v1", Map3DViaductBarrierCatenaryEngine.FORMULA_VERSION)
    }

    @Test
    fun engineIsDeterministic() {
        assertEquals(Runner.runAll(), Runner.runAll())
    }

    // endregion

    // region What iOS's cases do not reach

    @Test
    fun aNameTheRegistryDoesNotHaveIsNotMadeUp() {
        assertEquals(0, Registry.constant("maxStagger"))
        assertNull(Registry.scenario("S13"))
        val unknown = Runner.run(VBCStandardCase("C99", "S13", expected = "?"))
        assertEquals(VBCCaseResult("C99", "?", "unknownScenario(S13)"), unknown)
        assertFalse(unknown.matches)
        assertEquals("a length that is no rung", 0, Hoods.stepDown(33))
    }

    /** iOS's Int has 64 bits; 100 x 5,000² does not fit in 32, nor does 8 x 300,000,000. */
    @Test
    fun numbersPast32BitsAreIoss() {
        assertEquals(312_500_000, Masts.sagittaCm(5_000, 1))
        assertEquals(1, Masts.sagittaCm(55, 300_000_000))
        assertEquals("catenary(invalid,tracks=4294967297)", catenary(tracks = (1L shl 32) + 1).formatted)
    }

    /** Where Swift stops the app, this throws; the last number that Swift answers is answered. */
    @Test
    fun numbersPast64BitsAreRefused() {
        fun refused(question: () -> Unit) {
            assertThrows(ArithmeticException::class.java) { question() }
        }
        val most = Long.MAX_VALUE
        val least = Long.MIN_VALUE

        // The numerator: 100 x L, then x L.
        assertEquals(1_152_921_497_032_530_013, Masts.sagittaCm(303_700_049, 1))
        refused { Masts.sagittaCm(303_700_050, 1) }
        refused { Masts.sagittaCm(most / 100 + 1, 1) }
        refused { Masts.sagittaCm(1L shl 62, 1) }
        // The denominator 8 x R, then its sum with 100 x 55².
        val widest = (most - 302_500) / 8
        assertEquals(1, Masts.sagittaCm(55, widest))
        refused { Masts.sagittaCm(55, widest + 1) }
        refused { Masts.sagittaCm(0, most / 8 + 1) }
        // One over before the 1 is taken off: Swift stops there too.
        refused { Masts.sagittaCm(2, (1L shl 60) - 50) }
        assertEquals(0, Masts.sagittaCm(most, least))
        assertEquals(55, catenary(LineClass.HIGH_SPEED, radius = widest).spanM)
        refused { catenary(LineClass.HIGH_SPEED, radius = widest + 1) }

        val near = tunnel(0, turnout = most, platform = most)
        assertTrue(Hoods.turnoutClear(most - 20, near) && Hoods.platformClear(most - 10, near))
        refused { Hoods.turnoutClear(most - 19, near) }
        refused { Hoods.platformClear(most - 9, near) }
        assertTrue("nothing near is asked first", Hoods.turnoutClear(most, tunnel(0)) && Hoods.platformClear(most, tunnel(0)))

        assertEquals(listOf(0, most), Masts.positions(most, most, null))
        refused { Masts.positions(most, most - 1, null) }
    }

    // endregion

    // region Held to iOS's source

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String) = Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val specSwift = repository("Sources/GamePresentation/Map3DViaductBarrierCatenarySpec.swift")
    private val engineSwift = repository("Sources/GamePresentation/Map3DViaductBarrierCatenaryEngine.swift")
    private val iosTests = repository("Tests/GamePresentationTests/Map3DViaductBarrierCatenaryTests.swift")
    private val decision1530 = repository("docs/decisions/1530.md")

    private fun rawValue(value: Any): String = value.javaClass.getMethod("getRawValue").invoke(value) as String

    private fun typeHere(name: String): Class<*> = Class.forName("${javaClass.packageName}.$name")

    /** What a type holds, its fields in order. */
    private fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) }.onEach { it.isAccessible = true }

    @Test
    fun everyIosCaseIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTests).map { (name) -> name.replaceFirstChar { it.lowercase() } }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }
        assertEquals(18, ios.size)
        assertEquals(emptyList<String>(), ios - here.toSet())
    }

    /** A Kotlin value written as iOS writes it. */
    private fun swift(value: Any?): String = when (value) {
        null -> "nil"
        is Long, is Boolean -> "$value"
        is String -> "\"$value\""
        is Enum<*> -> ".${rawValue(value)}"
        else -> fields(value.javaClass).joinToString(", ", "${value.javaClass.simpleName}(", ")") { "${it.name}: ${swift(it.get(value))}" }
    }

    /** Each table of the registry, row by row and field by field, and no table on iOS that is not here. */
    @Test
    fun everyTableIsIoss() {
        val tables = mapOf(
            "constants" to Registry.constants, "lineClassRules" to Registry.lineClassRules, "barrierRules" to Registry.barrierRules,
            "barrierMatrix" to Registry.barrierMatrix, "hoodRows" to Registry.hoodRows, "hoodLadderM" to Registry.hoodLadderM,
            "spanLadderM" to Registry.spanLadderM, "scenarios" to Registry.scenarios, "standardCases" to Registry.standardCases,
        )
        for ((name, rows) in tables) {
            val ios = specSwift.substringAfter("static let $name: [").substringAfter("= [").substringBefore("]\n").trim().removeSuffix(",")
                .replace(Regex("""(?<=\d)_(?=\d)"""), "").replace(Regex("""\(\n\s*"""), "(").replace(Regex(""",\n\s*"""), ", ")
            assertEquals(name, ios.replace("), VBC", "),\nVBC"), rows.joinToString(", ") { swift(it) }.replace("), VBC", "),\nVBC"))
        }
        val single = mapOf(
            "decision" to "${Registry.DECISION}", "contractName" to swift(Registry.CONTRACT_NAME),
            "formulaVersion" to swift(Map3DViaductBarrierCatenaryEngine.FORMULA_VERSION),
        )
        val declared = all("""(?m)^    static let (\w+)(?:: \[\w+])? = (.+)$""", specSwift + engineSwift).associate { (name, value) -> name to value }
        assertEquals(tables.keys + single.keys, declared.keys)
        assertEquals(single, declared.filterKeys { it in single })
    }

    /** Decision 1530's table of constants has the same names, values, units and sources. */
    @Test
    fun theConstantsAreDecision1530s() {
        assertEquals(
            all("""(?m)^\| `(\w+)` \| (\d+) \| (\w+) \| (exactMath|contractRule|gameDefault) \|""", decision1530),
            Registry.constants.map { listOf(it.name, "${it.value}", it.unit, it.source.rawValue) },
        )
    }

    @Test
    fun everyEnumHasIossCasesInItsOrder() {
        val ios = all("""(?ms)^enum (\w+): String,[^{]*\{(.*?)^}""", specSwift + engineSwift)
            .associate { (name, body) -> name to all("""(?m)^    case (\w+)$""", body).map { (case) -> case } }
        assertEquals(9, ios.size)
        for ((name, cases) in ios) {
            val here = typeHere(name).enumConstants!!
            assertEquals(name, cases, here.map { rawValue(it) })
            assertEquals(name, cases.map { it.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").uppercase() }, here.map { (it as Enum<*>).name })
        }
    }

    @Test
    fun everyStructHasIossFieldsInItsOrder() {
        val ios = all("""(?ms)^struct (\w+):[^{]*\{(.*?)^}""", specSwift + engineSwift)
        assertEquals(14, ios.size)
        for ((name, body) in ios) {
            val types = mapOf("Int" to "long", "Int?" to "Long", "Bool" to "boolean", "[Int]" to "List")
            val stored = all("""(?m)^    let (\w+): (\S+)$""", body).map { (field, type) -> field to (types[type] ?: type.removeSuffix("?")) }
            assertEquals(name, stored, fields(typeHere(name)).map { it.name to it.type.simpleName })
        }
    }

    @Test
    fun everyFunctionOfIossIsHereByItsName() {
        val ios = all("""(?ms)^enum (\w+) \{(.*?)^}""", specSwift + engineSwift)
            .associate { (name, body) -> name to all("""(?m)^    static func (\w+)""", body).map { (function) -> function }.sorted() }
        assertEquals(6, ios.size)
        for ((name, functions) in ios) {
            val here = typeHere(name).declaredMethods.filter { Modifier.isPublic(it.modifiers) && '$' !in it.name && !it.name.startsWith("get") }
            assertEquals(name, functions, here.map { it.name }.sorted())
        }
    }

    /**
     * iOS's two files, without comments and white space, are the ones ported. Red:
     * port what changed there, run decision 2062's Swift program again for
     * [swiftAnswers], then put the new numbers here.
     */
    @Test
    fun iosFilesAreTheOnesPorted() {
        fun code(swift: String) = swift.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }
        assertEquals("the spec", "1a857009b387a9d7", fnv(code(specSwift)))
        assertEquals("the engine", "6b26bbfebcaed14a", fnv(code(engineSwift)))
    }

    @Test
    fun bothFilesArePlainKotlin() {
        for (name in listOf("Spec", "Engine")) {
            val code = StringsAndWiringTestSources.source("Map3DViaductBarrierCatenary$name.kt")
                .replace(Regex("""(?s)/\*.*?\*/"""), "").replace(Regex("//.*"), "")
            val imports = all("""(?m)^import (\S+)""", code).map { (import) -> import }
            assertEquals(name, emptyList<String>(), imports.filterNot { it.matches(Regex("""io\.github\.a91453\.railwaygame\.(VBC|Map3DViaduct).*""")) })
            assertFalse(name, Regex("""\b(android|androidx|java|javax)\.|\b(Int|Float|Double)\b""").containsMatchIn(code))
        }
    }

    // endregion

    // region The Swift engine's own answers

    /**
     * What the Swift engine answered: how many questions of each kind, asked from a
     * generator started at 2062, and the FNV-1a of the answers' lines. Worked out by
     * running the Swift files with the program in decision 2062 §4, not by this
     * code. The questions below are that program's, draw for draw.
     */
    private val swiftAnswers = listOf(
        Triple("barrier", 20_000, "84b2e2f0421e1468"),
        Triple("hood", 25_000, "baccd3a8527af32e"),
        Triple("catenary", 25_000, "addf557b0401d561"),
        Triple("steps", 20_000, "c281096eeae62342"),
        Triple("standard", 10_000, "26dccbeaad33f691"),
    )

    @Test
    fun answersAHundredThousandRandomQuestionsAsSwiftDoes() {
        val draw = Draw()
        val questions = mapOf<String, (Draw) -> String>(
            "barrier" to ::barrier, "hood" to ::hood, "catenary" to ::catenary, "steps" to ::steps, "standard" to ::standard,
        )
        val lines = swiftAnswers.map { (name, count, _) -> List(count) { questions.getValue(name)(draw) } }
        assertEquals(swiftAnswers, swiftAnswers.zip(lines) { (name, count, _), said -> Triple(name, count, fnv(said.joinToString("") { "$it\n" })) })

        // The questions reach every kind of answer, so equal ones mean something.
        val said = lines.flatten().flatMap { it.split(' ', '(', ')', ',', '=', '@', '/', '+') }.toSet()
        val possible = listOf(Barrier.entries, VBCHoodReason.entries, VBCMastKind.entries).flatten().map { rawValue(it) } +
            listOf("steelTruss", "airportCap", "fullTube", "matrix", "tracks", "R", "section", "neutral", "cap", "unknownScenario", "true", "false")
        assertEquals(emptyList<String>(), possible - said)
    }

    private class Draw {
        private var state = 2062uL

        fun below(n: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % n.toULong()).toLong()
        }

        fun <T> one(of: List<T>): T = of[below(of.size.toLong()).toInt()]
        fun flag() = below(2) == 0L

        /** One short, exact, or one over. */
        fun near(vararg of: Long): Long = one(of.toList()) + below(3) - 1
    }

    private val far = 5_000_000_000L

    private fun speed(draw: Draw) = draw.near(130, 200, 260, 260, 300, 300, 0, far, -far)

    /** Beside the shortest radius of each span of the ladder. */
    private fun radius(draw: Draw) = draw.near(0, 0, 261, 375, 511, 667, 1_042, 1_261, 100, 6_000, far, -far)

    private fun viaduct(draw: Draw): VBCViaductInput {
        val structure = draw.one(Deck.entries)
        val left = draw.one(Beside.entries)
        val right = if (draw.flag()) left else draw.one(Beside.entries)
        val cap = draw.near(0, 110, 240, 360, 820, far, -far)
        return VBCViaductInput(structure, left, right, if (draw.flag()) cap else null)
    }

    private fun tunnel(draw: Draw): VBCTunnelInput {
        val length = draw.near(300, 1_000, 5_000, 5_000, 0, far, -far)
        val bed = draw.one(VBCTrackBed.entries)
        val anywhere = draw.below(80)
        val throat = draw.near(20, 32, 42, 54, 0, far, -far, anywhere)
        val platform = draw.near(10, 22, 32, 44, 0, far, -far, anywhere)
        val hasThroat = draw.flag()
        val hasPlatform = draw.flag()
        return tunnel(length, bed, if (hasThroat) throat else null, if (hasPlatform) platform else null)
    }

    private fun neutral(draw: Draw, section: Long): Neutral? {
        val start = draw.near(0, 50, section / 2, section / 2, section, -50)
        val end = draw.near(start, start + 20, start + 20, section, 0)
        return if (draw.below(3) == 0L) null else Neutral(start, end)
    }

    private fun barrier(draw: Draw): String {
        val lineClass = draw.one(LineClass.entries)
        val speed = speed(draw)
        return Selector.select(lineClass, speed, viaduct(draw)).formatted
    }

    private fun hood(draw: Draw): String {
        val speed = speed(draw)
        return Hoods.plan(speed, tunnel(draw)).formatted
    }

    private fun catenary(draw: Draw): String {
        val lineClass = draw.one(LineClass.entries)
        val traction = if (draw.below(12) == 0L) VBCTraction.THIRD_RAIL else VBCTraction.OVERHEAD_CATENARY
        val tracks = draw.one(listOf<Long>(1, 1, 2, 2, 3, 4, 4, 0, 5, -far, far))
        val radius = radius(draw)
        val section = draw.near(0, 55, 100, 500, 500, 1_100)
        val r = catenary(lineClass, traction, tracks, radius, section, neutral(draw, section))
        return "${r.formatted} ${r.kind.rawValue} ${r.spanM} ${r.sagittaCm} ${r.mastPositionsM} ${r.posts} ${r.anchorsM} ${r.detail}"
    }

    /** The steps the planners are made of, also with what the planners refuse or never ask. */
    private fun steps(draw: Draw): String {
        val type = draw.one(Barrier.entries)
        val lineClass = draw.one(LineClass.entries)
        val matrix = Registry.matrixBarrier(lineClass, draw.one(Beside.entries)).rawValue
        val barrier = "${Selector.rank(type)} ${Selector.height(type)} ${Selector.stepDown(type)?.rawValue ?: "none"} $matrix"
        val length = draw.near(0, 12, 22, 34, far, -far)
        val portal = tunnel(draw)
        val hood = "${Hoods.stepDown(length)} ${Hoods.turnoutClear(length, portal)} ${Hoods.platformClear(length, portal)}"
        val radius = radius(draw)
        val chord = draw.near(25, 55, 0, 3_000_000, -40)
        val section = draw.near(0, 55, 100, 500, -20)
        val step = 1 + draw.below(60)
        val mast = "${Masts.ladder(lineClass)} ${Masts.span(lineClass, radius) ?: "none"} ${Masts.sagittaCm(chord, radius)}"
        return "$barrier $hood $mast ${Masts.positions(section, step, neutral(draw, section))}"
    }

    private fun standard(draw: Draw): String {
        val usual = draw.one(Registry.standardCases)
        val scenario = if (draw.below(4) == 0L) draw.one(Registry.scenarios.map { it.id } + listOf("S99", "")) else usual.scenario
        val changed = VBCStandardCase(
            usual.id, scenario, speed(draw), radius(draw), draw.near(20, 32, 42, 54), draw.near(0, 110, 240, 360, 820), usual.expected,
        )
        val (fast, bent, near, low) = List(4) { draw.below(4) == 0L }
        val result = Runner.run(
            changed.copy(
                speedOverrideKmh = if (fast) changed.speedOverrideKmh else usual.speedOverrideKmh,
                radiusOverrideM = if (bent) changed.radiusOverrideM else usual.radiusOverrideM,
                turnoutOverrideM = if (near) changed.turnoutOverrideM else usual.turnoutOverrideM,
                heightCapOverrideCm = if (low) changed.heightCapOverrideCm else usual.heightCapOverrideCm,
            ),
        )
        return "${result.id} ${result.actual} ${result.matches}"
    }

    private fun fnv(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        return digest.toString(16)
    }

    // endregion
}
