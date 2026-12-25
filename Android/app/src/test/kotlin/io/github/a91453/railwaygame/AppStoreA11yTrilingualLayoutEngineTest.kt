package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreA11yEngineTestSwiftParser.parseSwiftLiteral
import io.github.a91453.railwaygame.AppStoreA11yTrilingualLayoutEngine.HygieneViolation
import io.github.a91453.railwaygame.AppStoreA11yTrilingualLayoutEngine.TouchViolation
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.ACCESSIBILITY_1
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.ACCESSIBILITY_2
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.ACCESSIBILITY_3
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.DEFAULT_LARGE
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.XXX_LARGE
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.XX_LARGE
import io.github.a91453.railwaygame.AppStoreDynamicTypeLevel.X_LARGE
import io.github.a91453.railwaygame.AppStoreLayoutDisposition.FITS_SINGLE_LINE
import io.github.a91453.railwaygame.AppStoreLayoutDisposition.SWITCH_TO_VERTICAL_STACK
import io.github.a91453.railwaygame.AppStoreLayoutDisposition.TRUNCATED_VIOLATION
import io.github.a91453.railwaygame.AppStoreLayoutDisposition.USE_SHORT_LABEL_FALLBACK
import io.github.a91453.railwaygame.AppStoreLayoutDisposition.WRAPS_WITHIN_LINE_LIMIT
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.EN
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.JA
import io.github.a91453.railwaygame.AppStoreLayoutLanguage.ZH_HANT
import io.github.a91453.railwaygame.AppStoreTextContrastClass.LARGE_TEXT_OR_ICON
import io.github.a91453.railwaygame.AppStoreTextContrastClass.NORMAL_TEXT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPAD_SPLIT_COMPACT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPHONE_COMPACT
import io.github.a91453.railwaygame.AppStoreViewportTier.IPHONE_LARGE
import io.github.a91453.railwaygame.AppStoreViewportTier.IPHONE_STANDARD
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import kotlin.math.pow
import io.github.a91453.railwaygame.AppStoreA11yTrilingualLayoutEngine as Engine
import io.github.a91453.railwaygame.AppStoreA11yTrilingualLayoutRegistry as Registry

/**
 * Decision 2103: Android 1:1 port of iOS decision 1513
 * (`Tests/GamePresentationTests/AppStoreA11yTrilingualLayoutTests.swift`),
 * plus cross-platform zero-drift checks reading the Swift spec, engine, tests,
 * decision doc and Python audit directly from the repository.
 */
class AppStoreA11yTrilingualLayoutEngineTest {
    private fun source(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun slot(id: String): AppStoreA11yLayoutSlot =
        checkNotNull(Registry.slot(id)) { "unknown slot $id" }

    // Registry

    @Test
    fun registryHasNoIssues() {
        assertEquals(emptyList<String>(), Engine.registryIssues())
    }

    @Test
    fun viewportsAndDynamicTypeScale() {
        assertEquals(listOf(37_500, 39_300, 43_000, 32_000), AppStoreViewportTier.entries.map { it.widthCPT })
        assertEquals(IPAD_SPLIT_COMPACT.widthCPT, AppStoreViewportTier.entries.minOf { it.widthCPT })
        val scales = AppStoreDynamicTypeLevel.entries.map { it.scalePermille }
        assertEquals(listOf(1_000, 1_120, 1_240, 1_350, 1_600, 1_900, 2_250), scales)
        for ((smaller, larger) in scales.zipWithNext()) {
            assertTrue("$smaller < $larger", smaller < larger)
        }
        assertEquals(
            listOf(ACCESSIBILITY_1, ACCESSIBILITY_2, ACCESSIBILITY_3),
            AppStoreDynamicTypeLevel.entries.filter { it.isAccessibilitySize },
        )
    }

    @Test
    fun constantsListMatchesTheNumbersInUse() {
        val values = Registry.CONSTANTS.associateBy { it.key }
        assertEquals(Registry.CONSTANTS.size, values.size)
        for (viewport in AppStoreViewportTier.entries) {
            val constant = values["viewport.${viewport.rawValue}"]
            assertEquals(viewport.widthCPT, constant?.value)
            assertEquals(AppStoreA11yProvenance.PUBLIC_STANDARD, constant?.provenance)
        }
        for (level in AppStoreDynamicTypeLevel.entries) {
            assertEquals(level.scalePermille, values["dynamicType.${level.rawValue}"]?.value)
        }
        val expected = listOf(
            Triple("touch.minTouchTargetCPT", Registry.MIN_TOUCH_TARGET_CPT, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("touch.minTouchGapCPT", Registry.MIN_TOUCH_GAP_CPT, AppStoreA11yProvenance.GAME_DEFAULT),
            Triple("width.cjkCharWidthPermille", Registry.CJK_CHAR_WIDTH_PERMILLE, AppStoreA11yProvenance.GAME_DEFAULT),
            Triple("width.latinCharWidthPermille", Registry.LATIN_CHAR_WIDTH_PERMILLE, AppStoreA11yProvenance.GAME_DEFAULT),
            Triple("width.spaceWidthPermille", Registry.SPACE_WIDTH_PERMILLE, AppStoreA11yProvenance.GAME_DEFAULT),
            Triple("layout.stackThresholdPermille", Registry.STACK_THRESHOLD_PERMILLE, AppStoreA11yProvenance.GAME_DEFAULT),
            Triple("contrast.normalTextMinContrastX100", Registry.NORMAL_TEXT_MIN_CONTRAST_X100, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("contrast.largeTextMinContrastX100", Registry.LARGE_TEXT_MIN_CONTRAST_X100, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("contrast.luminanceRedPermyriad", Engine.LUMINANCE_RED_PERMYRIAD, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("contrast.luminanceGreenPermyriad", Engine.LUMINANCE_GREEN_PERMYRIAD, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("contrast.luminanceBluePermyriad", Engine.LUMINANCE_BLUE_PERMYRIAD, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("contrast.flareOffsetScaled", Engine.FLARE_OFFSET_SCALED, AppStoreA11yProvenance.PUBLIC_STANDARD),
            Triple("math.sRGBLinearTableEntries", Registry.SRGB_LINEAR_PERMYRIAD.size, AppStoreA11yProvenance.EXACT_MATH),
        )
        for ((key, value, provenance) in expected) {
            val constant = checkNotNull(values[key]) { key }
            assertEquals(key, value, constant.value)
            assertEquals(key, provenance, constant.provenance)
        }
        assertEquals(4_400, Registry.MIN_TOUCH_TARGET_CPT)
        assertEquals(800, Registry.MIN_TOUCH_GAP_CPT)
        assertEquals(10_000, Engine.LUMINANCE_RED_PERMYRIAD + Engine.LUMINANCE_GREEN_PERMYRIAD + Engine.LUMINANCE_BLUE_PERMYRIAD)
    }

    @Test
    fun twelveSlotsAndSixteenCases() {
        assertEquals(12, Registry.SLOTS.size)
        assertEquals(12, Registry.SLOTS.map { it.id }.toSet().size)
        assertEquals(16, Registry.STANDARD_CASES.size)
        assertEquals(
            (1..16).map { "C%02d".format(it) },
            Registry.STANDARD_CASES.map { it.id.take(3) },
        )
        for (slot in Registry.SLOTS) {
            assertTrue(slot.id, slot.baseFontSizeCPT in Registry.APPLE_TEXT_STYLE_SIZES_CPT)
        }
    }

    @Test
    fun pendingListsEveryGameDefault() {
        val pending = Registry.pendingKeys
        assertEquals(pending.toSet().size, pending.size)
        assertEquals(11 + 2 * 12, pending.size)
        for (constant in Registry.CONSTANTS) {
            assertEquals(constant.key, constant.provenance == AppStoreA11yProvenance.GAME_DEFAULT, constant.key in pending)
        }
        for (slot in Registry.SLOTS) {
            assertTrue("slot.${slot.id}.maxLines" in pending)
            assertTrue("slot.${slot.id}.geometry" in pending)
        }
    }

    // Tap targets

    @Test
    fun touchTargetBoundaryAt44Points() {
        assertEquals(emptyList<TouchViolation>(), Engine.touch(widthCPT = 4_400, heightCPT = 4_400, count = 1, gapCPT = 0).violations)
        assertEquals(listOf(TouchViolation.TOUCH_TARGET_TOO_SMALL), Engine.touch(widthCPT = 4_399, heightCPT = 4_400, count = 1, gapCPT = 0).violations)
        assertEquals(listOf(TouchViolation.TOUCH_TARGET_TOO_SMALL), Engine.touch(widthCPT = 4_400, heightCPT = 4_399, count = 1, gapCPT = 0).violations)
        assertEquals(
            "touchTargetTooSmall;width=4000;height=4000;gap=0",
            Engine.touch(widthCPT = 4_000, heightCPT = 4_000, count = 1, gapCPT = 0).summary,
        )
    }

    @Test
    fun touchGapBoundaryAt8Points() {
        assertEquals(emptyList<TouchViolation>(), Engine.touch(widthCPT = 4_400, heightCPT = 4_400, count = 2, gapCPT = 800).violations)
        assertEquals(listOf(TouchViolation.TOUCH_GAP_TOO_SMALL), Engine.touch(widthCPT = 4_400, heightCPT = 4_400, count = 2, gapCPT = 799).violations)
        assertEquals(
            "a lone control has no neighbour",
            emptyList<TouchViolation>(),
            Engine.touch(widthCPT = 4_400, heightCPT = 4_400, count = 1, gapCPT = 0).violations,
        )
        assertEquals(
            listOf(TouchViolation.TOUCH_TARGET_TOO_SMALL, TouchViolation.TOUCH_GAP_TOO_SMALL),
            Engine.touch(widthCPT = 4_000, heightCPT = 4_400, count = 3, gapCPT = 400).violations,
        )
    }

    @Test
    fun everyTappableControlIsReachableEverywhere() {
        for (slot in Registry.SLOTS.filter { it.tappable }) {
            for (viewport in AppStoreViewportTier.entries) {
                for (level in AppStoreDynamicTypeLevel.entries) {
                    for (language in AppStoreLayoutLanguage.entries) {
                        val result = Engine.touch(slot, viewport = viewport, level = level, language = language)
                        assertEquals("${slot.id} $viewport $level $language", emptyList<TouchViolation>(), result.violations)
                    }
                }
            }
        }
        val toolbar = slot("toolbarDock")
        assertEquals(
            "touchPass;width=6220;height=4800;gap=800",
            Engine.touch(toolbar, viewport = IPHONE_COMPACT, level = DEFAULT_LARGE, language = ZH_HANT).summary,
        )
        assertEquals(
            "a column gives the whole row",
            Engine.geometry(toolbar, viewport = IPHONE_STANDARD).rowWidthCPT,
            Engine.touch(toolbar, viewport = IPHONE_STANDARD, level = ACCESSIBILITY_2, language = ZH_HANT).widthCPT,
        )
    }

    // Text width and Dynamic Type

    @Test
    fun characterWidths() {
        assertEquals(3_000, Engine.measure("時刻表").units)
        assertEquals(2_000, Engine.measure("かな").units)
        assertEquals(3 * 580, Engine.measure("Ab1").units)
        assertEquals(580 + 320 + 580, Engine.measure("a b").units)
        assertEquals("full-width punctuation is one em", 4_000, Engine.measure("（）、。").units)
        assertEquals(8 * 580, Engine.measure("Buy Karasuma Line").longestRunUnits)
        assertEquals("CJK breaks anywhere", 0, Engine.measure("烏丸線").longestRunUnits)
        assertEquals(0, Engine.measure("").units)
        // Supplementary code point (UTF-16 surrogate pair) counts as one scalar, not two.
        assertEquals(580, Engine.measure("\uD83D\uDE83").units)
    }

    @Test
    fun dynamicTypeGrowsEveryLabelMonotonically() {
        for (slot in Registry.SLOTS) {
            val sizes = AppStoreDynamicTypeLevel.entries.map { Engine.fontSizeCPT(base = slot.baseFontSizeCPT, level = it) }
            assertEquals(slot.baseFontSizeCPT, sizes.first())
            for ((smaller, larger) in sizes.zipWithNext()) {
                assertTrue("${slot.id}: $smaller < $larger", smaller < larger)
            }
            for (language in AppStoreLayoutLanguage.entries) {
                val units = Engine.measure(slot.label(language).full).units
                val widths = sizes.map { Engine.ceilDiv(units * it, 1_000) }
                assertEquals("${slot.id} $language", widths.sorted(), widths)
            }
        }
        assertEquals(1_232, Engine.fontSizeCPT(base = 1_100, level = X_LARGE))
        assertEquals(1_755, Engine.fontSizeCPT(base = 1_300, level = XXX_LARGE))
    }

    @Test
    fun noRegistryLabelIsEverCutOff() {
        for (slot in Registry.SLOTS) {
            for (viewport in AppStoreViewportTier.entries) {
                for (level in AppStoreDynamicTypeLevel.entries) {
                    for (language in AppStoreLayoutLanguage.entries) {
                        val result = Engine.layout(slot, language = language, viewport = viewport, level = level)
                        assertNotEquals("${slot.id} $viewport $level $language", TRUNCATED_VIOLATION, result.disposition)
                        assertTrue("${slot.id}: ${result.lines} <= ${slot.maxLines}", result.lines <= slot.maxLines)
                    }
                }
            }
        }
    }

    @Test
    fun stackableRowsBecomeColumnsAtAccessibilitySizes() {
        for (slot in Registry.SLOTS.filter { it.stackable }) {
            for (viewport in AppStoreViewportTier.entries) {
                for (level in AppStoreDynamicTypeLevel.entries.filter { it.isAccessibilitySize }) {
                    for (language in AppStoreLayoutLanguage.entries) {
                        val result = Engine.layout(slot, language = language, viewport = viewport, level = level)
                        assertNotEquals("${slot.id} $viewport $level", FITS_SINGLE_LINE, result.disposition)
                        assertNotEquals("${slot.id} $viewport $level", WRAPS_WITHIN_LINE_LIMIT, result.disposition)
                    }
                }
            }
        }
        val toolbar = slot("toolbarDock")
        assertEquals(
            SWITCH_TO_VERTICAL_STACK,
            Engine.layout(toolbar, language = ZH_HANT, viewport = IPHONE_STANDARD, level = ACCESSIBILITY_2).disposition,
        )
        assertEquals(
            FITS_SINGLE_LINE,
            Engine.layout(toolbar, language = ZH_HANT, viewport = IPHONE_STANDARD, level = XXX_LARGE).disposition,
        )
    }

    @Test
    fun iPadSlideOverTrilingualBuyLineTitle() {
        val card = slot("buyLineCardTitle")
        assertEquals(WRAPS_WITHIN_LINE_LIMIT, Engine.layout(card, language = ZH_HANT, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE).disposition)
        assertEquals(WRAPS_WITHIN_LINE_LIMIT, Engine.layout(card, language = JA, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE).disposition)
        assertEquals(WRAPS_WITHIN_LINE_LIMIT, Engine.layout(card, language = EN, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE).disposition)
        assertEquals(USE_SHORT_LABEL_FALLBACK, Engine.layout(card, language = EN, viewport = IPAD_SPLIT_COMPACT, level = XXX_LARGE).disposition)
        assertEquals(
            "the same title fits on the largest iPhone",
            FITS_SINGLE_LINE,
            Engine.layout(card, language = ZH_HANT, viewport = IPHONE_LARGE, level = DEFAULT_LARGE).disposition,
        )
        val unshortened = Engine.layout(
            card,
            full = "Purchase the Kyoto Municipal Subway Karasuma Line",
            short = "Purchase the Karasuma Line",
            viewport = IPAD_SPLIT_COMPACT,
            level = ACCESSIBILITY_3,
        )
        assertEquals(TRUNCATED_VIOLATION, unshortened.disposition)
    }

    @Test
    fun longJapaneseLineNamesFallBackToShortLabels() {
        val narrow = slot("lineNameNarrowCard")
        assertEquals("京都市営地下鉄烏丸線", narrow.ja.full)
        assertEquals(FITS_SINGLE_LINE, Engine.layout(narrow, language = JA, viewport = IPHONE_COMPACT, level = XX_LARGE).disposition)
        assertEquals(USE_SHORT_LABEL_FALLBACK, Engine.layout(narrow, language = JA, viewport = IPHONE_COMPACT, level = XXX_LARGE).disposition)
        val follow = slot("followTrainCard")
        assertEquals("北大阪急行電鉄南北線", follow.ja.full)
        assertEquals(FITS_SINGLE_LINE, Engine.layout(follow, language = JA, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE).disposition)
        assertEquals(USE_SHORT_LABEL_FALLBACK, Engine.layout(follow, language = JA, viewport = IPAD_SPLIT_COMPACT, level = X_LARGE).disposition)
    }

    @Test
    fun unbreakableLatinWordCountsAsOverflow() {
        val narrow = slot("lineNameNarrowCard")
        val result = Engine.layout(
            narrow,
            full = "Karasumakarasumakarasuma",
            short = "Karasumakarasumakarasuma",
            viewport = IPAD_SPLIT_COMPACT,
            level = DEFAULT_LARGE,
        )
        assertEquals(TRUNCATED_VIOLATION, result.disposition)
    }

    @Test
    fun edgeEvaluationForUnknownSlotAndNonPositiveAvailableWidth() {
        assertEquals(
            "unknownSlot;missing",
            Engine.evaluate(AppStoreA11yCaseInput.Layout("missing", EN, IPHONE_COMPACT, DEFAULT_LARGE)),
        )
        assertEquals(
            "unknownSlot;missing",
            Engine.evaluate(AppStoreA11yCaseInput.LayoutOverride("missing", IPHONE_COMPACT, DEFAULT_LARGE, "a", "a")),
        )
        assertEquals(
            "unknownSlot;missing",
            Engine.evaluate(AppStoreA11yCaseInput.TouchRow("missing", IPHONE_COMPACT, DEFAULT_LARGE, EN)),
        )
        val zeroWidth = slot("lineNameNarrowCard").copy(horizontalInsetCPT = 50_000)
        val res = Engine.layout(zeroWidth, language = EN, viewport = IPAD_SPLIT_COMPACT, level = DEFAULT_LARGE)
        assertEquals(TRUNCATED_VIOLATION, res.disposition)
        assertEquals(0, res.lines)
    }

    // Contrast

    @Test
    fun sRGBTable() {
        val table = Registry.SRGB_LINEAR_PERMYRIAD
        assertEquals(256, table.size)
        assertEquals(0, table.first())
        assertEquals(10_000, table.last())
        for ((lower, higher) in table.zipWithNext()) {
            assertTrue("$lower < $higher", lower < higher)
        }
        assertEquals("the linear segment: 10 / 255 / 12.92", 30, table[10])
        assertEquals(2_159, table[128])
        // Cross-check every entry against IEC 61966-2-1 rounded half up.
        val mc = MathContext(34, RoundingMode.HALF_EVEN)
        val threshold = BigDecimal("0.04045")
        val divisor = BigDecimal("12.92")
        val tenThousand = BigDecimal(10_000)
        for (c in 0..255) {
            val s = BigDecimal(c).divide(BigDecimal(255), mc)
            val expected = if (s <= threshold) {
                s.divide(divisor, mc).multiply(tenThousand).setScale(0, RoundingMode.HALF_UP).toInt()
            } else {
                val base = (c.toDouble() / 255.0 + 0.055) / 1.055
                BigDecimal.valueOf(base.pow(2.4)).multiply(tenThousand).setScale(0, RoundingMode.HALF_UP).toInt()
            }
            assertEquals("sRGB[$c]", expected, table[c])
        }
    }

    @Test
    fun contrastExactThresholds() {
        assertEquals(2_100, Engine.contrast(foregroundRGB = 0x000000, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT).ratioX100)
        assertEquals(2_100, Engine.contrast(foregroundRGB = 0xFFFFFF, backgroundRGB = 0x000000, textClass = NORMAL_TEXT).ratioX100)
        assertEquals(100, Engine.contrast(foregroundRGB = 0xFFFFFF, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT).ratioX100)
        val justPassing = Engine.contrast(foregroundRGB = 0x767676, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT)
        assertEquals(454, justPassing.ratioX100)
        assertTrue(justPassing.passes)
        val justFailing = Engine.contrast(foregroundRGB = 0x777777, backgroundRGB = 0xFFFFFF, textClass = NORMAL_TEXT)
        assertEquals(447, justFailing.ratioX100)
        assertFalse(justFailing.passes)
        val largePassing = Engine.contrast(foregroundRGB = 0x949494, backgroundRGB = 0xFFFFFF, textClass = LARGE_TEXT_OR_ICON)
        assertEquals("contrastPass;ratio=303;min=300", largePassing.summary)
        val largeFailing = Engine.contrast(foregroundRGB = 0x959595, backgroundRGB = 0xFFFFFF, textClass = LARGE_TEXT_OR_ICON)
        assertEquals("contrastViolation;ratio=299;min=300", largeFailing.summary)
        val lightGray = Engine.contrast(foregroundRGB = 0x98999A, backgroundRGB = 0xFFFFFF, textClass = LARGE_TEXT_OR_ICON)
        assertFalse("2.85 : 1 fails even as large text", lightGray.passes)
    }

    @Test
    fun everyControlColourPassesInBothModes() {
        for (slot in Registry.SLOTS) {
            for (pair in listOf(slot.light, slot.dark)) {
                val result = Engine.contrast(
                    foregroundRGB = pair.foregroundRGB,
                    backgroundRGB = pair.backgroundRGB,
                    textClass = slot.contrastClass,
                )
                assertTrue("${slot.id} ${result.summary}", result.passes)
            }
        }
    }

    // Language hygiene

    @Test
    fun placeholdersAreCaught() {
        for (text in listOf("TODO", "購買 FIXME", "%@を購入", "%d 列車", "%1\$@ 站", "{name} を購入", "TBD")) {
            assertTrue(text, HygieneViolation.PLACEHOLDER_LEAK in Engine.hygiene(language = JA, text = text))
        }
        assertEquals(emptyList<HygieneViolation>(), Engine.hygiene(language = EN, text = "50% off"))
        assertEquals(emptyList<HygieneViolation>(), Engine.hygiene(language = ZH_HANT, text = "九折 50%"))
        assertEquals(listOf(HygieneViolation.MISSING_TRANSLATION), Engine.hygiene(language = EN, text = ""))
    }

    @Test
    fun internalNamesAndEnglishInChineseAndJapaneseAreCaught() {
        assertEquals(listOf(HygieneViolation.INTERNAL_IDENTIFIER), Engine.hygiene(language = EN, text = "Open realLineDepot"))
        assertEquals(listOf(HygieneViolation.INTERNAL_IDENTIFIER), Engine.hygiene(language = EN, text = "tile_id missing"))
        assertEquals(listOf(HygieneViolation.INTERNAL_IDENTIFIER), Engine.hygiene(language = EN, text = "map.tile"))
        assertEquals(listOf(HygieneViolation.UNTRANSLATED_LATIN), Engine.hygiene(language = ZH_HANT, text = "購買 Line"))
        assertEquals(listOf(HygieneViolation.UNTRANSLATED_LATIN), Engine.hygiene(language = JA, text = "路線を Buy"))
        assertEquals(
            listOf(HygieneViolation.INTERNAL_IDENTIFIER, HygieneViolation.UNTRANSLATED_LATIN),
            Engine.hygiene(language = ZH_HANT, text = "開啟 realLineDepot"),
        )
        assertEquals(emptyList<HygieneViolation>(), Engine.hygiene(language = JA, text = "JR 東海道本線"))
        assertEquals(emptyList<HygieneViolation>(), Engine.hygiene(language = ZH_HANT, text = "iPad 分割畫面"))
        assertEquals(emptyList<HygieneViolation>(), Engine.hygiene(language = ZH_HANT, text = "08:12 快速 往千里中央"))
        assertEquals("placeholderLeak", Engine.hygieneSummary(language = JA, text = "%@を購入"))
    }

    @Test
    fun everyRegistryLabelIsClean() {
        for (slot in Registry.SLOTS) {
            for (language in AppStoreLayoutLanguage.entries) {
                val label = slot.label(language)
                assertEquals("${slot.id} $language", emptyList<HygieneViolation>(), Engine.hygiene(language = language, text = label.full))
                assertEquals("${slot.id} $language", emptyList<HygieneViolation>(), Engine.hygiene(language = language, text = label.short))
                assertTrue(Engine.measure(label.short).units <= Engine.measure(label.full).units)
            }
        }
    }

    // Standard cases and the decision

    private val expectedCases = listOf(
        "touchPass;width=6220;height=4800;gap=800",
        "fitsSingleLine;lines=1;text=5742;avail=5820",
        "wrapsWithinLineLimit;lines=2;text=26400;avail=25600",
        "wrapsWithinLineLimit;lines=2;text=28600;avail=25600",
        "useShortLabelFallback;lines=2;text=27740;avail=25600",
        "switchToVerticalStack;lines=1;text=6270;avail=35700",
        "useShortLabelFallback;lines=1;text=5265;avail=16350",
        "useShortLabelFallback;lines=1;text=5040;avail=16000",
        "truncatedViolation;lines=3;text=70785;avail=25600",
        "touchTargetTooSmall;width=4000;height=4000;gap=0",
        "touchGapTooSmall;width=4400;height=4400;gap=400",
        "contrastViolation;ratio=285;min=450",
        "contrastPass;ratio=1525;min=450",
        "contrastPass;ratio=2100;min=450",
        "contrastPass;ratio=454;min=450",
        "placeholderLeak",
    )

    @Test
    fun standardCasesMatchWordForWord() {
        assertEquals(emptyList<String>(), Engine.standardCaseMismatches())
        assertEquals(expectedCases, Registry.STANDARD_CASES.map { it.expected })
        assertEquals(expectedCases, Registry.STANDARD_CASES.map { Engine.evaluate(it.input) })
    }

    @Test
    fun matrixDigest() {
        val lines = Engine.matrixLines()
        assertEquals(12 * 4 * 7 * 3 + 12 * 2 + 12 * 3 * 2, lines.size)
        assertEquals(Registry.MATRIX_DIGEST, Engine.digest(lines))
        assertEquals(Engine.DIGEST_OFFSET_BASIS, Engine.digest(emptyList()))
        assertEquals("FNV-1a 64 of \"a\"", 0xAF63_DC4C_8601_EC8CuL, Engine.digest(listOf("a")))
    }

    @Test
    fun decisionAgreesWithTheRegistry() {
        val doc = source("docs/decisions/1513.md")
        assertTrue(doc.startsWith("### 1513. App Store 1.0 無障礙動態字體（Dynamic Type）"))
        for (item in Registry.STANDARD_CASES) {
            val row = doc.lineSequence().firstOrNull { it.startsWith("| `${item.id}` |") }
            assertEquals(item.id, true, row?.endsWith("| `${item.expected}` |"))
        }
        val digestHex = "0x" + Registry.MATRIX_DIGEST.toString(16).uppercase().padStart(16, '0')
        assertTrue(digestHex, digestHex in doc)
        val pendingIndex = doc.indexOf("## 7. 待定")
        assertTrue(pendingIndex >= 0)
        val pending = doc.substring(pendingIndex)
        for (key in Registry.pendingKeys) {
            assertTrue(key, "- `$key`：" in pending)
        }
        for (constant in Registry.CONSTANTS) {
            assertTrue(constant.key, "| `${constant.key}` | ${constant.value} | `${constant.provenance.rawValue}` |" in doc)
        }
    }

    @Test
    fun pythonAuditPinsTheEngineFormulas() {
        val tool = source("tools/ui-checks/a11y_trilingual_layout_audit.py")
        val engine = source("Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift")
        val start = tool.indexOf("FORMULA_PINS = [")
        assertTrue(start >= 0)
        val body = tool.substring(start + "FORMULA_PINS = [".length).substringBefore("\n]\n")
        val pins = body.lines()
            .map { it.trim() }
            .filter { it.startsWith("\"") && it.endsWith("\",") }
            .map { it.drop(1).dropLast(2) }
        assertTrue("expected >= 15 formula pins", pins.size >= 15)
        for (pin in pins) {
            assertTrue(pin, pin in engine)
        }
    }

    // Android cross-platform zero-drift checks against Swift sources

    private fun swiftStripped(path: String): String =
        source(path).replace(Regex("//.*"), "")

    private val swiftSpec = swiftStripped("Sources/GamePresentation/AppStoreA11yTrilingualLayoutSpec.swift")
    private val swiftEngine = swiftStripped("Sources/GamePresentation/AppStoreA11yTrilingualLayoutEngine.swift")

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swiftStripped("Tests/GamePresentationTests/AppStoreA11yTrilingualLayoutTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(26, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals(setOf("codableRoundTrip"), swiftTests - here)
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun enumBlock(text: String, name: String): String {
            val marker = "public enum $name:"
            val start = text.indexOf(marker)
            assertTrue("missing enum $name", start >= 0)
            return text.substring(start).substringBefore("\n}\n")
        }

        fun cases(block: String): List<Pair<String, String>> =
            Regex("""(?m)^    case (\w+)(?: = "([^"]*)")?$""").findAll(block)
                .map { it.groupValues[1] to it.groupValues[2].ifEmpty { it.groupValues[1] } }
                .toList()

        fun switchInts(block: String, prop: String): Map<String, Int> {
            val section = block.substringAfter("public var $prop: Int {").substringBefore("\n    }")
            return Regex("""case \.(\w+): ([\d_]+)""").findAll(section)
                .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toInt() }
        }

        assertEquals(
            AppStoreA11yProvenance.entries.map { it.rawValue },
            cases(enumBlock(swiftSpec, "AppStoreA11yProvenance")).map { it.second },
        )
        val viewportBlock = enumBlock(swiftSpec, "AppStoreViewportTier")
        assertEquals(
            AppStoreViewportTier.entries.map { it.rawValue },
            cases(viewportBlock).map { it.second },
        )
        assertEquals(
            AppStoreViewportTier.entries.associate { it.rawValue to it.widthCPT },
            switchInts(viewportBlock, "widthCPT"),
        )
        val dtBlock = enumBlock(swiftSpec, "AppStoreDynamicTypeLevel")
        assertEquals(
            AppStoreDynamicTypeLevel.entries.map { it.rawValue },
            cases(dtBlock).map { it.second },
        )
        assertEquals(
            AppStoreDynamicTypeLevel.entries.associate { it.rawValue to it.scalePermille },
            switchInts(dtBlock, "scalePermille"),
        )
        assertEquals(
            AppStoreLayoutLanguage.entries.map { it.rawValue },
            cases(enumBlock(swiftSpec, "AppStoreLayoutLanguage")).map { it.second },
        )
        assertEquals(
            AppStoreTextContrastClass.entries.map { it.rawValue },
            cases(enumBlock(swiftSpec, "AppStoreTextContrastClass")).map { it.second },
        )
        assertEquals(
            AppStoreLayoutDisposition.entries.map { it.rawValue },
            cases(enumBlock(swiftSpec, "AppStoreLayoutDisposition")).map { it.second },
        )

        fun nestedCases(name: String): List<String> {
            val block = swiftEngine.substringAfter("public enum $name:").substringBefore("\n    }")
            return Regex("""(?m)^        case (\w+)$""").findAll(block).map { it.groupValues[1] }.toList()
        }
        assertEquals(TouchViolation.entries.map { it.rawValue }, nestedCases("TouchViolation"))
        assertEquals(HygieneViolation.entries.map { it.rawValue }, nestedCases("HygieneViolation"))
    }

    @Test
    fun everySwiftConstantTableSlotAndCaseMatchesKotlin() {
        fun staticVal(text: String, name: String): Any {
            val match = Regex("""public static let $name(?:: [^=]+)? = """).find(text)
            assertNotNull("missing static let $name", match)
            return parseSwiftLiteral(text, match!!.range.last + 1)
        }

        // Spec scalar constants
        assertEquals(Registry.MIN_TOUCH_TARGET_CPT.toLong(), staticVal(swiftSpec, "minTouchTargetCPT"))
        assertEquals(Registry.MIN_TOUCH_GAP_CPT.toLong(), staticVal(swiftSpec, "minTouchGapCPT"))
        assertEquals(Registry.CJK_CHAR_WIDTH_PERMILLE.toLong(), staticVal(swiftSpec, "cjkCharWidthPermille"))
        assertEquals(Registry.LATIN_CHAR_WIDTH_PERMILLE.toLong(), staticVal(swiftSpec, "latinCharWidthPermille"))
        assertEquals(Registry.SPACE_WIDTH_PERMILLE.toLong(), staticVal(swiftSpec, "spaceWidthPermille"))
        assertEquals(Registry.STACK_THRESHOLD_PERMILLE.toLong(), staticVal(swiftSpec, "stackThresholdPermille"))
        assertEquals(Registry.NORMAL_TEXT_MIN_CONTRAST_X100.toLong(), staticVal(swiftSpec, "normalTextMinContrastX100"))
        assertEquals(Registry.LARGE_TEXT_MIN_CONTRAST_X100.toLong(), staticVal(swiftSpec, "largeTextMinContrastX100"))
        assertEquals(Registry.MATRIX_DIGEST, staticVal(swiftSpec, "matrixDigest"))

        // Engine scalar constants
        assertEquals(Engine.LUMINANCE_RED_PERMYRIAD.toLong(), staticVal(swiftEngine, "luminanceRedPermyriad"))
        assertEquals(Engine.LUMINANCE_GREEN_PERMYRIAD.toLong(), staticVal(swiftEngine, "luminanceGreenPermyriad"))
        assertEquals(Engine.LUMINANCE_BLUE_PERMYRIAD.toLong(), staticVal(swiftEngine, "luminanceBluePermyriad"))
        assertEquals(Engine.FLARE_OFFSET_SCALED.toLong(), staticVal(swiftEngine, "flareOffsetScaled"))
        assertEquals(Engine.DIGEST_OFFSET_BASIS, staticVal(swiftEngine, "digestOffsetBasis"))
        assertEquals(Engine.DIGEST_PRIME, staticVal(swiftEngine, "digestPrime"))

        // Tables
        @Suppress("UNCHECKED_CAST")
        assertEquals(Registry.APPLE_TEXT_STYLE_SIZES_CPT.map { it.toLong() }, staticVal(swiftSpec, "appleTextStyleSizesCPT") as List<Long>)
        @Suppress("UNCHECKED_CAST")
        assertEquals(Registry.LATIN_ALLOWLIST, staticVal(swiftSpec, "latinAllowlist") as List<String>)
        @Suppress("UNCHECKED_CAST")
        assertEquals(Registry.PLACEHOLDER_MARKERS, staticVal(swiftSpec, "placeholderMarkers") as List<String>)
        @Suppress("UNCHECKED_CAST")
        assertEquals(Registry.SRGB_LINEAR_PERMYRIAD.map { it.toLong() }, staticVal(swiftSpec, "sRGBLinearPermyriad") as List<Long>)

        // 27 constants
        @Suppress("UNCHECKED_CAST")
        val swiftConstants = (staticVal(swiftSpec, "constants") as List<SwiftCall>).map { call ->
            AppStoreA11yConstant(
                key = call.args["key"] as String,
                value = (call.args["value"] as Long).toInt(),
                provenance = AppStoreA11yProvenance.entries.single { it.rawValue == (call.args["provenance"] as SwiftEnum).name },
            )
        }
        assertEquals(swiftConstants, Registry.CONSTANTS)

        // 12 slots (every field)
        fun colorPair(call: SwiftCall) = AppStoreColorPair(
            foregroundRGB = (call.args["foregroundRGB"] as Long).toInt(),
            backgroundRGB = (call.args["backgroundRGB"] as Long).toInt(),
        )

        fun label(call: SwiftCall) = AppStoreTrilingualLabel(
            full = call.args["full"] as String,
            short = call.args["short"] as String,
        )

        @Suppress("UNCHECKED_CAST")
        val swiftSlots = (staticVal(swiftSpec, "slots") as List<SwiftCall>).map { call ->
            val a = call.args
            AppStoreA11yLayoutSlot(
                id = a["id"] as String,
                nameZhHant = a["nameZhHant"] as String,
                widthPermille = (a["widthPermille"] as Long).toInt(),
                horizontalInsetCPT = (a["horizontalInsetCPT"] as Long).toInt(),
                itemsPerRow = (a["itemsPerRow"] as Long).toInt(),
                itemGapCPT = (a["itemGapCPT"] as Long).toInt(),
                itemPaddingCPT = (a["itemPaddingCPT"] as Long).toInt(),
                baseFontSizeCPT = (a["baseFontSizeCPT"] as Long).toInt(),
                maxLines = (a["maxLines"] as Long).toInt(),
                stackable = a["stackable"] as Boolean,
                tappable = a["tappable"] as Boolean,
                controlHeightCPT = (a["controlHeightCPT"] as Long).toInt(),
                contrastClass = AppStoreTextContrastClass.entries.single { it.rawValue == (a["contrastClass"] as SwiftEnum).name },
                light = colorPair(a["light"] as SwiftCall),
                dark = colorPair(a["dark"] as SwiftCall),
                zhHant = label(a["zhHant"] as SwiftCall),
                ja = label(a["ja"] as SwiftCall),
                en = label(a["en"] as SwiftCall),
            )
        }
        assertEquals(swiftSlots, Registry.SLOTS)

        // 16 standard cases (every field)
        fun swiftLang(name: String): AppStoreLayoutLanguage = when (name) {
            "zhHant" -> ZH_HANT
            "ja" -> JA
            "en" -> EN
            else -> error("unknown language $name")
        }

        fun swiftViewport(name: String): AppStoreViewportTier =
            AppStoreViewportTier.entries.single { it.rawValue == name }

        fun swiftLevel(name: String): AppStoreDynamicTypeLevel =
            AppStoreDynamicTypeLevel.entries.single { it.rawValue == name }

        @Suppress("UNCHECKED_CAST")
        val swiftCases = (staticVal(swiftSpec, "standardCases") as List<SwiftCall>).map { call ->
            val inputCall = call.args["input"] as SwiftCaseCall
            val a = inputCall.args
            val input: AppStoreA11yCaseInput = when (inputCall.name) {
                "layout" -> AppStoreA11yCaseInput.Layout(
                    slot = a["slot"] as String,
                    language = swiftLang((a["language"] as SwiftEnum).name),
                    viewport = swiftViewport((a["viewport"] as SwiftEnum).name),
                    level = swiftLevel((a["level"] as SwiftEnum).name),
                )
                "layoutOverride" -> AppStoreA11yCaseInput.LayoutOverride(
                    slot = a["slot"] as String,
                    viewport = swiftViewport((a["viewport"] as SwiftEnum).name),
                    level = swiftLevel((a["level"] as SwiftEnum).name),
                    full = a["full"] as String,
                    short = a["short"] as String,
                )
                "touchRow" -> AppStoreA11yCaseInput.TouchRow(
                    slot = a["slot"] as String,
                    viewport = swiftViewport((a["viewport"] as SwiftEnum).name),
                    level = swiftLevel((a["level"] as SwiftEnum).name),
                    language = swiftLang((a["language"] as SwiftEnum).name),
                )
                "touchFrame" -> AppStoreA11yCaseInput.TouchFrame(
                    widthCPT = (a["widthCPT"] as Long).toInt(),
                    heightCPT = (a["heightCPT"] as Long).toInt(),
                    count = (a["count"] as Long).toInt(),
                    gapCPT = (a["gapCPT"] as Long).toInt(),
                )
                "contrast" -> AppStoreA11yCaseInput.Contrast(
                    foregroundRGB = (a["foregroundRGB"] as Long).toInt(),
                    backgroundRGB = (a["backgroundRGB"] as Long).toInt(),
                    textClass = AppStoreTextContrastClass.entries.single { it.rawValue == (a["textClass"] as SwiftEnum).name },
                )
                "hygiene" -> AppStoreA11yCaseInput.Hygiene(
                    language = swiftLang((a["language"] as SwiftEnum).name),
                    text = a["text"] as String,
                )
                else -> error("unknown case input ${inputCall.name}")
            }
            AppStoreA11yStandardCase(
                id = call.args["id"] as String,
                input = input,
                expected = call.args["expected"] as String,
            )
        }
        assertEquals(swiftCases, Registry.STANDARD_CASES)
    }

    /**
     * Formula and logic hash lock over the two Swift source files (comments
     * and white space stripped). When iOS changes, port the change to Kotlin
     * first and update these FNV-1a 64 digests last.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String): String {
            var hash = 0xCBF2_9CE4_8422_2325uL
            for (byte in code.replace(Regex("\\s+"), "").encodeToByteArray()) {
                hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
            }
            return hash.toString(16)
        }
        assertEquals(
            "AppStoreA11yTrilingualLayoutSpec.swift changed: port it, then update this lock",
            "71cae2b9fa963b56",
            lock(swiftSpec),
        )
        assertEquals(
            "AppStoreA11yTrilingualLayoutEngine.swift changed: port it, then update this lock",
            "7352fc94d4d1f80f",
            lock(swiftEngine),
        )
    }
}

private data class SwiftEnum(val name: String)
private data class SwiftCall(val name: String, val args: Map<String, Any>)
private data class SwiftCaseCall(val name: String, val args: Map<String, Any>)

private object AppStoreA11yEngineTestSwiftParser {
    private val identRegex = Regex("[A-Za-z_][A-Za-z0-9_]*")
    private val numberRegex = Regex("-?(?:0x[0-9A-Fa-f_]+|[0-9][0-9_]*)")

    fun parseSwiftLiteral(text: String, start: Int): Any = Parser(text, start).value()

    private class Parser(private val s: String, private var i: Int) {
        private fun ws() {
            while (i < s.length && s[i].isWhitespace()) i += 1
        }

        private fun peek(): Char {
            ws()
            return if (i < s.length) s[i] else '\u0000'
        }

        private fun expect(ch: Char) {
            check(peek() == ch) { "expected '$ch' at $i near ${s.substring(i, minOf(i + 40, s.length))}" }
            i += 1
        }

        private fun string(): String {
            expect('"')
            val out = StringBuilder()
            while (i < s.length) {
                val ch = s[i]
                if (ch == '\\') {
                    val next = s[i + 1]
                    if (next == 'u' && i + 2 < s.length && s[i + 2] == '{') {
                        val end = s.indexOf('}', i + 3)
                        val cp = s.substring(i + 3, end).toInt(16)
                        out.appendCodePoint(cp)
                        i = end + 1
                    } else {
                        out.append(
                            when (next) {
                                'n' -> '\n'
                                't' -> '\t'
                                'r' -> '\r'
                                '0' -> '\u0000'
                                '\\' -> '\\'
                                '"' -> '"'
                                else -> next
                            },
                        )
                        i += 2
                    }
                    continue
                }
                i += 1
                if (ch == '"') return out.toString()
                out.append(ch)
            }
            error("unterminated string")
        }

        private fun args(): Map<String, Any> {
            expect('(')
            val result = linkedMapOf<String, Any>()
            var index = 0
            while (peek() != ')') {
                val m = identRegex.matchAt(s, i)
                var label: String? = null
                if (m != null) {
                    var j = m.range.last + 1
                    while (j < s.length && s[j] == ' ') j += 1
                    if (j < s.length && s[j] == ':') {
                        label = m.value
                        i = j + 1
                    }
                }
                result[label ?: "_$index"] = value()
                index += 1
                if (peek() == ',') i += 1
            }
            expect(')')
            return result
        }

        fun value(): Any {
            when (peek()) {
                '"' -> return string()
                '[' -> {
                    i += 1
                    val items = mutableListOf<Any>()
                    while (peek() != ']') {
                        items.add(value())
                        if (peek() == ',') i += 1
                    }
                    i += 1
                    return items
                }
                '.' -> {
                    i += 1
                    val m = checkNotNull(identRegex.matchAt(s, i)) { "bad enum case at $i" }
                    i = m.range.last + 1
                    return if (i < s.length && s[i] == '(') {
                        SwiftCaseCall(m.value, args())
                    } else {
                        SwiftEnum(m.value)
                    }
                }
            }
            val num = numberRegex.matchAt(s, i)
            if (num != null) {
                i = num.range.last + 1
                val clean = num.value.replace("_", "")
                return if (clean.startsWith("0x") || clean.startsWith("0X")) {
                    val hex = clean.drop(2)
                    if (hex.length > 15) hex.toULong(16) else hex.toLong(16)
                } else {
                    clean.toLong()
                }
            }
            val id = checkNotNull(identRegex.matchAt(s, i)) { "unexpected token at $i: ${s.substring(i, minOf(i + 30, s.length))}" }
            i = id.range.last + 1
            return when (id.value) {
                "true" -> true
                "false" -> false
                else -> if (i < s.length && s[i] == '(') SwiftCall(id.value, args()) else id.value
            }
        }
    }
}
