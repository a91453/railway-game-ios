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
 * [ink] for a tag filled with [tint] at [alpha] on any of the panels'
 * surfaces: itself where it reads on all of them, else a step at a time
 * toward white (dark theme) or black (light) until it does.
 */
fun AlongColors.tagInk(tint: Color, alpha: Float, ink: Color = tint): Color {
    val grounds = (listOf(surfaceCard, surfaceInset, surfaceChip).map { it.copy(alpha = 1f) } + glassCard.overAnyMap())
        .map { tint.copy(alpha = alpha).compositeOver(it) }
    val end = if (isDark) Color.White else Color.Black
    return (0..10).map { lerp(ink, end, it / 10f) }
        .firstOrNull { shade -> grounds.all { contrastRatio(shade, it) >= TEXT_MIN_CONTRAST } }
        ?: end
}
