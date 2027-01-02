package io.github.a91453.railwaygame

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.toArgb
import io.github.a91453.railwaygame.ui.theme.AlongColors
import io.github.a91453.railwaygame.ui.theme.DaylightTransitLightColors
import io.github.a91453.railwaygame.ui.theme.GAME_MAP_COLOURS
import io.github.a91453.railwaygame.ui.theme.STRONGEST_GLASS_TINT
import io.github.a91453.railwaygame.ui.theme.SlateCockpitDarkColors
import io.github.a91453.railwaygame.ui.theme.TEXT_MIN_CONTRAST
import io.github.a91453.railwaygame.ui.theme.TransitLineColors
import io.github.a91453.railwaygame.ui.theme.contrastRatio
import io.github.a91453.railwaygame.ui.theme.inkOn
import io.github.a91453.railwaygame.ui.theme.onGlass
import io.github.a91453.railwaygame.ui.theme.overAnyMap
import io.github.a91453.railwaygame.ui.theme.overTheGamesMaps
import io.github.a91453.railwaygame.ui.theme.tagInk
import io.github.a91453.railwaygame.ui.theme.withHighContrast
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decisions 1950 and 1955: every text of the theme on what it is drawn on, at WCAG AA (4.5) in both themes. */
class AlongThemeContrastTest {
    private val palettes = listOf(SlateCockpitDarkColors, DaylightTransitLightColors)

    private fun name(c: AlongColors) = if (c.isDark) "dark" else "light"

    private fun assertReads(what: String, ink: Color, ground: Color) {
        val ratio = contrastRatio(ink, ground)
        assertTrue("$what: $ratio", ratio >= TEXT_MIN_CONTRAST)
    }

    /** The panels' surfaces, drawn whole. */
    private fun surfaces(c: AlongColors) = listOf(
        "HUD" to c.surfaceHud, "card" to c.surfaceCard, "inset" to c.surfaceInset, "chip" to c.surfaceChip,
    ).map { (name, colour) -> name to colour.copy(alpha = 1f) }

    @Test
    fun theContrastIsWcags() {
        assertEquals(21.0, contrastRatio(Color.White, Color.Black), 1e-9)
        assertEquals(1.0, contrastRatio(Color.Red, Color.Red), 1e-9)
        assertEquals(1.85, contrastRatio(Color.White, Color(0xFF45D3C0)), 0.02)
    }

    @Test
    fun theDarkTealRedAndFaintText_areTheIosAppsOwn() {
        assertEquals(Color(0xFF45D3C0), SlateCockpitDarkColors.accentTeal)
        assertEquals(Color(0xFFFF8080), SlateCockpitDarkColors.statusRed)
        assertEquals(Color(0xFF92A3B5), SlateCockpitDarkColors.textTertiary)
        assertEquals(Color(0xFF5F6790), DaylightTransitLightColors.textTertiary)
        assertEquals(SlateCockpitDarkColors.accentTeal, TransitLineColors.TrackTealDark)
        assertEquals(DaylightTransitLightColors.accentTeal, TransitLineColors.TrackTealLight)
    }

    @Test
    fun textAndStatusColours_readOnEverySurface() {
        for (c in palettes) for ((surface, ground) in surfaces(c)) {
            val inks = listOf(
                "primary" to c.textPrimary, "secondary" to c.textSecondary, "tertiary" to c.textTertiary, "teal" to c.accentTeal,
                "red" to c.statusRed, "green" to c.statusGreen, "orange" to c.statusOrange,
                "amber" to c.accentAmberText, "gold" to c.accentGoldText, "teal for tints" to c.accentTealOnTint,
            )
            for ((text, ink) in inks) assertReads("${name(c)}: $text on the $surface", ink, ground)
        }
    }

    private fun inksOnGlass(c: AlongColors) = listOf(
        "primary" to c.textPrimary, "secondary" to c.textSecondary, "tertiary" to c.textTertiary, "teal" to c.accentTeal,
        "red" to c.statusRed, "green" to c.statusGreen, "orange" to c.statusOrange,
        "amber" to c.accentAmberText, "gold" to c.accentGoldText,
    )

    /** Decisions 2564 and 2607: with high contrast, and on what is read at length, each text over the lightest and the darkest map. */
    @Test
    fun textOnTheHighContrastGlass_readsOverAnyMap() {
        for (c in palettes) for ((glass, fill) in listOf("HUD" to c.glassHudHighContrast, "card" to c.glassCardHighContrast)) {
            assertTrue("${name(c)} $glass is nearly solid", minOf(fill.top.alpha, fill.bottom.alpha) >= 0.90f)
            val inks = inksOnGlass(c)
            val grounds = fill.overAnyMap()
            assertEquals(4, grounds.size)
            for (ground in grounds) {
                for ((text, ink) in inks) assertReads("${name(c)}: $text on the $glass", ink, ground)
                // The coach's pills, a dock button, the chosen camera place.
                for (alpha in listOf(0.10f, 0.14f, 0.16f, 0.18f, 0.20f)) {
                    val tinted = c.accentTeal.copy(alpha = alpha).compositeOver(ground)
                    assertReads("${name(c)}: teal at $alpha on the $glass", c.accentTealOnTint, tinted)
                    assertReads("${name(c)}: secondary at $alpha on the $glass", c.textSecondary, tinted)
                }
            }
        }
    }

    /**
     * Decision 2607: the glass is clear in play, as iOS's (owner: never again a slab of 96 %). These
     * are its bounds: a fifth of the map at least through a pill, and a step clearer than the solid one.
     */
    @Test
    fun theGlassInPlay_isClear() {
        for (c in palettes) {
            for ((glass, fill, solid) in listOf(
                Triple("HUD", c.glassHud, c.glassHudHighContrast), Triple("card", c.glassCard, c.glassCardHighContrast),
            )) {
                val most = if (glass == "HUD") 0.81f else 0.88f
                for ((clear, full) in listOf(fill.top to solid.top, fill.bottom to solid.bottom)) {
                    assertTrue("${name(c)} $glass: ${clear.alpha}", clear.alpha in 0.60f..most)
                    assertTrue("${name(c)} $glass: ${clear.alpha} of ${full.alpha}", clear.alpha <= full.alpha - 0.08f)
                }
                assertTrue("lighter at its top", fill.top.alpha > fill.bottom.alpha)
            }
            assertTrue("a pill is clearer than a card", c.glassHud.top.alpha < c.glassCard.top.alpha)
        }
    }

    /** Decision 2607: every text on the clear glass, over the game's days and nights, in the glass's own inks. */
    @Test
    fun textOnTheClearGlass_readsOverTheGamesDaysAndNights() {
        for (c in palettes) for ((glass, fill) in listOf("HUD" to c.glassHud, "card" to c.glassCard)) {
            val on = c.onGlass(fill)
            assertEquals(fill, on.writtenOn)
            for (ground in fill.overTheGamesMaps()) {
                for ((text, ink) in inksOnGlass(on)) assertReads("${name(c)}: $text on the clear $glass", ink, ground)
                for (alpha in listOf(0.10f, 0.14f, 0.18f, STRONGEST_GLASS_TINT)) {
                    val tinted = on.accentTeal.copy(alpha = alpha).compositeOver(ground)
                    assertReads("${name(c)}: teal at $alpha on the clear $glass", on.accentTealOnTint, tinted)
                    assertReads("${name(c)}: secondary at $alpha on the clear $glass", on.textSecondary, tinted)
                }
            }
            // The clock, the sums and the names, in the plainest ink, over snow and over an unlit night as well.
            for (ground in fill.overAnyMap()) assertReads("${name(c)}: primary on the clear $glass", on.textPrimary, ground)
            // Status colours still tell good from bad.
            assertTrue("${name(c)} $glass red", on.statusRed.red > on.statusRed.green + 0.08f)
            assertTrue("${name(c)} $glass green", on.statusGreen.green > on.statusGreen.red + 0.08f)
            // What is filled with the teal keeps its label readable, and a line's tag reads on the glass.
            assertReads("${name(c)} $glass: on teal", on.onAccentTeal, on.accentTeal)
            for (tag in listOf(TransitLineColors.BannanBlue, TransitLineColors.ThsrOrange, TransitLineColors.TamsuiRed)) {
                val ink = on.tagInk(tag, alpha = 0.14f)
                for (ground in fill.overTheGamesMaps()) assertReads("${name(c)} $glass: a tag", ink, tag.copy(alpha = 0.14f).compositeOver(ground))
            }
        }
    }

    /** Decision 2607: those days and nights are the ones `PhotoLighting3D` lights the scene with. */
    @Test
    fun theGamesMapColours_areItsOwnSkiesAndGrounds() {
        val lighting = StringsAndWiringTestSources.source("PhotoLighting3D.kt")
        for (colour in GAME_MAP_COLOURS) {
            val hex = "0x%06X".format(colour.toArgb() and 0xFFFFFF)
            assertTrue(hex, lighting.contains(hex))
        }
    }

    /** Decision 2607: asking the system for more contrast gives the nearly solid glass, and leaves the inks alone. */
    @Test
    fun highContrast_turnsTheGlassSolid() {
        assertFalse(AndroidContrastPolicy.wantsHighContrast(0f, highContrastText = false))
        assertFalse("less contrast than usual", AndroidContrastPolicy.wantsHighContrast(-1f, highContrastText = false))
        assertTrue("medium", AndroidContrastPolicy.wantsHighContrast(0.5f, highContrastText = false))
        assertTrue("high", AndroidContrastPolicy.wantsHighContrast(1f, highContrastText = false))
        assertTrue(AndroidContrastPolicy.wantsHighContrast(0f, highContrastText = true))
        for (c in palettes) {
            val solid = c.withHighContrast()
            assertEquals(c.glassHudHighContrast, solid.glassHud)
            assertEquals(c.glassCardHighContrast, solid.glassCard)
            assertEquals(solid.copy(writtenOn = solid.glassHud), solid.onGlass(solid.glassHud))
        }
        assertTrue(StringsAndWiringTestSources.source("MainActivity.kt").contains("AndroidContrastPolicy.watch(this)"))
        val theme = StringsAndWiringTestSources.source("ui/theme/AlongTheme.kt")
        assertTrue(theme.contains("AndroidContrastPolicy.highContrast.collectAsState()"))
        // A panel or a dialog is read: solid unless it asks to be seen through.
        val components = StringsAndWiringTestSources.source("ui/components/AlongComponents.kt")
        assertTrue(components.contains("isSeeThrough: Boolean = false,"))
        assertTrue(components.contains("if (isSeeThrough) AlongTheme.colors.glassCard else AlongTheme.colors.glassCardHighContrast"))
    }

    /** Decision 2564: the place's name and the map's credit, written on the map. */
    @Test
    fun theMapsCredit_readsOverAnyMap() {
        for (c in palettes) for (map in listOf(Color.White, Color.Black)) {
            val ground = c.mapCaption.compositeOver(map)
            assertReads("${name(c)}: credit", c.textSecondary, ground)
            assertReads("${name(c)}: place", c.textPrimary, ground)
        }
    }

    /** Decision 2564: the chosen segment's label, whatever colour a line gives it, and the others'. */
    @Test
    fun aSegmentsLabel_reads() {
        for (c in palettes) {
            val thumb = (if (c.isDark) c.surfaceChip else c.surfaceCard).copy(alpha = 1f)
            for (r in 0..255 step 51) for (g in 0..255 step 51) for (b in 0..255 step 51) {
                assertReads("${name(c)} $r $g $b", c.tagInk(Color(r, g, b), alpha = 0f), thumb)
            }
            assertEquals("teal is left as it is", c.accentTeal, c.tagInk(c.accentTeal, alpha = 0f))
            assertReads("${name(c)}: not chosen", c.textSecondary, c.surfaceInset)
        }
    }

    @Test
    fun buttonsAndStatusBadges_read() {
        for (c in palettes) {
            assertReads("${name(c)}: on teal", c.onAccentTeal, c.accentTeal)
            assertReads("${name(c)}: on gold", c.onAccentGoldCta, c.accentGoldCta)
            assertReads("${name(c)}: on amber", c.onAccentAmber, c.accentAmber)
            assertReads("${name(c)}: red badge", c.statusRed, c.statusRedBg)
            assertReads("${name(c)}: green badge", c.statusGreen, c.statusGreenBg)
            assertReads("${name(c)}: orange badge", c.statusOrange, c.statusOrangeBg)
            assertReads("${name(c)}: a count on red", inkOn(c.statusRed), c.statusRed)
        }
    }

    @Test
    fun aRowTintedAsChosen_isStillRead() {
        for (c in palettes) for (ground in listOf(c.surfaceCard, c.surfaceInset)) {
            // The camera's places and the followed train: GameScreen's strongest tint of a row with text.
            val tinted = c.accentTeal.copy(alpha = 0.16f).compositeOver(ground.copy(alpha = 1f))
            assertReads("${name(c)}: secondary", c.textSecondary, tinted)
            assertReads("${name(c)}: primary", c.textPrimary, tinted)
        }
        // Teal on its own tint, the switches' and the dock's strongest.
        for (c in palettes) for ((surface, ground) in surfaces(c).take(3)) {
            for (alpha in listOf(0.08f, 0.14f, 0.16f, 0.18f, 0.20f)) {
                val tinted = c.accentTeal.copy(alpha = alpha).compositeOver(ground)
                assertReads("${name(c)}: teal at $alpha on the $surface", c.accentTealOnTint, tinted)
            }
        }
    }

    /** Decision 1955: the light theme's amber, gold and tinted teal, and the dark theme's as they were. */
    @Test
    fun theLightThemesAmberGoldAndTintedTeal_areDeepened_andTheDarkOnesKept() {
        val dark = SlateCockpitDarkColors
        assertEquals(dark.accentAmber, dark.accentAmberText)
        assertEquals(dark.accentGoldCta, dark.accentGoldText)
        assertEquals(dark.accentTeal, dark.accentTealOnTint)

        val light = DaylightTransitLightColors
        assertEquals("the fills stay as they were", Color(0xFFFFC86B), light.accentAmber)
        assertEquals("the fills stay as they were", Color(0xFFD49B00), light.accentGoldCta)
        for (ink in listOf(light.accentAmberText, light.accentGoldText)) {
            assertTrue("still warm: $ink", ink.red > ink.green && ink.green > ink.blue + 0.3f)
        }
        // The LED board's chosen direction: its text on the amber tint.
        for (c in palettes) for ((surface, ground) in surfaces(c)) {
            val chosen = c.accentAmber.copy(alpha = 0.2f).compositeOver(ground)
            assertReads("${name(c)}: chosen direction on the $surface", c.textPrimary, chosen)
        }
    }

    @Test
    fun theFinancePill_isRead_whileItsPanelIsOpen() {
        for (c in palettes) {
            val hud = c.surfaceHud.copy(alpha = 1f)
            for (alpha in listOf(0.08f, if (c.isDark) 0.16f else 0.12f)) {
                val pill = c.accentTeal.copy(alpha = alpha).compositeOver(hud)
                val inks = listOf(
                    "unlimited" to c.accentTealOnTint, "in the black" to c.statusGreen,
                    "in the red" to c.statusRed, "lines and stations" to c.textSecondary,
                )
                for ((text, ink) in inks) assertReads("${name(c)}: $text at $alpha", ink, pill)
            }
        }
    }

    /** Amber and gold are fills: as the colour of a text or a glyph they do not read on the light surfaces. */
    @Test
    fun noTextIsInTheAmberOrGoldOfAFill() {
        val ui = StringsAndWiringTestSources.mainDir().resolve("kotlin/io/github/a91453/railwaygame")
        val offenders = ui.walkTopDown()
            .filter { it.extension == "kt" && !it.path.contains("/mockups/") }
            .flatMap { file -> file.readLines().mapIndexed { i, line -> Triple(file.name, i + 1, line.trim()) } }
            .filter { (_, _, line) -> Regex("""\bc\.(accentAmber|accentGoldCta)\b""").containsMatchIn(line) }
            .map { "${it.first}: ${it.third}" }
            .toList()
        val fills = setOf(
            // The station cutaway's lamps, the board's chosen direction, a train's dot on the line, the CTA.
            "StationCutawayScreen.kt: light = c.accentAmber.toArgb() and 0xFFFFFF,",
            "OperationalAdvisorCards.kt: .background(if (selected) c.accentAmber.copy(alpha = 0.2f) else c.surfaceChip, shape)",
            "OperationalPanels.kt: color = if (hasTrain) c.accentGoldCta else accent,",
            "AlongComponents.kt: CtaStyle.GOLD -> Triple(c.accentGoldCta, c.onAccentGoldCta, c.accentGoldCta)",
            // The hub's ring among the leader pins, and the preview backdrop's drawing.
            "LeaderPins3DOverlay.kt: val hubRing = c.accentGoldCta",
            "TaiwanMapBackdrop.kt: drawCircle(c.accentGoldCta, radius = 10f, center = pStart)",
            "TaiwanMapBackdrop.kt: drawLine(c.accentAmber, Offset(tx, h * 0.25f), Offset(tx, h * 0.19f), 3f)",
            // Decision 2329: a stamp's emblem, edged in the frame's ink, or a line on a fill of that ink.
            "RailPassportPage.kt: RailPassportStampEmblem.Tone.GOLD_FILL -> c.accentAmber",
            // Decision 2405: the brake notches of the handle, lettered in inkOn of it.
            "ManualDriveOverlay.kt: return if (notch.isEmergency) c.statusRed else if (notch.step > 0) c.accentTeal else if (notch.step < 0) c.accentAmber else c.surfaceChip",
        )
        assertEquals("use accentAmberText or accentGoldText", fills.sorted(), offenders.sorted())
    }

    @Test
    fun aLinesCode_readsOnAnyLineColour() {
        // Every colour a line could have, a step of 15 a channel, and the colours the app names.
        for (r in 0..255 step 15) for (g in 0..255 step 15) for (b in 0..255 step 15) {
            val fill = Color(r, g, b)
            assertReads("$r $g $b", inkOn(fill), fill)
        }
        assertEquals("white is kept where it reads", Color.White, inkOn(TransitLineColors.BannanBlue))
        assertEquals(Color.Black, inkOn(TransitLineColors.ThsrOrange))
        assertEquals(Color.Black, inkOn(SlateCockpitDarkColors.accentTeal))
    }

    @Test
    fun aTagInItsLinesColour_readsOnItsTint() {
        for (c in palettes) for (alpha in listOf(0.14f, 0.24f)) {
            for (r in 0..255 step 51) for (g in 0..255 step 51) for (b in 0..255 step 51) {
                val tint = Color(r, g, b)
                val ink = c.tagInk(tint, alpha)
                for ((surface, ground) in surfaces(c).drop(1)) {
                    assertReads("${name(c)} $r $g $b at $alpha on the $surface", ink, tint.copy(alpha = alpha).compositeOver(ground))
                }
            }
            assertEquals("one that reads is left as it is", c.textPrimary, c.tagInk(c.accentTeal, alpha, ink = c.textPrimary))
        }
    }

    @Test
    fun noTextIsWhiteWhateverIsUnderIt() {
        val ui = StringsAndWiringTestSources.mainDir().resolve("kotlin/io/github/a91453/railwaygame")
        val offenders = ui.walkTopDown()
            .filter { it.extension == "kt" && !it.path.contains("/mockups/") }
            .flatMap { file -> file.readLines().mapIndexed { i, line -> Triple(file.name, i + 1, line.trim()) } }
            .filter { (_, _, line) -> Regex("""\b(color|tint) = .*Color\.White""").containsMatchIn(line) }
            .map { "${it.first}:${it.second} ${it.third}" }
            .toList()
        assertEquals("use the theme's on-colour or inkOn", emptyList<String>(), offenders)
    }
}
