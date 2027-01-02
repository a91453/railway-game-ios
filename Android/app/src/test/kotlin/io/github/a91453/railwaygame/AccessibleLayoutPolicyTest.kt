package io.github.a91453.railwaygame

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

/**
 * Decision 1406: narrow windows (320–360 dp), short landscape windows, foldables
 * and font scales 1.0 / 1.3 / 1.5 / 2.0. The layout rules are pure Kotlin
 * ([AccessibleLayoutPolicy.kt], [AdaptiveHudPolicy.kt]) and are checked here; the
 * last tests read the panel sources so the 48 dp touch targets and the
 * large-font layouts cannot quietly come back out.
 */
class AccessibleLayoutPolicyTest {
    private val fontScales = listOf(1.0f, 1.3f, 1.5f, 2.0f)

    private fun assertDp(expected: Dp, actual: Dp, message: String = "") =
        assertEquals(message, expected.value, actual.value, 0.05f)

    // ---- touch targets and font scale basics

    @Test
    fun touchTarget_isNeverBelow48Dp() {
        assertDp(48.dp, MIN_TOUCH_TARGET_DP)
        for (visual in listOf(0.dp, 11.dp, 22.dp, 28.dp, 32.dp, 36.dp, 40.dp, 44.dp)) {
            assertDp(48.dp, touchTargetFor(visual), "visual $visual")
        }
        assertDp(56.dp, touchTargetFor(56.dp))
    }

    @Test
    fun fontScale_thresholdAndClamp() {
        assertFalse(isLargeFontScale(1.0f))
        assertFalse(isLargeFontScale(1.29f))
        assertTrue(isLargeFontScale(1.3f))
        assertTrue(isLargeFontScale(2.0f))
        assertEquals(1f, plannedFontScale(0.85f), 1e-6f)
        assertEquals(2f, plannedFontScale(3.0f), 1e-6f)
        assertEquals(1f, plannedFontScale(Float.NaN), 1e-6f)
        assertDp(177.dp, effectiveTextWidth(354.dp, 2.0f))
        assertEquals(1, actionLabelMaxLines(1.0f))
        assertEquals(2, actionLabelMaxLines(1.3f))
        assertEquals(2, actionLabelMaxLines(2.0f))
    }

    // ---- panel layout policy

    @Test
    fun panelPolicy_standardPhoneAndTabletAt1xKeepTheOriginalLayout() {
        for (width in listOf(308.dp, 354.dp)) { // 360 dp phone drawer, 380 dp tablet card
            val p = resolvePanelLayoutPolicy(width, 1.0f)
            assertFalse("$width", p.stackActionButtons)
            assertFalse("$width", p.stackTrailingContent)
            assertEquals(2, p.metricColumns)
            assertEquals(3, p.choiceTileColumns)
            assertEquals(1, p.titleMaxLines)
            assertEquals(2, p.bodyMaxLines)
            assertDp(48.dp, p.minTouchTarget)
        }
    }

    @Test
    fun panelPolicy_320DpPhoneStacksButtonsAndTilesButKeepsMetricGrid() {
        val content = computePanelContentWidth(HudLayoutMode.NARROW_BOTTOM_SHEET, 320.dp, 320.dp)
        assertDp(268.dp, content)
        val p = resolvePanelLayoutPolicy(content, 1.0f)
        assertTrue(p.stackActionButtons)
        assertFalse(p.stackTrailingContent)
        assertEquals(2, p.metricColumns)
        assertEquals(1, p.choiceTileColumns)
    }

    @Test
    fun panelPolicy_largeFontOnPhonesStacksEverything() {
        for (window in listOf(320.dp, 360.dp)) {
            val content = computePanelContentWidth(HudLayoutMode.NARROW_BOTTOM_SHEET, window, window)
            for (scale in listOf(1.3f, 1.5f, 2.0f)) {
                val p = resolvePanelLayoutPolicy(content, scale)
                assertTrue("$window @ $scale", p.stackActionButtons)
                assertTrue("$window @ $scale", p.stackTrailingContent)
                assertEquals("$window @ $scale", 1, p.metricColumns)
                assertEquals("$window @ $scale", 1, p.choiceTileColumns)
                assertEquals(3, p.titleMaxLines)
                assertEquals(4, p.bodyMaxLines)
                assertTrue(p.isLargeFont)
            }
        }
    }

    @Test
    fun panelPolicy_tabletCardWidensSoLargeTextStillFits() {
        // 1280 dp tablet: 380 dp card at 1.0, 480 dp card from 1.3 on.
        val cardAt1x = computeSidePanelWidth(1280.dp)
        val cardAt15 = computeSidePanelWidth(1280.dp, fontScale = 1.5f)
        assertDp(380.dp, cardAt1x)
        assertDp(480.dp, cardAt15)
        val at15 = resolvePanelLayoutPolicy(
            computePanelContentWidth(HudLayoutMode.TABLET_FOLDABLE_DOCK, 1280.dp, cardAt15),
            1.5f,
        )
        assertFalse(at15.stackActionButtons)
        assertEquals(2, at15.metricColumns)
        assertEquals(3, at15.choiceTileColumns)
        val at20 = resolvePanelLayoutPolicy(
            computePanelContentWidth(HudLayoutMode.TABLET_FOLDABLE_DOCK, 1280.dp, computeSidePanelWidth(1280.dp, fontScale = 2.0f)),
            2.0f,
        )
        assertTrue(at20.stackActionButtons)
        assertEquals(1, at20.metricColumns)
    }

    @Test
    fun panelPolicy_invalidWidthFallsBackToDefaultCard() {
        val p = resolvePanelLayoutPolicy(Dp.Unspecified, 1.0f)
        assertDp(DEFAULT_PANEL_CONTENT_WIDTH_DP, p.contentWidth)
        assertDp(DEFAULT_PANEL_CONTENT_WIDTH_DP, resolvePanelLayoutPolicy(0.dp, 1.0f).contentWidth)
    }

    @Test
    fun panelPolicy_isMonotonicInFontScale() {
        // Raising the font scale never un-stacks a row that was stacked.
        for (width in listOf(268.dp, 308.dp, 354.dp, 454.dp)) {
            var previous = resolvePanelLayoutPolicy(width, 1.0f)
            for (scale in fontScales.drop(1)) {
                val p = resolvePanelLayoutPolicy(width, scale)
                assertTrue("$width @ $scale", !previous.stackActionButtons || p.stackActionButtons)
                assertTrue("$width @ $scale", !previous.stackTrailingContent || p.stackTrailingContent)
                assertTrue("$width @ $scale", p.metricColumns <= previous.metricColumns)
                assertTrue("$width @ $scale", p.choiceTileColumns <= previous.choiceTileColumns)
                previous = p
            }
        }
    }

    // ---- HUD layout mode and side panel width

    @Test
    fun layoutMode_atFontScale1MatchesTheTwoArgumentRule() {
        val windows = listOf(
            320.dp to 640.dp, 360.dp to 740.dp, 393.dp to 866.dp, 679.dp to 800.dp,
            680.dp to 720.dp, 802.dp to 802.dp, 1024.dp to 768.dp, 1480.dp to 924.dp,
            866.dp to 393.dp, 740.dp to 360.dp, 640.dp to 360.dp,
        )
        for ((w, h) in windows) {
            assertEquals("$w x $h", resolveHudLayoutMode(w, h), resolveHudLayoutMode(w, h, 1.0f))
        }
    }

    @Test
    fun layoutMode_narrowAndSplitWindowsStayBottomSheetAtEveryScale() {
        for (scale in fontScales) {
            for (w in listOf(320.dp, 340.dp, 360.dp, 393.dp, 600.dp)) {
                assertEquals("$w @ $scale", HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(w, 720.dp, scale))
            }
            // A split half that is also short; from 480 dp wide it is a phone held sideways (decision 2575).
            assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(479.dp, 360.dp, scale))
            assertEquals(HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(600.dp, 360.dp, scale))
        }
    }

    @Test
    fun layoutMode_shortLandscapeKeepsTheRailAtEveryScale() {
        for (scale in fontScales) {
            assertEquals(HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(866.dp, 393.dp, scale))
            assertEquals(HudLayoutMode.PHONE_LANDSCAPE_RAIL, resolveHudLayoutMode(740.dp, 360.dp, scale))
        }
    }

    @Test
    fun layoutMode_tabletsFallBackToTheDrawerOnlyWhenTheCardCannotHoldTheText() {
        // Big tablets keep the side card even at 2.0×.
        for (scale in fontScales) {
            assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(1480.dp, 924.dp, scale))
            assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(1024.dp, 768.dp, scale))
        }
        // Z Fold 8 Ultra inner screen (802 dp square): card up to 1.5×, drawer at 2.0×.
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(802.dp, 802.dp, 1.3f))
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(802.dp, 802.dp, 1.5f))
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(802.dp, 802.dp, 2.0f))
        // 680 dp split window: card at 1.3×, drawer from 1.5×.
        assertEquals(HudLayoutMode.TABLET_FOLDABLE_DOCK, resolveHudLayoutMode(680.dp, 720.dp, 1.3f))
        assertEquals(HudLayoutMode.NARROW_BOTTOM_SHEET, resolveHudLayoutMode(680.dp, 720.dp, 1.5f))
    }

    @Test
    fun sidePanelWidth_neverCoversMoreThanHalfTheMap() {
        val widths = listOf(680.dp, 768.dp, 802.dp, 1024.dp, 1280.dp, 1400.dp, 1480.dp)
        for (w in widths) {
            for (scale in fontScales) {
                val panel = computeSidePanelWidth(w, fontScale = scale)
                if (isLargeFontScale(scale)) {
                    assertTrue("$panel > 480 for $w @ $scale", panel <= 480.dp + 0.01.dp)
                    assertTrue("$panel > 50% of $w @ $scale", panel <= w * 0.5f + 0.01.dp)
                } else {
                    assertTrue("$panel > 380 for $w", panel <= 380.dp + 0.01.dp)
                    assertTrue("$panel > 45% of $w", panel <= w * 0.45f + 0.01.dp)
                }
                assertTrue("$panel < 220 for $w @ $scale", panel >= MIN_SIDE_PANEL_WIDTH_DP)
            }
        }
    }

    @Test
    fun sidePanelWidth_bookPostureStillAvoidsTheHingeAtLargeFont() {
        val posture = FoldPostureInfo(
            isSeparating = true,
            isBookMode = true,
            hingeBoundsLeftDp = 506.dp,
            hingeBoundsRightDp = 518.dp,
        )
        for (scale in fontScales) {
            val panel = computeSidePanelWidth(1024.dp, posture, isRtl = false, fontScale = scale)
            assertTrue("$panel @ $scale", panel <= (1024.dp - 518.dp - 24.dp) + 0.01.dp)
        }
    }

    @Test
    fun minReadableSidePanelWidth_scalesWithText() {
        assertDp(240.dp, minReadableSidePanelWidth(1.0f))
        assertDp(312.dp, minReadableSidePanelWidth(1.3f))
        assertDp(360.dp, minReadableSidePanelWidth(1.5f))
        assertDp(480.dp, minReadableSidePanelWidth(2.0f))
        assertDp(480.dp, minReadableSidePanelWidth(3.0f))
    }

    @Test
    fun phoneLandscapePanel_widensForLargeTextButLeavesTheMapMostOfTheWidth() {
        // Unchanged at 1.0.
        assertDp(296.dp, computePhoneLandscapePanelWidth(866.dp))
        assertDp(250.dp, computePhoneLandscapePanelWidth(680.dp))
        assertDp(296.dp, computePhoneLandscapePanelWidth(866.dp, 1.0f))
        // Wider from 1.3 on.
        assertDp(377.dp, computePhoneLandscapePanelWidth(866.dp, 1.3f))
        assertDp(284.dp, computePhoneLandscapePanelWidth(680.dp, 2.0f))
        for (w in listOf(680.dp, 740.dp, 866.dp, 932.dp)) {
            for (scale in fontScales) {
                val panel = computePhoneLandscapePanelWidth(w, scale)
                // card + 8 dp gap + 48 dp rail + 12 dp margin stays within 60% of the window
                assertTrue("$panel @ $w $scale", panel + 68.dp <= w * 0.6f + 0.01.dp)
                assertTrue(panel >= MIN_SIDE_PANEL_WIDTH_DP)
            }
        }
    }

    @Test
    fun panelContentWidth_subtractsCardPadding() {
        assertDp(308.dp, computePanelContentWidth(HudLayoutMode.NARROW_BOTTOM_SHEET, 360.dp, 360.dp))
        assertDp(272.dp, computePanelContentWidth(HudLayoutMode.PHONE_LANDSCAPE_RAIL, 866.dp, 296.dp))
        assertDp(354.dp, computePanelContentWidth(HudLayoutMode.TABLET_FOLDABLE_DOCK, 1280.dp, 380.dp))
        assertDp(120.dp, computePanelContentWidth(HudLayoutMode.NARROW_BOTTOM_SHEET, 100.dp, 100.dp))
    }

    // ---- narrow layout: top HUD, drawer height, dock labels

    @Test
    fun narrowTopHud_stacksForSplitWindowsAndLargeText() {
        assertEquals(NarrowTopHudLayout.STACKED, resolveNarrowTopHudLayout(320.dp, 1.0f))
        assertEquals(NarrowTopHudLayout.STACKED, resolveNarrowTopHudLayout(359.dp, 1.0f))
        assertEquals(NarrowTopHudLayout.TWO_ROW, resolveNarrowTopHudLayout(360.dp, 1.0f))
        assertEquals(NarrowTopHudLayout.TWO_ROW, resolveNarrowTopHudLayout(393.dp, 1.0f))
        assertEquals(NarrowTopHudLayout.SINGLE_ROW, resolveNarrowTopHudLayout(520.dp, 1.0f))
        assertEquals(NarrowTopHudLayout.SINGLE_ROW, resolveNarrowTopHudLayout(679.dp, 1.0f))
        for (scale in listOf(1.3f, 1.5f, 2.0f)) {
            for (w in listOf(320.dp, 360.dp, 393.dp, 600.dp, 679.dp)) {
                assertEquals("$w @ $scale", NarrowTopHudLayout.STACKED, resolveNarrowTopHudLayout(w, scale))
            }
        }
    }

    @Test
    fun narrowDrawer_ordinaryPhoneKeepsThePreviousHeight() {
        // Previous rule: min(420, max(58% height, 180)).
        for ((w, h) in listOf(393.dp to 866.dp, 412.dp to 915.dp, 360.dp to 780.dp, 600.dp to 960.dp)) {
            val legacy = minOf(420.dp, (h * 0.58f).coerceAtLeast(180.dp))
            assertDp(legacy, computeNarrowDrawerMaxHeight(w, h), "$w x $h")
        }
    }

    @Test
    fun narrowDrawer_tabletopPostureKeepsTheHingeRule() {
        val posture = FoldPostureInfo(isTabletop = true, hingeBoundsTopDp = 420.dp, hingeBoundsBottomDp = 432.dp)
        for (scale in fontScales) {
            val h = computeNarrowDrawerMaxHeight(416.dp, 860.dp, scale, posture)
            assertDp((860.dp - 432.dp - 88.dp).coerceIn(150.dp, 380.dp), h)
        }
    }

    @Test
    fun narrowDrawer_largeTextGetsMoreRoomButNeverRunsUnderTheChrome() {
        assertTrue(computeNarrowDrawerMaxHeight(393.dp, 866.dp, 1.5f) > computeNarrowDrawerMaxHeight(393.dp, 866.dp, 1.0f))
        for (scale in fontScales) {
            for ((w, h) in listOf(320.dp to 640.dp, 360.dp to 740.dp, 393.dp to 866.dp, 600.dp to 400.dp, 600.dp to 360.dp)) {
                val drawer = computeNarrowDrawerMaxHeight(w, h, scale)
                assertTrue("$drawer @ $w x $h $scale", drawer >= MIN_NARROW_DRAWER_HEIGHT_DP)
                assertTrue("$drawer @ $w x $h $scale", drawer <= 520.dp)
                // Above the minimum, the drawer leaves room for at least the 48 dp dock and the top HUD.
                if (drawer > MIN_NARROW_DRAWER_HEIGHT_DP) {
                    assertTrue("$drawer @ $w x $h $scale", drawer + 64.dp + 48.dp <= h)
                }
            }
        }
        // 360 dp-tall narrow split window: the 58% rule (208.8 dp) would run under
        // the chrome; 360 − 64 top − 84 dock − 8 = 204 dp.
        assertDp(204.dp, computeNarrowDrawerMaxHeight(600.dp, 360.dp, 1.0f))
        assertDp(MIN_NARROW_DRAWER_HEIGHT_DP, computeNarrowDrawerMaxHeight(320.dp, 300.dp, 2.0f))
    }

    @Test
    fun portraitDock_dropsLabelsOnlyWhenTheyCannotFit() {
        assertTrue(portraitDockShowsLabels(320.dp, 1.0f))
        assertTrue(portraitDockShowsLabels(393.dp, 1.3f))
        assertFalse(portraitDockShowsLabels(360.dp, 1.3f))
        assertFalse(portraitDockShowsLabels(393.dp, 1.5f))
        assertFalse(portraitDockShowsLabels(320.dp, 2.0f))
        assertTrue(portraitDockShowsLabels(679.dp, 2.0f))
    }

    // ---- landscape rail

    @Test
    fun toolRail_squeezesThenScrollsOnShortLandscapeWindows() {
        // Six 48 dp targets + five 4 dp gaps = 308 dp.
        assertDp(4.dp, computeToolRailItemSpacing(393.dp - 66.dp, 6))
        assertFalse(toolRailNeedsScroll(393.dp - 66.dp, 6))
        assertDp(4.dp, computeToolRailItemSpacing(308.dp, 6))
        // 360 dp tall: 294 dp left, gaps go, buttons still fit.
        assertDp(0.dp, computeToolRailItemSpacing(360.dp - 66.dp, 6))
        assertFalse(toolRailNeedsScroll(360.dp - 66.dp, 6))
        // 320 dp tall: even without gaps 288 > 254, so the rail scrolls.
        assertDp(0.dp, computeToolRailItemSpacing(320.dp - 66.dp, 6))
        assertTrue(toolRailNeedsScroll(320.dp - 66.dp, 6))
        // Degenerate counts never divide by zero or go negative.
        assertDp(4.dp, computeToolRailItemSpacing(48.dp, 0))
        assertTrue(SHORT_LANDSCAPE_HEIGHT_DP > 393.dp)
    }

    // ---- source guards: the fixed panels keep their 48 dp targets and large-font layouts

    private fun sourceDir(): File {
        val relative = "src/main/kotlin/io/github/a91453/railwaygame"
        val candidates = listOf(File(relative), File("app/$relative"), File("Android/app/$relative"))
        return candidates.firstOrNull { it.isDirectory }
            ?: error("Kotlin sources not found from ${File(".").absolutePath}")
    }

    private fun source(path: String): String = File(sourceDir(), path).readText()

    private val guardedFiles = listOf(
        "GameScreen.kt",
        "ui/panels/InteractivePanels.kt",
        "ui/panels/OperationalPanels.kt",
        "ui/panels/LinesPanelSections.kt",
        "ui/components/AlongComponents.kt",
        "ui/components/AlongSegmentedControl.kt",
    )

    @Test
    fun guard_noClickableModifierChainIsSizedBelow48Dp() {
        val sized = Regex("""\.(size|height|defaultMinSize\(minHeight =|heightIn\(min =)\(?\s*(\d+(?:\.\d+)?)\.dp""")
        for (path in guardedFiles) {
            val lines = source(path).lines()
            lines.forEachIndexed { index, line ->
                if (!line.contains(".clickable")) return@forEachIndexed
                // Walk back up the same modifier chain (lines starting with '.').
                var i = index - 1
                while (i >= 0 && lines[i].trimStart().startsWith(".")) {
                    sized.find(lines[i])?.let { match ->
                        val value = match.groupValues[2].toFloat()
                        if (value < 48f) {
                            fail("$path:${i + 1} clickable chain sized ${value}dp (< 48): ${lines[i].trim()}")
                        }
                    }
                    i--
                }
            }
        }
    }

    @Test
    fun guard_noTouchMinimumBelow48DpRemains() {
        val tooSmallMin = Regex("""defaultMinSize\(minHeight = (32|36|40|42|44)\.dp\)""")
        for (path in guardedFiles) {
            val text = source(path)
            assertFalse("$path still has a sub-48 dp minimum", tooSmallMin.containsMatchIn(text))
        }
        val components = source("ui/components/AlongComponents.kt")
        assertTrue(components.contains("val hitSize = touchTargetFor(tileSize)"))
        assertTrue(components.contains(".defaultMinSize(minHeight = MIN_TOUCH_TARGET_DP)"))
        assertTrue(components.contains("fun AlongTouchTargetBox("))
        assertTrue(components.contains(".sizeIn(minWidth = MIN_TOUCH_TARGET_DP, minHeight = MIN_TOUCH_TARGET_DP)"))
    }

    @Test
    fun guard_compactChipsAndSteppersUseTheTouchTargetBox() {
        val interactive = source("ui/panels/InteractivePanels.kt")
        val operational = source("ui/panels/OperationalPanels.kt")
        val screen = source("GameScreen.kt")
        fun body(text: String, fn: String): String {
            val start = text.indexOf("fun $fn(")
            assertTrue("missing $fn", start >= 0)
            val next = text.indexOf("\n@Composable", start + 1).let { if (it < 0) text.length else it }
            return text.substring(start, next)
        }
        for (fn in listOf("InteractiveFilterChip", "StepperButton")) {
            assertTrue(fn, body(interactive, fn).contains("AlongTouchTargetBox("))
        }
        for (fn in listOf("BackChip", "FilterPill")) {
            assertTrue(fn, body(operational, fn).contains("AlongTouchTargetBox("))
        }
        for (fn in listOf("SpeedChipsRow", "CameraViewModesPill", "Legacy2DFallbackPill", "TrainFollowMiniCardLeaf")) {
            assertTrue(fn, body(screen, fn).contains("AlongTouchTargetBox("))
        }
        assertTrue(body(interactive, "ActionFeedbackBanner").contains("AlongTouchTargetBox("))
        assertTrue(body(interactive, "CompactActionPill").contains("minHeight = MIN_TOUCH_TARGET_DP"))
        assertTrue(body(screen, "DockButton").contains("minHeight = MIN_TOUCH_TARGET_DP"))
    }

    /** Decision 1955: what a control shows as chosen, TalkBack says. */
    @Test
    fun guard_whatIsShownAsChosenIsSaid() {
        fun body(path: String, fn: String): String {
            val text = source(path)
            val start = text.indexOf("fun $fn(")
            assertTrue("missing $fn", start >= 0)
            val next = text.indexOf("\n@Composable", start + 1).let { if (it < 0) text.length else it }
            return text.substring(start, next)
        }
        val tile = body("ui/components/AlongComponents.kt", "AlongHudIconTile")
        assertTrue(tile.contains("isActive: Boolean? = null"))
        assertTrue(tile.contains("if (saysSelection) selected = lit"))
        val choice = body("ui/panels/InteractivePanels.kt", "RenderTierTile")
        assertTrue(choice.contains(".selectable(") && choice.contains("role = Role.RadioButton"))
        // Decision 2564: the theme, the 3D quality and the street traffic.
        val segments = body("ui/components/AlongSegmentedControl.kt", "AlongSegmentedControl")
        assertTrue(segments.contains(".selectable(") && segments.contains("role: Role = Role.RadioButton"))
        assertTrue("48 dp each way", segments.contains("val least = MIN_TOUCH_TARGET_DP.roundToPx()") && segments.contains("minHeight = least"))
        assertEquals(2, Regex("""\.selectableGroup\(\)""").findAll(body("ui/panels/InteractivePanels.kt", "AdaptiveChoiceTiles")).count())
        assertTrue(body("GameScreen.kt", "TrainListRow").contains(".semantics { selected = isFollowed }"))
        val finance = body("ui/panels/OperationalPanels.kt", "FinanceStatusPillLeaf")
        assertTrue(finance.contains("contentDescription = description") && finance.contains("selected = active"))
    }

    @Test
    fun guard_panelsReadThePolicyAndStackUnderLargeText() {
        val interactive = source("ui/panels/InteractivePanels.kt")
        val operational = source("ui/panels/OperationalPanels.kt")
        for ((name, text) in listOf("InteractivePanels" to interactive, "OperationalPanels" to operational)) {
            assertTrue(name, text.contains("rememberPanelLayoutPolicy()"))
            assertTrue(name, text.contains("policy.stackTrailingContent"))
            assertTrue(name, Regex("""maxLines = policy\.titleMaxLines""").findAll(text).count() >= 5)
        }
        assertTrue(interactive.contains("policy.stackActionButtons"))
        assertTrue(interactive.contains("policy.choiceTileColumns"))
        assertTrue(operational.contains("policy.metricColumns"))
        // The build filters wrap instead of hiding in a sideways scroll.
        assertFalse(interactive.contains("horizontalScroll"))
    }

    /** Decision 1862: the air section and the timetable card are never cut, and stack from a 1.3 font scale on. */
    @Test
    fun guard_linesPanelSectionsWrapInsteadOfBeingCut() {
        val sections = source("ui/panels/LinesPanelSections.kt")
        for (cut in listOf("maxLines", "TextOverflow", "softWrap", "horizontalScroll")) assertFalse(cut, sections.contains(cut))
        val rows = Regex("""AlongAdaptiveRow\(\n\s*stacked = (.*),""").findAll(sections).map { it.groupValues[1] }.toList()
        assertEquals(List(2) { "policy.stackTrailingContent || policy.isLargeFont" }, rows)
        // The one thing to tap is a whole row, at least 48 dp high.
        assertEquals(1, Regex("""\.clickable\(""").findAll(sections).count())
        val row = sections.substring(sections.indexOf(".fillMaxWidth()"), sections.indexOf(".clickable("))
        assertTrue(row.contains(".heightIn(min = MIN_TOUCH_TARGET_DP)"))
        // On a wide panel 1.3 alone would not stack a row, so the flag above matters.
        val wide = resolvePanelLayoutPolicy(380.dp, 1.3f)
        assertFalse(wide.stackTrailingContent)
        assertTrue(wide.isLargeFont)
    }

    @Test
    fun guard_hudHostFeedsFontScaleIntoTheLayout() {
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("resolveHudLayoutMode(maxWidth, maxHeight, fontScale)"))
        assertTrue(screen.contains("computeSidePanelWidth(maxWidth, liveFoldPosture, isRtl, fontScale)"))
        assertTrue(screen.contains("computePhoneLandscapePanelWidth(maxWidth, fontScale)"))
        assertTrue(screen.contains("LocalPanelContentWidth provides panelContentWidth"))
        assertTrue(screen.contains("computeNarrowDrawerMaxHeight(maxWidth, maxHeight, fontScale, foldPosture)"))
        assertTrue(screen.contains("computeToolRailItemSpacing(availableHeight, TRAILING_TOOL_RAIL_ITEMS)"))
        assertTrue(screen.contains("resolveNarrowTopHudLayout(maxWidth, fontScale)"))
        // Every panel host scrolls, so the last action stays reachable.
        assertTrue(Regex("""\.verticalScroll\(rememberScrollState\(\)\)""").findAll(screen).count() >= 3)
    }
}
