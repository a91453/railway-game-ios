package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatEngine as SeatEngine
import io.github.a91453.railwaygame.Map3DPassengerWindowSeatRegistry as SeatSpec
import io.github.a91453.railwaygame.Map3DScenicWindowCatalogEngine as Engine
import io.github.a91453.railwaygame.Map3DScenicWindowCatalogRegistry as Spec

/**
 * Decision 2085: Android verification and cross-platform drift lock for
 * [Map3DScenicWindowCatalogRegistry] and [Map3DScenicWindowCatalogEngine].
 *
 * Covers every rule and boundary of the iOS test suite, checks broken-registry
 * diagnostics, reads the two Swift files and `docs/decisions/2085.md` as text
 * to lock all 21 integer constants, 3 label-key constants, 10 enums, 6 structs,
 * 4 data tables (`constants`, `entries`, `scenarios`, `cases`) and 21 function
 * hashes, and checks 80,000 randomized + boundary answers against Swift 6.4.4's
 * ground truth.
 */
class Map3DScenicWindowCatalogTest {
    private fun numbered(prefix: String, count: Int) = (1..count).map { prefix + "$it".padStart(2, '0') }

    // Registry invariants

    @Test
    fun registryHoldsTogether() {
        assertEquals(emptyList<String>(), Spec.problems())
        assertEquals(21, Spec.CONSTANTS.size)
        assertEquals(24, Spec.ENTRIES.size)
        assertEquals(11, Engine.entries(Map3DScenicTrainRegion.KYUSHU).size)
        assertEquals(7, Engine.entries(Map3DScenicTrainRegion.TOKYO).size)
        assertEquals(6, Engine.entries(Map3DScenicTrainRegion.KEIHANSHIN).size)
        assertEquals(12, Spec.SCENARIOS.size)
        assertEquals(24, Spec.CASES.size)
        assertEquals(numbered("V", 24), Spec.CASES.map { it.id })
        assertEquals(numbered("S", 12), Spec.SCENARIOS.map { it.id })
        assertEquals(Map3DScenicTrainRegion.entries.toSet(), Spec.ENTRIES.map { it.region }.toSet())
        assertEquals(Map3DScenicSidePattern.entries.toSet(), Spec.ENTRIES.map { it.scenicSidePattern }.toSet())
        assertEquals(Map3DScenicFocus.entries.toSet(), Spec.ENTRIES.map { it.scenicFocus }.toSet())
        assertEquals(Map3DPassengerSeatLayout.entries.toSet(), Spec.ENTRIES.map { it.seatLayout }.toSet())
        assertEquals(Map3DScenicTrainRegion.entries.toSet(), Spec.SCENARIOS.map { it.region }.toSet())
        assertEquals(Map3DScenicCatalogCaseFocus.entries.toSet(), Spec.SCENARIOS.map { it.focus }.toSet())
        assertEquals(Spec.CASES.map { it.id }.toSet(), Spec.SCENARIOS.flatMap { it.caseIDs }.toSet())
    }

    @Test
    fun constantTableListsEveryValueWithProvenance() {
        val names = Spec.CONSTANTS.map { it.name }
        assertEquals(names.toSet().size, names.size)
        assertEquals(21, names.size)
        val exact = Spec.CONSTANTS
            .filter { it.provenance == Map3DScenicCatalogConstantProvenance.EXACT_MATH }
            .map { it.name }.toSet()
        assertEquals(setOf("scenarioCount", "workedCaseCount"), exact)
        val realFacts = Spec.CONSTANTS
            .filter { it.provenance == Map3DScenicCatalogConstantProvenance.REAL_RAILWAY_FACT }
            .map { it.name }.toSet()
        assertEquals(
            setOf(
                "catalogTrainCount", "kyushuTrainCount", "tokyoTrainCount", "keihanshinTrainCount",
                "minRealCarCount", "maxRealCarCount", "shinkansenCarWidthMm",
            ),
            realFacts,
        )
        assertEquals(Spec.CONSTANTS.size - exact.size - realFacts.size, Spec.pendingConstants.size)
        assertTrue(Spec.pendingConstants.all { it.provenance == Map3DScenicCatalogConstantProvenance.GAME_DEFAULT })
        assertEquals(SeatSpec.DEFAULT_CAR_WIDTH_MM, Spec.STANDARD_CAR_WIDTH_MM)
        assertTrue(Spec.SHINKANSEN_CAR_WIDTH_MM >= SeatSpec.WIDE_BODY_WIDTH_THRESHOLD_MM)
    }

    // Flagship Japanese railway facts

    @Test
    fun yufuinNoMoriJionFallsRightOutboundAndLeftInbound() {
        val out = Engine.recommend("kyushuYufuinNoMori", Map3DScenicTravelDirection.OUTBOUND, 0L)
        assertEquals(Map3DWindowSide.RIGHT, out.recommendedWindowSide)
        assertEquals(Map3DWindowSide.RIGHT, out.physicalCarSide)
        assertEquals("D", out.suggestedSeatColumn)
        assertEquals(Map3DScenicFocus.WATERFALL, out.scenicFocus)
        assertEquals(Map3DScenicRecommendationMatchStatus.MATCHED_RECOMMENDED_CAR, out.matchStatus)

        val back = Engine.recommend("kyushuYufuinNoMori", Map3DScenicTravelDirection.INBOUND, 4L)
        assertEquals(Map3DWindowSide.LEFT, back.recommendedWindowSide)
        assertEquals(Map3DWindowSide.RIGHT, back.physicalCarSide)
        assertEquals("D", back.suggestedSeatColumn)
        assertEquals(Map3DScenicRecommendationMatchStatus.MATCHED_RECOMMENDED_CAR, back.matchStatus)
    }

    @Test
    fun tokaidoShinkansenMountFujiAlwaysMapsToESeatInBothDirections() {
        val out = Engine.recommend("n700s", Map3DScenicTravelDirection.OUTBOUND, 6L)
        assertEquals(16L, out.realCarCount)
        assertEquals(Map3DWindowSide.RIGHT, out.recommendedWindowSide)
        assertEquals(Map3DWindowSide.RIGHT, out.physicalCarSide)
        assertEquals("E", out.suggestedSeatColumn)
        assertEquals(Map3DScenicFocus.MOUNT_FUJI, out.scenicFocus)
        assertEquals(Map3DScenicSeatBand.FUJI_SEAT_E, out.recommendedSeatBand)

        val back = Engine.recommend("n700s", Map3DScenicTravelDirection.INBOUND, 10L)
        assertEquals(Map3DWindowSide.LEFT, back.recommendedWindowSide)
        assertEquals(Map3DWindowSide.RIGHT, back.physicalCarSide)
        assertEquals("E", back.suggestedSeatColumn)
    }

    @Test
    fun asoboyPanoramaCarsAndTamatebakoSeaCounter() {
        val asoCar1 = Engine.recommend("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 0L)
        val asoCar3 = Engine.recommend("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 2L)
        val asoCar4 = Engine.recommend("kyushuAsoboy", Map3DScenicTravelDirection.INBOUND, 3L)
        assertTrue(asoCar1.isBothSidesPanoramic)
        assertTrue(asoCar1.isRecommendedCar)
        assertEquals(listOf(0L, 3L), asoCar1.recommendedCarIndices)
        assertFalse(asoCar3.isRecommendedCar)
        assertEquals(3L, asoCar3.nearestRecommendedCarIndex)
        assertTrue(asoCar4.isRecommendedCar)

        val tamaOut = Engine.recommend("kyushuTamatebako", Map3DScenicTravelDirection.OUTBOUND, 0L)
        val tamaIn = Engine.recommend("kyushuTamatebako", Map3DScenicTravelDirection.INBOUND, 1L)
        assertEquals(Map3DWindowSide.LEFT, tamaOut.recommendedWindowSide)
        assertEquals(Map3DWindowSide.RIGHT, tamaIn.recommendedWindowSide)
        assertEquals(Map3DWindowSide.LEFT, tamaOut.physicalCarSide)
        assertEquals(Map3DWindowSide.LEFT, tamaIn.physicalCarSide)
        assertEquals(Map3DScenicSeatBand.SEA_FACING_COUNTER, tamaOut.recommendedSeatBand)
        assertEquals(Map3DScenicFocus.OCEAN, tamaOut.scenicFocus)
    }

    @Test
    fun sonicKokuraAndMidoriHaikiJunctionReversalsPreservePhysicalSeaWall() {
        for (key in listOf("kyushu883", "kyushu885", "kyushu783")) {
            val outPre = Engine.recommend(key, Map3DScenicTravelDirection.OUTBOUND, 0L, isReversedAfterJunction = false)
            val outPost = Engine.recommend(key, Map3DScenicTravelDirection.OUTBOUND, 0L, isReversedAfterJunction = true)
            val inPre = Engine.recommend(key, Map3DScenicTravelDirection.INBOUND, 0L, isReversedAfterJunction = false)
            val inPost = Engine.recommend(key, Map3DScenicTravelDirection.INBOUND, 0L, isReversedAfterJunction = true)

            assertEquals(key, Map3DWindowSide.RIGHT, outPre.recommendedWindowSide)
            assertEquals(key, Map3DWindowSide.LEFT, outPost.recommendedWindowSide)
            assertEquals(key, Map3DWindowSide.RIGHT, inPre.recommendedWindowSide)
            assertEquals(key, Map3DWindowSide.LEFT, inPost.recommendedWindowSide)

            assertFalse(outPre.junctionReversalApplied)
            assertTrue(outPost.junctionReversalApplied)
            assertFalse(inPre.junctionReversalApplied)
            assertTrue(inPost.junctionReversalApplied)

            assertEquals(key, Map3DWindowSide.RIGHT, outPre.physicalCarSide)
            assertEquals(key, Map3DWindowSide.RIGHT, outPost.physicalCarSide)
            assertEquals(key, Map3DWindowSide.RIGHT, inPre.physicalCarSide)
            assertEquals(key, Map3DWindowSide.RIGHT, inPost.physicalCarSide)
            assertEquals(key, "D", outPre.suggestedSeatColumn)
            assertEquals(key, "D", outPost.suggestedSeatColumn)
        }
        assertEquals("kokura", Engine.lookup("kyushu883")?.junctionKey)
        assertEquals("kokura", Engine.lookup("kyushu885")?.junctionKey)
        assertEquals("haiki", Engine.lookup("kyushu783")?.junctionKey)
        assertEquals(8L, Engine.lookup("kyushu783")?.realCarCount)
    }

    @Test
    fun kansaiAndTokyoFlagshipsKuroshioThunderbirdNaritaGaraku() {
        val kuroshio = Engine.recommend("jrWest287Kuroshio", Map3DScenicTravelDirection.OUTBOUND, 0L)
        assertEquals(Map3DWindowSide.RIGHT, kuroshio.recommendedWindowSide)
        assertEquals(Map3DScenicFocus.OCEAN, kuroshio.scenicFocus)

        val thunderbirdOut = Engine.recommend("jrWest683Thunderbird", Map3DScenicTravelDirection.OUTBOUND, 0L)
        val thunderbirdIn = Engine.recommend("jrWest683Thunderbird", Map3DScenicTravelDirection.INBOUND, 8L)
        assertEquals(Map3DWindowSide.RIGHT, thunderbirdOut.recommendedWindowSide)
        assertEquals(Map3DWindowSide.LEFT, thunderbirdIn.recommendedWindowSide)
        assertEquals(Map3DScenicFocus.LAKE, thunderbirdOut.scenicFocus)

        val nex = Engine.recommend("jreastE259", Map3DScenicTravelDirection.OUTBOUND, 5L)
        assertEquals(Map3DWindowSide.LEFT, nex.recommendedWindowSide)
        assertEquals(Map3DScenicFocus.CITY_SKYLINE, nex.scenicFocus)

        val garaku = Engine.recommend("hankyu7000Garaku", Map3DScenicTravelDirection.OUTBOUND, 1L)
        assertTrue(garaku.isBothSidesPanoramic)
        assertEquals(Map3DScenicFocus.ANCIENT_GARDEN, garaku.scenicFocus)
        assertEquals(listOf(1L, 2L, 3L, 4L), garaku.recommendedCarIndices)
        assertTrue(garaku.isRecommendedCar)
    }

    // Clamping, fallback, Decision 2064 integration, and trilingual badges

    @Test
    fun nonReversingTrainsIgnoreReversalFlagAndClampOutOfRangeCars() {
        for (entry in Spec.ENTRIES) {
            if (entry.scenicSidePattern == Map3DScenicSidePattern.REVERSES_AT_JUNCTION) continue
            val noRev = Engine.recommend(entry.trainKey, Map3DScenicTravelDirection.OUTBOUND, 0L, false)
            val withRev = Engine.recommend(entry.trainKey, Map3DScenicTravelDirection.OUTBOUND, 0L, true)
            assertEquals(entry.trainKey, noRev, withRev)
            assertFalse(withRev.junctionReversalApplied)
        }
        val low = Engine.recommend("kyushuYufuinNoMori", Map3DScenicTravelDirection.OUTBOUND, -100L)
        assertTrue(low.wasCarIndexClamped)
        assertEquals(0L, low.clampedCarIndex)
        val high = Engine.recommend("kyushuYufuinNoMori", Map3DScenicTravelDirection.OUTBOUND, 999L)
        assertTrue(high.wasCarIndexClamped)
        assertEquals(4L, high.clampedCarIndex)

        assertEquals(0L, Engine.nearestRecommendedCar(1L, listOf(0L, 2L, 4L)))
        assertEquals(2L, Engine.nearestRecommendedCar(3L, listOf(0L, 2L, 4L)))
        assertEquals(3L, Engine.nearestRecommendedCar(4L, listOf(3L, 5L)))
        assertEquals(0L, Engine.nearestRecommendedCar(-3L, emptyList()))
    }

    @Test
    fun unknownTrainFallbackAndDecision2064Integration() {
        val fbOut = Engine.recommend("notInCatalog", Map3DScenicTravelDirection.OUTBOUND, 0L)
        assertEquals(Map3DScenicRecommendationMatchStatus.UNKNOWN_TRAIN_FALLBACK, fbOut.matchStatus)
        assertEquals(Map3DWindowSide.LEFT, fbOut.recommendedWindowSide)
        assertFalse(fbOut.wasCarIndexClamped)
        assertEquals(0L, fbOut.scenicPriorityScore)
        assertEquals(Spec.FALLBACK_LABEL_KEY, fbOut.labelKey)
        assertEquals(0L, Engine.combinedSeatBonusScore(fbOut, Map3DWindowSide.LEFT, 0L))
        assertEquals(Map3DScenicWindowHint.NONE, Engine.scenicHintBridge(fbOut.scenicFocus))

        val fujiRec = Engine.recommend("n700s", Map3DScenicTravelDirection.OUTBOUND, 6L)
        val profile = SeatEngine.layoutProfile(
            Map3DSeatLayoutInput(
                layout = Map3DPassengerSeatLayout.EXPRESS_RESERVED,
                carCount = fujiRec.realCarCount,
                carLengthMm = SeatSpec.HIGH_SPEED_CAR_LENGTH_MM,
                carWidthMm = Spec.SHINKANSEN_CAR_WIDTH_MM,
                carGapMm = SeatSpec.DEFAULT_CAR_GAP_MM,
                isReversed = false,
                seatsAlignedToTravel = true,
            ),
        )
        assertEquals(profile.rightColumnLabel, fujiRec.suggestedSeatColumn)
        assertEquals(600L, Engine.combinedSeatBonusScore(fujiRec, Map3DWindowSide.RIGHT, 6L))
        assertEquals(500L, Engine.combinedSeatBonusScore(fujiRec, Map3DWindowSide.RIGHT, 4L))
        assertEquals(100L, Engine.combinedSeatBonusScore(fujiRec, Map3DWindowSide.LEFT, 6L))
        assertEquals(0L, Engine.combinedSeatBonusScore(fujiRec, Map3DWindowSide.LEFT, 4L))

        val asoRec = Engine.recommend("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 0L)
        val primaryScore = Engine.combinedSeatBonusScore(asoRec, Map3DWindowSide.RIGHT, 0L)
        val oppositeScore = Engine.combinedSeatBonusScore(asoRec, Map3DWindowSide.LEFT, 0L)
        assertEquals(560L, primaryScore)
        assertEquals(540L, oppositeScore)
        assertTrue(primaryScore > oppositeScore)

        assertEquals(Map3DScenicWindowHint.OCEAN, Engine.scenicHintBridge(Map3DScenicFocus.OCEAN))
        assertEquals(Map3DScenicWindowHint.NONE, Engine.scenicHintBridge(Map3DScenicFocus.MOUNT_FUJI))
        assertEquals(Map3DScenicWindowHint.NONE, Engine.scenicHintBridge(Map3DScenicFocus.WATERFALL))
        assertEquals(Map3DScenicWindowHint.NONE, Engine.scenicHintBridge(Map3DScenicFocus.LAKE))
    }

    @Test
    fun trilingualBadgesAndRouteGroupQueries() {
        val fuji = Engine.recommend("n700s", Map3DScenicTravelDirection.OUTBOUND, 6L)
        assertEquals("東海道新幹線 N700S・第 7 節・右窗（E 席）・E 席富士山側・新富士〜三島絕景", Engine.trilingualBadge(fuji, Map3DSeatTextLocale.ZH_HANT))
        assertEquals("Tokaido Shinkansen N700S · Car 7 · Right Window (Seat E) · Seat E Mount Fuji Side · Shin-Fuji View", Engine.trilingualBadge(fuji, Map3DSeatTextLocale.EN))
        assertEquals("東海道新幹線 N700S・7号車・右窓（E席）・E席富士山側・新富士〜三島絶景", Engine.trilingualBadge(fuji, Map3DSeatTextLocale.JA))

        val aso = Engine.recommend("kyushuAsoboy", Map3DScenicTravelDirection.OUTBOUND, 0L)
        assertTrue(Engine.trilingualBadge(aso, Map3DSeatTextLocale.ZH_HANT).contains("雙側全景"))
        assertTrue(Engine.trilingualBadge(aso, Map3DSeatTextLocale.EN).contains("Panoramic Both Sides"))
        assertTrue(Engine.trilingualBadge(aso, Map3DSeatTextLocale.JA).contains("両側パノラマ"))

        val fallback = Engine.recommend("unknown", Map3DScenicTravelDirection.INBOUND, 0L)
        assertEquals("標準靠窗・右窗", Engine.trilingualBadge(fallback, Map3DSeatTextLocale.ZH_HANT))
        assertEquals("Standard Window · Right", Engine.trilingualBadge(fallback, Map3DSeatTextLocale.EN))
        assertEquals("標準窓側・右窓", Engine.trilingualBadge(fallback, Map3DSeatTextLocale.JA))

        assertEquals(listOf("n700s", "odakyuRomancecarGse"), Engine.entries(Map3DScenicFocus.MOUNT_FUJI).map { it.trainKey })
        assertEquals(listOf("jrWest683Thunderbird"), Engine.entries(Map3DScenicFocus.LAKE).map { it.trainKey })
        assertEquals(listOf("kyushuYufuinNoMori"), Engine.entries(Map3DScenicFocus.WATERFALL).map { it.trainKey })
        assertEquals(3, Engine.entries(Map3DScenicRouteGroup.KYUSHU_HOHI_MAIN).size)
    }

    // Broken-registry diagnostics & worked case lock against decision doc

    @Test
    fun brokenRegistryAndWorkedCasesMatchDecisionDoc() {
        assertEquals(emptyList<String>(), Engine.mismatches())
        assertEquals(Spec.CASES.map { it.expectedLine }, Engine.allLines())

        val duplicateEntries = Spec.ENTRIES.toMutableList().apply { this[1] = this[0] }
        assertTrue(Spec.problems(entries = duplicateEntries).any { it.contains("duplicate trainKey") })

        val badRouteRegion = Spec.ENTRIES.toMutableList().apply {
            this[0] = this[0].copy(routeGroup = Map3DScenicRouteGroup.TOKYO_TOKAIDO_SHINKANSEN)
        }
        assertTrue(Spec.problems(entries = badRouteRegion).any { it.contains("does not match region") })

        val missingJunction = Spec.ENTRIES.toMutableList().apply {
            val idx = indexOfFirst { it.trainKey == "kyushu883" }
            this[idx] = this[idx].copy(junctionKey = null)
        }
        assertTrue(Spec.problems(entries = missingJunction).any { it.contains("missing junctionKey") })

        val wrong = Spec.CASES[0].copy(expectedLine = "V01 wrong")
        assertEquals(listOf("V01 wrong / ${Spec.CASES[0].expectedLine}"), Engine.mismatches(listOf(wrong)))

        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/2085.md").readText()
        assertTrue(doc.startsWith("### 2085. "))
        var inside = false
        val docLines = mutableListOf<String>()
        for (line in doc.lines()) {
            if (line.startsWith("```")) {
                inside = !inside
                continue
            }
            if (inside && line.length > 4 && line.startsWith("V") && line.substring(3, 4) == " ") {
                docLines.add(line)
            }
        }
        assertEquals(Engine.allLines(), docLines)
        for (constant in Spec.pendingConstants) {
            assertTrue("decision doc missing `${constant.name}`", doc.contains("`${constant.name}`"))
        }
    }

    // Cross-platform Swift text & structure drift lock

    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val kotlinFiles = listOf("Map3DScenicWindowCatalogSpec.kt", "Map3DScenicWindowCatalogEngine.kt")
    private val spec = swift("Map3DScenicWindowCatalogSpec.swift")
    private val engine = swift("Map3DScenicWindowCatalogEngine.swift")

    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    @Test
    fun everySwiftConstantMatchesKotlin() {
        val swiftInts = Regex("""public static let (\w+) = ([\d_]+)\n""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toLong() }
        assertEquals(21, swiftInts.size)
        val kotlinInts = Spec::class.java.declaredFields.filter { it.type == Long::class.javaPrimitiveType }
            .associate { it.name to it.getLong(null) }
        assertEquals(swiftInts.mapKeys { kotlinName(it.key) }, kotlinInts)
        assertEquals(swiftInts, Spec.CONSTANTS.associate { it.name to it.value })

        val swiftStrings = Regex("""public static let (\w+) = "([^"]+)"\n""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(3, swiftStrings.size)
        val kotlinStrings = Spec::class.java.declaredFields
            .filter { it.type == String::class.java && Modifier.isStatic(it.modifiers) && Modifier.isFinal(it.modifiers) }
            .associate { it.name to (it.get(null) as String) }
        assertEquals(swiftStrings.mapKeys { kotlinName(it.key) }, kotlinStrings)
    }

    private fun swiftLiteral(value: Any?): String = when (value) {
        null -> "nil"
        is String -> "\"$value\""
        is Long, is ULong, is Boolean -> "$value"
        is List<*> -> value.joinToString(", ", "[", "]") { swiftLiteral(it) }
        is Enum<*> -> "." + value.javaClass.getMethod("getRawValue").invoke(value)
        is Map3DScenicWindowQuery -> swiftInit(value)
        else -> error("no Swift for $value")
    }

    private fun swiftInit(row: Any): String = row.javaClass.declaredFields
        .filter { !it.isSynthetic && !Modifier.isStatic(it.modifiers) }
        .joinToString(", ", ".init(", ")") { field ->
            field.isAccessible = true
            "${field.name}: ${swiftLiteral(field.get(row))}"
        }

    @Test
    fun everySwiftTableIsTheSameRowByRow() {
        val kotlin = mapOf(
            "constants" to Spec.CONSTANTS.map { swiftInit(it).replace("value: ${it.value}", "value: ${it.name}") },
            "entries" to Spec.ENTRIES.map(::swiftInit),
            "scenarios" to Spec.SCENARIOS.map(::swiftInit),
            "cases" to Spec.CASES.map(::swiftInit),
        )
        for ((name, rows) in kotlin) {
            val match = Regex("""static let $name: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)
            assertNotNull("table $name not found in Swift", match)
            val table = match!!.groupValues[1]
            val swiftRows = table.split(Regex("""(?m)^ {8}(?=\.init\()""")).drop(1).map { row ->
                row.trim().removeSuffix(",").replace(Regex("\\s+"), " ").replace("( ", "(").replace(" )", ")")
                    .replace("[ ", "[").replace(", ]", "]").replace(" ]", "]")
                    .replace(Regex("""(?<=[\s:,\[(-])(\d+)_(\d+)(?=[\s,)\]])"""), "$1$2")
            }
            assertEquals(name, swiftRows.joinToString("\n"), rows.joinToString("\n"))
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = listOf(
            Map3DScenicTrainRegion.entries,
            Map3DScenicRouteGroup.entries,
            Map3DScenicSidePattern.entries,
            Map3DScenicFocus.entries,
            Map3DScenicTravelDirection.entries,
            Map3DScenicSeatBand.entries,
            Map3DScenicRecommendationMatchStatus.entries,
            Map3DScenicCatalogConstantProvenance.entries,
            Map3DScenicCatalogConstantUnit.entries,
            Map3DScenicCatalogCaseFocus.entries,
        ).associate { entries -> entries.first().javaClass.simpleName to entries.map { swiftLiteral(it).drop(1) to it.name } }
        val declared = Regex("""public enum (\w+): String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec + "\n" + engine)
            .associate { found ->
                found.groupValues[1] to Regex("""(?m)^ *case (.+)$""").findAll(found.groupValues[2])
                    .map { it.groupValues[1].trim() }.map { it to kotlinName(it) }.toList()
            }
        assertEquals(10, declared.size)
        assertEquals(declared, kotlin)
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val declared = Regex("""public struct (\w+)[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
            .findAll(spec + "\n" + engine).associate { found ->
                found.groupValues[1] to Regex("""public (?:let|var) (\w+): (.+)""").findAll(found.groupValues[2])
                    .map { "${it.groupValues[1]}: ${it.groupValues[2].trim()}" }.toList()
            }
        val sources = kotlinFiles.joinToString("\n") { StringsAndWiringTestSources.source(it) }
        val kotlin = Regex("""data class (\w+)\(\n(.*?)\n\)""", RegexOption.DOT_MATCHES_ALL).findAll(sources).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ {4}val (\w+): (.+),$""").findAll(found.groupValues[2]).map {
                val type = it.groupValues[2]
                    .replace("ULong", "UInt64")
                    .replace("List<Long>", "[Int]")
                    .replace("Long", "Int")
                    .replace("Boolean", "Bool")
                    .replace(Regex("""List<(\w+)>"""), "[$1]")
                "${it.groupValues[1]}: $type"
            }.toList()
        }
        assertEquals(6, declared.size)
        assertEquals(declared, kotlin)
    }

    private val swiftFunctions: List<Pair<String, String>> = listOf(
        "focusBonusScore" to "6475efc8ffb9c1c5",
        "focusLabelKey" to "70f3da355c2ad42d",
        "seatBandLabelKey" to "503649899534dd7f",
        "sideLabelKey" to "2c21dbce89380690",
        "region" to "1389d1f9430d0aad",
        "pendingConstants" to "ca386a74070d9093",
        "problems" to "ba557339160d6ee0",
        "lookup" to "dce723421e04e930",
        "entries" to "49e47c392bee3c9c",
        "entries#2" to "c87fe51fdcdb4dcd",
        "entries#3" to "e3a40db5eb97e0f8",
        "nearestRecommendedCar" to "f3eb260b96bd5225",
        "recommend" to "300fe9fb32aa2068",
        "recommend#2" to "f60f274319285a90",
        "combinedSeatBonusScore" to "a036b4175be90e2c",
        "scenicHintBridge" to "2f47ff472de21903",
        "trilingualBadge" to "2745b21db5e3d2da",
        "line" to "7a747a23df33d525",
        "allLines" to "a307db15129c2958",
        "mismatches" to "8e4b89e4f7f4e487",
        "fnv1a64" to "c5e875960ff9d6d0",
    )

    @Test
    fun everySwiftFunctionIsTheOneThisWasPortedFrom() {
        val seen = mutableMapOf<String, Int>()
        val functions = Regex("""(?ms)^ {4}(?:public |private )?(?:static )?(?:func|var) (\w+)\b.*?\n {4}}$""")
            .findAll(spec + "\n" + engine).map { match ->
                val base = match.groupValues[1]
                val count = (seen[base] ?: 0) + 1
                seen[base] = count
                val key = if (count == 1) base else "$base#$count"
                key to Engine.fnv1a64(match.value.replace(Regex("\\s+"), "")).toString(16)
            }.toList()
        assertEquals(
            "iOS changed a rule: port it, then update this lock (decision 2085 §4)",
            swiftFunctions.joinToString("\n") { "${it.first} ${it.second}" },
            functions.joinToString("\n") { "${it.first} ${it.second}" },
        )
    }

    // 80,000 cross-platform Swift 6.4.4 ground-truth parity checks (20 batches x 1,000 per focus)

    private val swiftAnswers: Map<Map3DScenicCatalogCaseFocus, List<String>> = mapOf(
        Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP to listOf(
            "6be80def9de1666f", "fdeb537101f74caf", "1d3bbf46e14a2f51", "873656eb55f69258", "61a389a38cacfab4",
            "568f271d9686bdc2", "f68a9d8247f7363", "8a660e5717d8c934", "e8600553407769ff", "24d9b0447f37dce",
            "3d14d84612ed6eb2", "ddfc01c2f25e1f9b", "7c00f245db0abbb2", "81afcf81fc8b75ea", "8a0a433d2e2b4071",
            "2329d1dc147208e9", "4e2f1b12b831e736", "38004789e21422f1", "5a59bf6f4e196d20", "d053da25c11ceb42",
        ),
        Map3DScenicCatalogCaseFocus.DIRECTION_SIDE to listOf(
            "6b80d12ef2c07feb", "3f6edea8b4f306c7", "59a84fe8ea2ed7aa", "3b122952c866e81a", "92fc38302d8e4c57",
            "f9fb8dc66e0b7d10", "f407be9117b930b7", "379b2cd5e99983a1", "2f48f9fec431cc54", "9b31c2a32f2bac1",
            "259adf0d4c66a766", "389f1985e6ed9d07", "3dbe802675851b03", "87d36a289dfecd59", "ce6961e3f4c03edc",
            "dfde2848c525a826", "981baf1a1e39f8e6", "6375927e839581c9", "2cb189850386aec7", "3725ec47d2db9ca4",
        ),
        Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL to listOf(
            "1ad259f6ff6491ab", "96f1f1ba745589bd", "76e71a0919e6dbc9", "4a7fec35341919ab", "a217ea92d4285804",
            "b898dec6663d3ee4", "650717cc4bdfe70b", "db8e841d270c4ffa", "50b84859e044c683", "5a50a8056319eb0d",
            "26960f6cda5e252a", "faabe11babe05bee", "ae4d423df3d043bd", "e05e2bf1c0ccfce3", "fca7345f1694ee83",
            "ad6b6705232adee4", "b85bfbf12fa921c0", "a1fb3c5a07b5ddf0", "7297da238b1e11e9", "3d0f6aa772882867",
        ),
        Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION to listOf(
            "42410399881d6afd", "96479582e916d10f", "cf5b5d3153ec2370", "c78afcab2268ac19", "63a5bedca10aa2a3",
            "8e48a9da7dfd0526", "4952acd2061f140b", "fb9322cafe02329a", "ea5d6c3ccdf0540c", "6954450e92ca20f8",
            "789217ea24dca859", "b7be20addb6d91db", "42f267826980fbc0", "bfd1f5f3d896b42a", "925cad47e07e7dee",
            "3f863fb19c50ff8e", "eb692ddbf9417623", "7d3c3ac324eafa32", "38b41543bf613aca", "da477c686bf2ff2b",
        ),
    )

    private class LcgRandom(private var state: ULong) {
        fun bits(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun next(bound: Int): Int = ((bits() shr 33) % bound.toULong()).toInt()
        fun pick(values: List<Long>): Long = values[next(values.size)]
    }

    private val allKeys = Spec.ENTRIES.map { it.trainKey }
    private val unknownKeys = listOf("", "unknownTrain", "kyushuYufuin", "N700S", "jrWest287", "sonic999", "shinkansen0", "nonexistent_key")
    private val reversingKeys = Spec.ENTRIES.filter { it.scenicSidePattern == Map3DScenicSidePattern.REVERSES_AT_JUNCTION }.map { it.trainKey }
    private val panoramicKeys = Spec.ENTRIES.filter { it.scenicSidePattern == Map3DScenicSidePattern.BOTH_PANORAMIC }.map { it.trainKey }

    private fun questionLine(focus: Map3DScenicCatalogCaseFocus, index: Int, r: LcgRandom): String {
        val dir = if (r.next(2) == 0) Map3DScenicTravelDirection.OUTBOUND else Map3DScenicTravelDirection.INBOUND
        val rev = r.next(2) == 0
        val trainKey: String
        val carIndex: Long
        when (focus) {
            Map3DScenicCatalogCaseFocus.CATALOG_LOOKUP -> {
                trainKey = if (r.next(3) == 0) unknownKeys[r.next(unknownKeys.size)] else allKeys[r.next(allKeys.size)]
                carIndex = if (r.next(3) == 0) r.pick(listOf(-5L, -1L, 0L, 1L, 5L, 15L, 16L, 99L)) else r.next(20).toLong() - 2L
            }
            Map3DScenicCatalogCaseFocus.DIRECTION_SIDE -> {
                trainKey = allKeys[r.next(allKeys.size)]
                carIndex = r.next(16).toLong()
            }
            Map3DScenicCatalogCaseFocus.JUNCTION_REVERSAL -> {
                trainKey = if (r.next(2) == 0) reversingKeys[r.next(reversingKeys.size)] else allKeys[r.next(allKeys.size)]
                carIndex = if (r.next(3) == 0) r.pick(listOf(-2L, 0L, 3L, 4L, 5L, 7L, 12L)) else r.next(10).toLong()
            }
            Map3DScenicCatalogCaseFocus.CAR_RECOMMENDATION -> {
                trainKey = if (r.next(2) == 0) panoramicKeys[r.next(panoramicKeys.size)] else allKeys[r.next(allKeys.size)]
                carIndex = if (r.next(2) == 0) r.pick(listOf(-10L, -1L, 0L, 1L, 2L, 3L, 4L, 5L, 6L, 7L, 10L, 15L, 25L)) else r.next(18).toLong() - 1L
            }
        }
        val query = Map3DScenicWindowQuery(
            trainKey = trainKey,
            travelDirection = dir,
            carIndex = carIndex,
            isReversedAfterJunction = rev,
        )
        val baseLine = Engine.line(Map3DScenicCatalogCase("Q$index", "", focus, query, ""))
        val rec = Engine.recommend(query)
        val candSide = if (r.next(2) == 0) Map3DWindowSide.LEFT else Map3DWindowSide.RIGHT
        val candCar = r.pick(listOf(-1L, 0L, 1L, 3L, 5L, 6L, 10L, 16L))
        val bonus = Engine.combinedSeatBonusScore(rec, candSide, candCar)
        val hint = Engine.scenicHintBridge(rec.scenicFocus).rawValue
        val locale = Map3DSeatTextLocale.entries[r.next(3)]
        val badgeHash = Engine.fnv1a64(Engine.trilingualBadge(rec, locale)).toString(16)
        return "$baseLine bonus=$bonus hint=$hint keys=${rec.focusLabelKey},${rec.sideLabelKey},${rec.seatBandLabelKey} badge=$badgeHash"
    }

    @Test
    fun answersEightyThousandRandomQuestionsAsSwiftDoes() {
        for (focus in Map3DScenicCatalogCaseFocus.entries) {
            val expectedBatches = swiftAnswers.getValue(focus)
            val random = LcgRandom(2085uL)
            for (batch in expectedBatches.indices) {
                val lines = buildString(260_000) {
                    repeat(1_000) { index ->
                        append(questionLine(focus, index, random)).append('\n')
                    }
                }
                assertEquals("${focus.rawValue} batch $batch", expectedBatches[batch], Engine.fnv1a64(lines).toString(16))
            }
        }
    }

    @Test
    fun bothFilesUsePureStdlibAndPureIntegerCore() {
        for (name in kotlinFiles) {
            val raw = StringsAndWiringTestSources.source(name)
            val stripped = raw.replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("\"[^\"]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(stripped).map { it.groupValues[1] }.toList()
            val allowed = listOf(
                "kotlin.math.",
                "io.github.a91453.railwaygame.Map3DPassengerWindowSeat",
                "io.github.a91453.railwaygame.Map3DScenicWindowCatalog",
            )
            assertTrue("$name imports $imports", imports.all { imp -> allowed.any(imp::startsWith) })
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(stripped))
            assertFalse(
                "$name must contain no floating point",
                Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|\d[fF]\b""").containsMatchIn(stripped),
            )
        }
    }
}
