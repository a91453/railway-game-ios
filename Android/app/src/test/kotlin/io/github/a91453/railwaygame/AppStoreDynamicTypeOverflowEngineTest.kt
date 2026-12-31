package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.AppStoreDynamicTypeOverflowEngine as Engine
import io.github.a91453.railwaygame.AppStoreDynamicTypeOverflowRegistry as Registry

/**
 * Decision 2104: Android 1:1 parity tests for [AppStoreDynamicTypeOverflowRegistry]
 * and [AppStoreDynamicTypeOverflowEngine] (ported from iOS Decision 1561,
 * `Tests/GamePresentationTests/AppStoreDynamicTypeOverflowTests.swift`), plus
 * cross-platform zero-drift checks reading the Swift Spec, Engine, and Decision 1561
 * directly.
 */
class AppStoreDynamicTypeOverflowEngineTest {

    private fun layout(
        componentID: String,
        text: String,
        viewportPt: Long,
        size: DynamicTypeOverflowSize,
        maxLines: Long? = null,
    ): DynamicTypeOverflowResult {
        val outcome = Engine.layout(
            componentID = componentID,
            text = text,
            viewportPt = viewportPt,
            size = size,
            maxLines = maxLines ?: Engine.maxLines(componentID),
        )
        assertTrue("expected success for $componentID / $text, got $outcome", outcome is DynamicTypeOverflowLayoutOutcome.Success)
        return (outcome as DynamicTypeOverflowLayoutOutcome.Success).value
    }

    private fun swiftText(relativePath: String): String =
        StringsAndWiringTestSources.repositoryFile(relativePath).readText()

    private fun swiftUnescape(raw: String): String =
        raw.replace("\\\"", "\"").replace("\\\\", "\\")

    private fun stripSwiftCommentsAndSpace(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        while (i < source.length) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append(c)
                    i += 1
                    while (i < source.length) {
                        val ch = source[i]
                        out.append(ch)
                        if (ch == '\\' && i + 1 < source.length) {
                            out.append(source[i + 1])
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '/' -> {
                    i += 2
                    while (i < source.length && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < source.length && depth > 0) {
                        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < source.length && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            i += 1
                        }
                    }
                }
                c.isWhitespace() -> i += 1
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    private fun fnv1a64HexLower(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor (byte.toInt() and 0xFF).toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).lowercase().padStart(16, '0')
    }

    // MARK: - Registry (ported 1:1 from AppStoreDynamicTypeOverflowTests.swift)

    @Test
    fun testRegistryHasNoIssues() {
        assertEquals(emptyList<String>(), Engine.registryIssues())
    }

    @Test
    fun testTwelveDynamicTypeSizesStrictlyIncreaseFromExtraSmallToAccessibility5() {
        val sizes = DynamicTypeOverflowSize.entries
        assertEquals(12, sizes.size)
        assertEquals(DynamicTypeOverflowSize.EXTRA_SMALL, sizes.first())
        assertEquals(DynamicTypeOverflowSize.ACCESSIBILITY_5, sizes.last())
        val scales = sizes.map { it.scalePermille }
        assertEquals(
            listOf(820L, 880L, 940L, 1_000L, 1_120L, 1_240L, 1_350L, 1_650L, 1_940L, 2_350L, 2_760L, 3_100L),
            scales,
        )
        for ((smaller, larger) in sizes.zipWithNext()) {
            assertTrue("$smaller -> $larger", smaller.scalePermille < larger.scalePermille)
            val small = Engine.fontMilliPt(17L, smaller)
            val large = Engine.fontMilliPt(17L, larger)
            assertTrue(small < large)
            assertTrue(Engine.lineHeightMilliPt(small) < Engine.lineHeightMilliPt(large))
        }
        assertEquals(17_000L, Engine.fontMilliPt(17L, DynamicTypeOverflowSize.LARGE))
        assertEquals(20_400L, Engine.lineHeightMilliPt(17_000L))
        assertEquals(DynamicTypeOverflowProvenance.PUBLIC_STANDARD, Registry.constant("dynamicType.large")?.provenance)
        for (size in sizes) {
            if (size != DynamicTypeOverflowSize.LARGE) {
                assertEquals(size.rawValue, DynamicTypeOverflowProvenance.GAME_DEFAULT, Registry.constant(size.constantKey)?.provenance)
            }
        }
    }

    @Test
    fun testFourViewportsAndThreeLineBudgets() {
        assertEquals(listOf(375L, 393L, 744L, 320L), DynamicTypeOverflowViewport.entries.map { it.widthPt })
        assertEquals(1L, DynamicTypeOverflowContainerKind.HUD_BUTTON_LABEL.maxLines)
        assertEquals(2L, DynamicTypeOverflowContainerKind.TRAIN_SERVICE_ROW.maxLines)
        assertEquals(3L, DynamicTypeOverflowContainerKind.ACQUISITION_CARD.maxLines)
    }

    @Test
    fun testHighRiskComponentsAreAllRegistered() {
        for (id in listOf(
            "buildToolbarCapsule",
            "routePurchaseCardTitle",
            "stationBilingualTitleRow",
            "trainServiceRow",
            "settingsToggleRow",
            "fareAmountColumn",
        )) {
            assertNotNull(id, Registry.component(id))
        }
        assertEquals(10, Registry.terms.size)
    }

    @Test
    fun testPendingAssumptionsListEveryGameDefaultAndGeometry() {
        val keys = Registry.pendingAssumptions.map { it.key }
        val gameDefaults = Registry.constants
            .filter { it.provenance == DynamicTypeOverflowProvenance.GAME_DEFAULT }
            .map { it.key }
        assertEquals(gameDefaults + Registry.components.map { it.geometryKey }, keys)
        assertTrue(keys.contains("dynamicType.accessibility5"))
        assertTrue(keys.contains("viewport.splitThird320"))
        assertTrue(keys.contains("container.acquisitionCard.maxLines"))
        assertFalse(keys.contains("dynamicType.large"))
        assertFalse(keys.any { it.startsWith("math.") })
    }

    // MARK: - Glyph widths and line breaking

    @Test
    fun testGlyphClasses() {
        val expected = listOf(
            '漢'.code to 1_000L, 'カ'.code to 1_000L, 'ー'.code to 1_000L, '、'.code to 1_000L, '가'.code to 1_000L,
            'i'.code to 300L, 'l'.code to 300L, 'I'.code to 300L, '1'.code to 300L, ','.code to 300L,
            'm'.code to 900L, 'W'.code to 900L, 'A'.code to 680L, '5'.code to 600L, 'a'.code to 560L,
            '&'.code to 600L, '-'.code to 600L, ' '.code to 300L,
        )
        for ((scalar, width) in expected) {
            assertEquals(scalar.toChar().toString(), width, Engine.glyphEmMillipoints(scalar))
        }
    }

    @Test
    fun testCJKBreaksAtTheExactWidth() {
        assertEquals(4_000L, Engine.naturalWidthEm("四個漢字"))
        assertEquals(
            DynamicTypeOverflowWrap(lines = 1L, splitUnbreakable = false),
            Engine.wrapLineCount(text = "四個漢字", fontMilliPt = 1_000L, availableMilliPt = 4_000L),
        )
        assertEquals(
            DynamicTypeOverflowWrap(lines = 2L, splitUnbreakable = false),
            Engine.wrapLineCount(text = "四個漢字", fontMilliPt = 1_000L, availableMilliPt = 3_999L),
        )
        assertEquals(3L, Engine.wrapLineCount(text = "五個漢字字", fontMilliPt = 1_000L, availableMilliPt = 2_000L).lines)
    }

    @Test
    fun testLatinBreaksOnlyAtSpaces() {
        assertEquals(2_540L, Engine.naturalWidthEm("ab cd"))
        assertEquals("leading and trailing spaces take no room", 2_540L, Engine.naturalWidthEm("  ab cd  "))
        assertEquals(1L, Engine.wrapLineCount(text = "ab cd", fontMilliPt = 1_000L, availableMilliPt = 2_540L).lines)
        assertEquals(
            DynamicTypeOverflowWrap(lines = 2L, splitUnbreakable = false),
            Engine.wrapLineCount(text = "ab cd", fontMilliPt = 1_000L, availableMilliPt = 2_539L),
        )
        assertEquals(
            DynamicTypeOverflowWrap(lines = 2L, splitUnbreakable = true),
            Engine.wrapLineCount(text = "abcdef", fontMilliPt = 1_000L, availableMilliPt = 2_000L),
        )
    }

    @Test
    fun testKinsokuMarksStayWithTheGlyphBefore() {
        assertEquals(
            DynamicTypeOverflowWrap(lines = 3L, splitUnbreakable = false),
            Engine.wrapLineCount(text = "東京、大阪", fontMilliPt = 1_000L, availableMilliPt = 2_000L),
        )
        assertEquals(
            DynamicTypeOverflowWrap(lines = 4L, splitUnbreakable = true),
            Engine.wrapLineCount(text = "ラーメン", fontMilliPt = 1_000L, availableMilliPt = 1_000L),
        )
    }

    @Test
    fun testMixedCJKAndLatinMayBreakBetweenScripts() {
        assertEquals(1L, Engine.wrapLineCount(text = "08:12 往", fontMilliPt = 1_000L, availableMilliPt = 3_700L).lines)
        assertEquals(2L, Engine.wrapLineCount(text = "08:12 往", fontMilliPt = 1_000L, availableMilliPt = 3_699L).lines)
        assertEquals(2L, Engine.wrapLineCount(text = "Line線", fontMilliPt = 1_000L, availableMilliPt = 2_100L).lines)
    }

    // MARK: - Geometry and stacking

    @Test
    fun testVerticalStackGivesTheTextTheWholeRow() {
        val station = Registry.component("stationBilingualTitleRow")!!
        assertEquals(227_000L, Engine.availableMilliPt(station, viewportPt = 375L, scalePermille = 1_000L, stacked = false))
        assertEquals(335_000L, Engine.availableMilliPt(station, viewportPt = 375L, scalePermille = 1_000L, stacked = true))
        assertEquals(33_800L, Engine.availableMilliPt(station, viewportPt = 375L, scalePermille = 3_100L, stacked = false))
        assertEquals(0L, Engine.availableMilliPt(station, viewportPt = 30L, scalePermille = 1_000L, stacked = true))
        val toolbar = Registry.component("buildToolbarCapsule")!!
        assertEquals(58_000L, Engine.availableMilliPt(toolbar, viewportPt = 320L, scalePermille = 1_000L, stacked = false))
    }

    @Test
    fun testStackableRowsStackFromAccessibility2() {
        val threshold = Registry.value("layout.forceStackFromPermille")
        assertEquals(DynamicTypeOverflowSize.ACCESSIBILITY_2.scalePermille, threshold)
        for (size in DynamicTypeOverflowSize.entries) {
            val result = layout("buildToolbarCapsule", "建造", 744L, size)
            val expected = if (size.scalePermille >= threshold) {
                DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK
            } else {
                DynamicTypeOverflowDisposition.FITS_SINGLE_LINE
            }
            assertEquals(size.rawValue, expected, result.disposition)
        }
    }

    @Test
    fun testNonStackableCardWrapsThenViolates() {
        val card = layout("routePurchaseCardTitle", "Buy the Tamsui Line", 320L, DynamicTypeOverflowSize.ACCESSIBILITY_5)
        assertEquals(DynamicTypeOverflowDisposition.WRAP_WITHIN_BUDGET, card.disposition)
        assertEquals(3L, card.lines)
        val long = layout("routePurchaseCardTitle", "Buy the Tamsui-Xinyi Line", 375L, DynamicTypeOverflowSize.ACCESSIBILITY_5)
        assertEquals(DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION, long.disposition)
    }

    @Test
    fun testTextWidthNeverShrinksAsTheSizeGrows() {
        for (term in Registry.terms) {
            for (language in DynamicTypeOverflowLanguage.entries) {
                var previous = 0L
                for (size in DynamicTypeOverflowSize.entries) {
                    val result = layout(term.componentID, term.text(language), 320L, size)
                    assertTrue("${term.id} $language $size", result.textMilliPt > previous)
                    previous = result.textMilliPt
                }
            }
        }
    }

    @Test
    fun testInvalidInputIsRejected() {
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.NON_POSITIVE_VIEWPORT_WIDTH),
            Engine.layout("routePurchaseCardTitle", "購買", 0L, DynamicTypeOverflowSize.LARGE, 3L),
        )
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.NON_POSITIVE_VIEWPORT_WIDTH),
            Engine.layout("routePurchaseCardTitle", "購買", -320L, DynamicTypeOverflowSize.LARGE, 3L),
        )
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.INVALID_MAX_LINES),
            Engine.layout("routePurchaseCardTitle", "購買", 320L, DynamicTypeOverflowSize.LARGE, 0L),
        )
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.INVALID_MAX_LINES),
            Engine.layout("routePurchaseCardTitle", "購買", 320L, DynamicTypeOverflowSize.LARGE, -1L),
        )
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.EMPTY_TEXT),
            Engine.layout("routePurchaseCardTitle", "", 320L, DynamicTypeOverflowSize.LARGE, 3L),
        )
        assertEquals(
            DynamicTypeOverflowLayoutOutcome.Failure(DynamicTypeOverflowError.UNKNOWN_COMPONENT),
            Engine.layout("noSuchControl", "購買", 320L, DynamicTypeOverflowSize.LARGE, 3L),
        )
        val unknownTerm = DynamicTypeOverflowAuditCase(
            id = "x",
            title = "x",
            input = DynamicTypeOverflowCaseInput.Term(
                id = "T99",
                language = DynamicTypeOverflowLanguage.EN,
                viewport = DynamicTypeOverflowViewport.IPHONE_SE_375,
                size = DynamicTypeOverflowSize.LARGE,
            ),
            expected = "",
        )
        assertEquals("rejected;unknownTerm", Engine.evaluate(unknownTerm))

        // Zero available width produces overflow truncation with lines=0 and risk capped at 9999.
        val zeroRoom = layout("routePurchaseCardTitle", "購買", 30L, DynamicTypeOverflowSize.LARGE, 3L)
        assertEquals(DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION, zeroRoom.disposition)
        assertEquals(0L, zeroRoom.lines)
        assertEquals(0L, zeroRoom.availableMilliPt)
        assertEquals(9_999L, zeroRoom.riskPermille)

        // Supplementary Unicode scalar (surrogate pair in UTF-16) counts as one scalar of width.other.
        val trainEmoji = "\uD83D\uDE86" // U+1F686
        assertEquals(600L, Engine.naturalWidthEm(trainEmoji))
    }

    // MARK: - Scenarios and cases

    @Test
    fun testTwelveScenariosMatchTheirExpectedDispositions() {
        assertEquals(12, Registry.standardScenarios.size)
        for (scenario in Registry.standardScenarios) {
            assertEquals(scenario.id, Engine.expectedDispositions(scenario), Engine.dispositions(scenario))
        }
        val seen = Registry.standardScenarios.flatMap { Engine.expectedDispositions(it).values }.toSet()
        assertEquals("the scenarios reach every disposition", DynamicTypeOverflowDisposition.entries.toSet(), seen)
    }

    @Test
    fun testKeyScenarios() {
        fun scenario(id: String): DynamicTypeOverflowScenario =
            Registry.standardScenarios.first { it.id == id }

        assertEquals(
            mapOf(
                DynamicTypeOverflowLanguage.ZH_HANT to DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
                DynamicTypeOverflowLanguage.JA to DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
                DynamicTypeOverflowLanguage.EN to DynamicTypeOverflowDisposition.FITS_SINGLE_LINE,
            ),
            Engine.dispositions(scenario("S01-se-large-toolbar")),
        )
        assertEquals(
            DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK,
            Engine.dispositions(scenario("S02-ja-kansai-airport-ax3"))[DynamicTypeOverflowLanguage.JA],
        )
        val purchasing = Engine.dispositions(scenario("S03-split320-purchasing-building"))
        assertEquals(DynamicTypeOverflowDisposition.SWITCH_TO_VERTICAL_STACK, purchasing[DynamicTypeOverflowLanguage.EN])
        assertEquals(DynamicTypeOverflowDisposition.FITS_SINGLE_LINE, purchasing[DynamicTypeOverflowLanguage.ZH_HANT])
        assertEquals(
            DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION,
            Engine.dispositions(scenario("S06-settings-long-en-ax5"))[DynamicTypeOverflowLanguage.EN],
        )
        assertEquals(
            DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION,
            Engine.dispositions(scenario("S10-card-unbreakable-ax5"))[DynamicTypeOverflowLanguage.EN],
        )
    }

    @Test
    fun testSixteenStandardAuditCasesMatch() {
        val outcomes = Engine.auditStandardCases()
        assertEquals(16, outcomes.size)
        assertEquals(16, outcomes.map { it.id }.toSet().size)
        for (outcome in outcomes) {
            assertTrue("${outcome.id}: got ${outcome.actual}, expected ${outcome.expected}", outcome.passed)
        }
        assertEquals(Registry.standardAuditCases.map { it.id }, outcomes.map { it.id })
    }

    @Test
    fun testAuditCaseBoundaries() {
        fun expected(id: String): String = Registry.standardAuditCases.first { it.id == id }.expected

        assertEquals("fitsSingleLine;lines=1;text=272000;avail=272000;height=36400;risk=334", expected("C14-cjk-exact-fit"))
        assertTrue(expected("C15-cjk-one-over").startsWith("wrapWithinBudget;lines=2;text=289000;avail=272000;"))
        assertEquals("rejected;nonPositiveViewportWidth", expected("C11-zero-width-viewport"))
        assertEquals("rejected;invalidMaxLines", expected("C12-negative-max-lines"))
        assertEquals("rejected;emptyText", expected("C13-blank-text"))
        assertTrue(expected("C05-split320-purchasing-building-ax5").startsWith("overflowTruncationViolation;"))
        for (id in listOf("C06-split320-service-ax5-zh", "C07-split320-service-ax5-ja", "C08-split320-service-ax5-en")) {
            assertTrue(id, expected(id).startsWith("switchToVerticalStack;lines=2;"))
        }
    }

    // MARK: - Trilingual matrix

    @Test
    fun testTrilingualMatrixHasNoViolationAndMatchesTheDigest() {
        val lines = Engine.matrixLines()
        assertEquals(10 * 4 * 12 * 3, lines.size)
        assertEquals(emptyList<String>(), Engine.trilingualViolations())
        assertEquals(Registry.MATRIX_DIGEST, Engine.digest(lines))
        assertEquals(0xCBF2_9CE4_8422_2325uL, Engine.digest(emptyList()))
    }

    @Test
    fun testWidestLanguageStaysWithinItsBudgetEverywhere() {
        for (term in Registry.terms) {
            val budget = Engine.maxLines(term.componentID)
            for (viewport in DynamicTypeOverflowViewport.entries) {
                for (size in DynamicTypeOverflowSize.entries) {
                    val results = DynamicTypeOverflowLanguage.entries.map { language ->
                        layout(term.componentID, term.text(language), viewport.widthPt, size)
                    }
                    val widest = results.maxBy { it.textMilliPt }
                    assertTrue("${term.id} $viewport $size", widest.disposition != DynamicTypeOverflowDisposition.OVERFLOW_TRUNCATION_VIOLATION)
                    assertTrue("${term.id} $viewport $size", widest.lines <= budget)
                    assertTrue("${term.id} $viewport $size", widest.availableMilliPt > 0L)
                }
            }
        }
    }

    @Test
    fun testExpansionRows() {
        val rows = Engine.expansionRows()
        assertEquals(Registry.terms.size, rows.size)
        assertEquals("T02-toolbar-timetable|zh=33000|ja=33000|en=54780|jaPermille=1000|enPermille=1660|widest=en", rows[1])
        assertTrue("the Japanese service row is the widest", rows[6].endsWith("|widest=ja"))
    }

    // MARK: - Decision and value semantics

    @Test
    fun testDecisionRecordsTheCasesScenariosAndDigest() {
        val doc = swiftText("docs/decisions/1561.md")
        assertTrue(doc.startsWith("### 1561. "))
        assertTrue(doc.contains("`0x${Engine.hex16Upper(Registry.MATRIX_DIGEST)}`"))
        for (auditCase in Registry.standardAuditCases) {
            assertTrue(auditCase.id, doc.contains("`${auditCase.expected}`"))
        }
        for (scenario in Registry.standardScenarios) {
            assertTrue(scenario.id, doc.contains("`${scenario.id}`"))
        }
        for (row in Engine.expansionRows()) {
            val id = row.substringBefore("|")
            assertTrue(id, doc.contains("`$id`"))
        }
    }

    @Test
    fun testValueEqualityHashableAndDeterminism() {
        val cases = Registry.standardAuditCases
        assertEquals(cases.size, cases.toSet().size)
        assertEquals(Registry.standardScenarios.size, Registry.standardScenarios.toSet().size)
        assertEquals(Registry.components.size, Registry.components.toSet().size)
        val first = layout("trainServiceRow", "08:12 Local to Keelung", 320L, DynamicTypeOverflowSize.ACCESSIBILITY_5)
        val second = layout("trainServiceRow", "08:12 Local to Keelung", 320L, DynamicTypeOverflowSize.ACCESSIBILITY_5)
        assertEquals(first, second)
        assertEquals(first.hashCode(), second.hashCode())
        assertEquals(Engine.matrixLines(), Engine.matrixLines())
    }

    // MARK: - Cross-platform zero-drift checks against original Swift source files

    @Test
    fun swiftSpecConstantsTablesEnumsAndDigestMatchKotlinByteForByte() {
        val specSource = swiftText("Sources/GamePresentation/AppStoreDynamicTypeOverflowSpec.swift")
        val engineSource = swiftText("Sources/GamePresentation/AppStoreDynamicTypeOverflowEngine.swift")
        val str = "\"((?:[^\"\\\\]|\\\\.)*)\""

        // 1. Constants (all 34 entries: key, value, provenance, note)
        val constantRegex = Regex(
            """DynamicTypeOverflowConstant\(key: $str, value: (-?\d+), provenance: \.(\w+), note: $str\)""",
        )
        val swiftConstants = constantRegex.findAll(specSource).map { m ->
            DynamicTypeOverflowConstant(
                key = swiftUnescape(m.groupValues[1]),
                value = m.groupValues[2].toLong(),
                provenance = DynamicTypeOverflowProvenance.fromRaw(m.groupValues[3])!!,
                note = swiftUnescape(m.groupValues[4]),
            )
        }.toList()
        assertEquals(34, swiftConstants.size)
        assertEquals(swiftConstants, Registry.constants)

        // 2. Scalar tables & CJK ranges
        fun swiftScalarString(name: String): String {
            val m = Regex("""public static let $name = $str""").find(specSource)!!
            return swiftUnescape(m.groupValues[1])
        }
        assertEquals(swiftScalarString("noBreakBeforeScalars"), Registry.NO_BREAK_BEFORE_SCALARS)
        assertEquals(swiftScalarString("latinNarrowScalars"), Registry.LATIN_NARROW_SCALARS)
        assertEquals(swiftScalarString("latinWideScalars"), Registry.LATIN_WIDE_SCALARS)

        val rangesBlock = Regex("""public static let cjkScalarRanges: \[ClosedRange<UInt32>] = \[([^\]]*)]""")
            .find(specSource)!!.groupValues[1]
        val swiftRanges = Regex("""0x([0-9A-Fa-f_]+)\.\.\.0x([0-9A-Fa-f_]+)""").findAll(rangesBlock).map { m ->
            m.groupValues[1].replace("_", "").toInt(16)..m.groupValues[2].replace("_", "").toInt(16)
        }.toList()
        assertEquals(10, swiftRanges.size)
        assertEquals(swiftRanges, Registry.cjkScalarRanges)

        // 3. Components (all 6 entries)
        val componentRegex = Regex(
            """DynamicTypeOverflowComponent\(id: $str, title: $str, kind: \.(\w+), widthPermille: (-?\d+), horizontalInsetPt: (-?\d+), itemsPerRow: (-?\d+), itemGapPt: (-?\d+), itemPaddingPt: (-?\d+), leadingAccessoryPt: (-?\d+), trailingAccessoryPt: (-?\d+), accessoryScales: (true|false), basePt: (-?\d+), stackable: (true|false)\)""",
        )
        val swiftComponents = componentRegex.findAll(specSource).map { m ->
            DynamicTypeOverflowComponent(
                id = swiftUnescape(m.groupValues[1]),
                title = swiftUnescape(m.groupValues[2]),
                kind = DynamicTypeOverflowContainerKind.fromRaw(m.groupValues[3])!!,
                widthPermille = m.groupValues[4].toLong(),
                horizontalInsetPt = m.groupValues[5].toLong(),
                itemsPerRow = m.groupValues[6].toLong(),
                itemGapPt = m.groupValues[7].toLong(),
                itemPaddingPt = m.groupValues[8].toLong(),
                leadingAccessoryPt = m.groupValues[9].toLong(),
                trailingAccessoryPt = m.groupValues[10].toLong(),
                accessoryScales = m.groupValues[11] == "true",
                basePt = m.groupValues[12].toLong(),
                stackable = m.groupValues[13] == "true",
            )
        }.toList()
        assertEquals(6, swiftComponents.size)
        assertEquals(swiftComponents, Registry.components)

        // 4. Terms (all 10 entries)
        val termRegex = Regex(
            """DynamicTypeOverflowTerm\(id: $str, componentID: $str, zhHant: $str, ja: $str, en: $str\)""",
        )
        val swiftTerms = termRegex.findAll(specSource).map { m ->
            DynamicTypeOverflowTerm(
                id = swiftUnescape(m.groupValues[1]),
                componentID = swiftUnescape(m.groupValues[2]),
                zhHant = swiftUnescape(m.groupValues[3]),
                ja = swiftUnescape(m.groupValues[4]),
                en = swiftUnescape(m.groupValues[5]),
            )
        }.toList()
        assertEquals(10, swiftTerms.size)
        assertEquals(swiftTerms, Registry.terms)

        // 5. Scenarios (all 12 entries)
        val scenarioRegex = Regex(
            """DynamicTypeOverflowScenario\(id: $str, title: $str, componentID: $str, viewport: \.(\w+), size: \.(\w+), zhHant: $str, ja: $str, en: $str, expectedZhHant: \.(\w+), expectedJa: \.(\w+), expectedEn: \.(\w+)\)""",
        )
        val swiftScenarios = scenarioRegex.findAll(specSource).map { m ->
            DynamicTypeOverflowScenario(
                id = swiftUnescape(m.groupValues[1]),
                title = swiftUnescape(m.groupValues[2]),
                componentID = swiftUnescape(m.groupValues[3]),
                viewport = DynamicTypeOverflowViewport.fromRaw(m.groupValues[4])!!,
                size = DynamicTypeOverflowSize.fromRaw(m.groupValues[5])!!,
                zhHant = swiftUnescape(m.groupValues[6]),
                ja = swiftUnescape(m.groupValues[7]),
                en = swiftUnescape(m.groupValues[8]),
                expectedZhHant = DynamicTypeOverflowDisposition.fromRaw(m.groupValues[9])!!,
                expectedJa = DynamicTypeOverflowDisposition.fromRaw(m.groupValues[10])!!,
                expectedEn = DynamicTypeOverflowDisposition.fromRaw(m.groupValues[11])!!,
            )
        }.toList()
        assertEquals(12, swiftScenarios.size)
        assertEquals(swiftScenarios, Registry.standardScenarios)

        // 6. Audit cases (all 16 entries)
        val caseRegex = Regex(
            """DynamicTypeOverflowAuditCase\(id: $str, title: $str, input: (\.(?:term|custom)\(.*?\)), expected: $str\)""",
        )
        val termInputRegex = Regex("""\.term\(id: $str, language: \.(\w+), viewport: \.(\w+), size: \.(\w+)\)""")
        val customInputRegex = Regex("""\.custom\(componentID: $str, text: $str, viewportPt: (-?\d+), size: \.(\w+), maxLines: (-?\d+)\)""")
        fun languageFromSwiftCase(caseName: String): DynamicTypeOverflowLanguage = when (caseName) {
            "zhHant" -> DynamicTypeOverflowLanguage.ZH_HANT
            "ja" -> DynamicTypeOverflowLanguage.JA
            "en" -> DynamicTypeOverflowLanguage.EN
            else -> error("Unknown Swift language case: $caseName")
        }
        val swiftCases = caseRegex.findAll(specSource).map { m ->
            val rawInput = m.groupValues[3]
            val parsedInput: DynamicTypeOverflowCaseInput = termInputRegex.matchEntire(rawInput)?.let { tm ->
                DynamicTypeOverflowCaseInput.Term(
                    id = swiftUnescape(tm.groupValues[1]),
                    language = languageFromSwiftCase(tm.groupValues[2]),
                    viewport = DynamicTypeOverflowViewport.fromRaw(tm.groupValues[3])!!,
                    size = DynamicTypeOverflowSize.fromRaw(tm.groupValues[4])!!,
                )
            } ?: customInputRegex.matchEntire(rawInput)!!.let { cm ->
                DynamicTypeOverflowCaseInput.Custom(
                    componentID = swiftUnescape(cm.groupValues[1]),
                    text = swiftUnescape(cm.groupValues[2]),
                    viewportPt = cm.groupValues[3].toLong(),
                    size = DynamicTypeOverflowSize.fromRaw(cm.groupValues[4])!!,
                    maxLines = cm.groupValues[5].toLong(),
                )
            }
            DynamicTypeOverflowAuditCase(
                id = swiftUnescape(m.groupValues[1]),
                title = swiftUnescape(m.groupValues[2]),
                input = parsedInput,
                expected = swiftUnescape(m.groupValues[4]),
            )
        }.toList()
        assertEquals(16, swiftCases.size)
        assertEquals(swiftCases, Registry.standardAuditCases)

        // 7. All 7 Swift String enums (6 in Spec + 1 in Engine) match Kotlin enums in exact order
        fun parseSwiftEnumRawValues(source: String, enumName: String): List<String> {
            val block = Regex("""public enum $enumName: String[^{]*\{(.*?)\n}""", RegexOption.DOT_MATCHES_ALL)
                .find(source)!!.groupValues[1]
            return Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""").findAll(block).map { m ->
                m.groupValues[2].ifEmpty { m.groupValues[1] }
            }.toList()
        }
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowProvenance"), DynamicTypeOverflowProvenance.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowSize"), DynamicTypeOverflowSize.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowViewport"), DynamicTypeOverflowViewport.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowLanguage"), DynamicTypeOverflowLanguage.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowContainerKind"), DynamicTypeOverflowContainerKind.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(specSource, "DynamicTypeOverflowDisposition"), DynamicTypeOverflowDisposition.entries.map { it.rawValue })
        assertEquals(parseSwiftEnumRawValues(engineSource, "DynamicTypeOverflowError"), DynamicTypeOverflowError.entries.map { it.rawValue })

        // 8. Matrix digest pin in Swift Spec matches Kotlin constant and live computation
        val swiftDigestHex = Regex("""public static let matrixDigest: UInt64 = 0x([0-9A-Fa-f_]+)""")
            .find(specSource)!!.groupValues[1].replace("_", "").uppercase()
        assertEquals(swiftDigestHex, Engine.hex16Upper(Registry.MATRIX_DIGEST))
        assertEquals(swiftDigestHex, Engine.hex16Upper(Engine.digest(Engine.matrixLines())))

        // 9. Source hash lock on both Swift files (catches any formula or table edit on iOS)
        assertEquals(
            "AppStoreDynamicTypeOverflowSpec.swift changed — port the change to Kotlin before updating this lock",
            "3f3c4200d434ab37",
            fnv1a64HexLower(stripSwiftCommentsAndSpace(specSource)),
        )
        assertEquals(
            "AppStoreDynamicTypeOverflowEngine.swift changed — port the change to Kotlin before updating this lock",
            "a95fe4ec5208d7c7",
            fnv1a64HexLower(stripSwiftCommentsAndSpace(engineSource)),
        )
    }

    private fun stripKotlinCommentsAndStrings(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        while (i < source.length) {
            val c = source[i]
            when {
                c == '"' -> {
                    out.append("\"\"")
                    i += 1
                    while (i < source.length) {
                        val ch = source[i]
                        if (ch == '\\' && i + 1 < source.length) {
                            i += 2
                        } else if (ch == '"') {
                            i += 1
                            break
                        } else {
                            i += 1
                        }
                    }
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '/' -> {
                    i += 2
                    while (i < source.length && source[i] != '\n') i += 1
                }
                c == '/' && i + 1 < source.length && source[i + 1] == '*' -> {
                    i += 2
                    var depth = 1
                    while (i < source.length && depth > 0) {
                        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
                            depth += 1
                            i += 2
                        } else if (source[i] == '*' && i + 1 < source.length && source[i + 1] == '/') {
                            depth -= 1
                            i += 2
                        } else {
                            if (source[i] == '\n') out.append('\n')
                            i += 1
                        }
                    }
                }
                else -> {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out.toString()
    }

    @Test
    fun bothKotlinFilesArePureIntegerWithoutPlatformImports() {
        for (name in listOf("AppStoreDynamicTypeOverflowSpec.kt", "AppStoreDynamicTypeOverflowEngine.kt")) {
            val code = stripKotlinCommentsAndStrings(StringsAndWiringTestSources.source(name))
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("io.github.a91453.railwaygame.AppStoreDynamicTypeOverflow")
            assertTrue("$name imports $imports", imports.all { imp -> allowed.any(imp::startsWith) })
            assertFalse("$name has floating-point", Regex("""\b(Float|Double|toFloat|toDouble)\b|\d\.\d|(?<![0-9a-fA-FxX_])\d[\d_]*[fF]\b""").containsMatchIn(code))
            assertFalse("$name names platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
        }
    }
}
