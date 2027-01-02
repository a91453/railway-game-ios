package io.github.a91453.railwaygame.ui.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.toArgb
import io.github.a91453.railwaygame.relativeLuminance

// Decision 1950: text on a fill that no token names (a line's own colour, a
// tag tinted with one) reads at WCAG AA in both themes.

/** WCAG AA for text of any size the app uses. */
const val TEXT_MIN_CONTRAST = 4.5

/** The WCAG contrast of two opaque colours, 1 to 21. */
fun contrastRatio(a: Color, b: Color): Double {
    val first = relativeLuminance(a.toArgb() and 0xFFFFFF)
    val second = relativeLuminance(b.toArgb() and 0xFFFFFF)
    return (maxOf(first, second) + 0.05) / (minOf(first, second) + 0.05)
}

/**
 * The ink for text on [fill]: white where it reads, else black, which then
 * always does (one of the two has at least 4.58 on any colour, the iOS app's
 * `ContrastingMark`).
 */
fun inkOn(fill: Color): Color =
    if (contrastRatio(Color.White, fill) >= TEXT_MIN_CONTRAST) Color.White else Color.Black

/** Decision 2564: what the glass looks like over the lightest and the darkest map, at its top and its bottom. */
fun AlongGlassFill.overAnyMap(): List<Color> =
    listOf(top, bottom).flatMap { fill -> listOf(Color.White, Color.Black).map { map -> fill.compositeOver(map) } }

/**
 * Decision 2607: what the map is under the glass in play, day and night: the sky overhead, the sky
 * at the horizon and the ground, at midnight, dawn, noon, the afternoon and dusk, as
 * `PhotoLighting3D` lights the same scene.
 */
val GAME_MAP_COLOURS: List<Color> = listOf(
    0x06141C, 0x163742, 0x2C4A52,
    0x6F89B3, 0xF0C1A0, 0x958071,
    0x78A5D6, 0xDDE6E8, 0xA79987,
    0x86A9CF, 0xF4D4AC, 0xC39F80,
    0x38466E, 0xD88A74, 0x5F5F74,
).map { Color(0xFF000000L or it.toLong()) }

/** What the glass looks like over each of [GAME_MAP_COLOURS], at its top and its bottom. */
fun AlongGlassFill.overTheGamesMaps(): List<Color> =
    listOf(top, bottom).flatMap { fill -> GAME_MAP_COLOURS.map { map -> fill.compositeOver(map) } }

/** The strongest teal a chosen chip or button on the glass is tinted with. */
const val STRONGEST_GLASS_TINT = 0.20f

/** The nearly solid glass in place of the clear one, for a player who asks the system for more contrast. */
fun AlongColors.withHighContrast(): AlongColors = copy(glassHud = glassHudHighContrast, glassCard = glassCardHighContrast)

/**
 * Decision 2607: the palette for text on the clear glass [fill]. Each ink is itself where it reads at
 * [TEXT_MIN_CONTRAST] over all of [GAME_MAP_COLOURS], else a step at a time toward white (dark theme)
 * or black (light) until it does, so the glass can stay clear. Fills, borders and the amber and gold
 * of the buttons stay as they are.
 */
fun AlongColors.onGlass(fill: AlongGlassFill): AlongColors {
    val plain = fill.overTheGamesMaps()
    val end = if (isDark) Color.White else Color.Black
    fun read(ink: Color, grounds: List<Color> = plain): Color =
        (0..20).map { lerp(ink, end, it / 20f) }.firstOrNull { shade -> grounds.all { contrastRatio(shade, it) >= TEXT_MIN_CONTRAST } } ?: end
    val teal = read(accentTeal)
    val tinted = plain + plain.map { teal.copy(alpha = STRONGEST_GLASS_TINT).compositeOver(it) }
    return copy(
        textPrimary = read(textPrimary, tinted),
        textSecondary = read(textSecondary, tinted),
        textTertiary = read(textTertiary),
        accentTeal = teal,
        accentTealOnTint = read(accentTealOnTint, tinted),
        accentAmberText = read(accentAmberText),
        accentGoldText = read(accentGoldText),
        statusGreen = read(statusGreen),
        statusRed = read(statusRed),
        statusOrange = read(statusOrange),
        writtenOn = fill,
    )
}

/**
 * [ink] for a tag filled with [tint] at [alpha] on any of the panels'
 * surfaces, and on the clear glass this palette is for: itself where it reads
 * on all of them, else a step at a time toward white (dark theme) or black
 * (light) until it does.
 */
fun AlongColors.tagInk(tint: Color, alpha: Float, ink: Color = tint): Color {
    val grounds = (listOf(surfaceCard, surfaceInset, surfaceChip).map { it.copy(alpha = 1f) } +
        glassCardHighContrast.overAnyMap() + writtenOn?.overTheGamesMaps().orEmpty())
        .map { tint.copy(alpha = alpha).compositeOver(it) }
    val end = if (isDark) Color.White else Color.Black
    return (0..10).map { lerp(ink, end, it / 10f) }
        .firstOrNull { shade -> grounds.all { contrastRatio(shade, it) >= TEXT_MIN_CONTRAST } }
        ?: end
}
