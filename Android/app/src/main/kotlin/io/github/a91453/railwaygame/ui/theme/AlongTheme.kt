package io.github.a91453.railwaygame.ui.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.AndroidContrastPolicy
import io.github.a91453.railwaygame.AndroidMotionPolicy
import io.github.a91453.railwaygame.LocalReduceMotion
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP

/** Decision 2564: the fill of a surface floating over the map, from its top to its bottom. */
@Immutable
data class AlongGlassFill(val top: Color, val bottom: Color) {
    constructor(flat: Color) : this(flat, flat)
}

/**
 * Color tokens bridging a deep slate cockpit hierarchy (#0A121A-#182B3E)
 * with AlongTheLine's signature railway identity (navy #262C57, teal #0D766A/#45D3C0,
 * warm station gold #FFC86B, and warm daylight paper #EEF1F6/#FAFBFD).
 *
 * Semantic discipline:
 * - Gold (accentGoldCta): strictly primary action CTAs and active construction mode.
 * - Railway Teal (accentTeal): selected states, active tab underlines, and focused toggles.
 *
 * Decision 1950: the teal, the red and the faintest text are the iOS app's (decision 1945), so
 * text of every token reads at WCAG AA on the surfaces it is drawn on (AlongThemeContrastTest).
 *
 * Decision 1955: amber and gold are fills. Text in them takes [AlongColors.accentAmberText] or
 * [AlongColors.accentGoldText], and teal on a teal tint takes [AlongColors.accentTealOnTint]; the
 * dark theme's are the fills themselves, the light theme's are deep enough to read on paper.
 *
 * Decision 2564: what floats over the map is filled with [AlongColors.glassHud] or
 * [AlongColors.glassCard], lighter at its top. The map is not blurred: a SurfaceView cannot be.
 * [AlongColors.surfaceHud] and [AlongColors.surfaceCard] stay iOS's.
 *
 * Decision 2607: the glass is clear, a fifth to a third of the map, as iOS's Liquid Glass. Its text
 * is in [onGlass]'s inks, which read over the game's own days and nights. [glassHudHighContrast] and
 * [glassCardHighContrast] are nearly solid: text of every token reads on them over a white and over a
 * black map. They are for what is read at length, and for all glass when the player asks the system
 * for more contrast ([withHighContrast], [AndroidContrastPolicy]).
 */
@Immutable
data class AlongColors(
    val isDark: Boolean,
    val canvasBackdrop: Color,
    val surfaceHud: Color,
    val surfaceCard: Color,
    val glassHud: AlongGlassFill,
    val glassCard: AlongGlassFill,
    val glassHudHighContrast: AlongGlassFill,
    val glassCardHighContrast: AlongGlassFill,
    /** The light along a glass surface's edge, strongest at its top. */
    val glassHighlight: Color,
    /** Under a small line of [textSecondary] or [textPrimary] written on the map itself. */
    val mapCaption: Color,
    val surfaceInset: Color,
    val surfaceChip: Color,
    val borderSubtle: Color,
    val borderStrong: Color,
    val divider: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    val accentTeal: Color,
    val onAccentTeal: Color,
    val accentTealOnTint: Color,
    val accentAmber: Color,
    val onAccentAmber: Color,
    val accentAmberText: Color,
    val accentGoldCta: Color,
    val onAccentGoldCta: Color,
    val accentGoldText: Color,
    val statusGreen: Color,
    val statusGreenBg: Color,
    val statusRed: Color,
    val statusRedBg: Color,
    val statusOrange: Color,
    val statusOrangeBg: Color,
    val badgeStationGold: Color,
    val badgeStationInk: Color,
    /** The clear glass this palette's text is written on ([onGlass]); none for the solid surfaces. */
    val writtenOn: AlongGlassFill? = null,
)

val SlateCockpitDarkColors = AlongColors(
    isDark = true,
    canvasBackdrop = Color(0xFF0A121A),
    surfaceHud = Color(0xF5111F2C),
    surfaceCard = Color(0xFC111F2C),
    glassHud = AlongGlassFill(top = Color(0xBA182938), bottom = Color(0xB2111F2C)),
    glassCard = AlongGlassFill(top = Color(0xD6182938), bottom = Color(0xCC111F2C)),
    glassHudHighContrast = AlongGlassFill(top = Color(0xF4182938), bottom = Color(0xE8111F2C)),
    glassCardHighContrast = AlongGlassFill(top = Color(0xF5182938), bottom = Color(0xF0111F2C)),
    glassHighlight = Color(0x66FFFFFF),
    mapCaption = Color(0xBF111F2C),
    surfaceInset = Color(0xFF182B3E),
    surfaceChip = Color(0xFF22384E),
    borderSubtle = Color(0x99465565),
    borderStrong = Color(0xFF5E6F80),
    divider = Color(0x66465565),
    textPrimary = Color(0xFFFFFFFF),
    textSecondary = Color(0xFFD3DEE9),
    textTertiary = Color(0xFF92A3B5),
    accentTeal = Color(0xFF45D3C0),
    onAccentTeal = Color(0xFF0A121A),
    accentTealOnTint = Color(0xFF45D3C0),
    accentAmber = Color(0xFFFFC86B),
    onAccentAmber = Color(0xFF111F2C),
    accentAmberText = Color(0xFFFFC86B),
    accentGoldCta = Color(0xFFE9BB00),
    onAccentGoldCta = Color(0xFF0D1822),
    accentGoldText = Color(0xFFE9BB00),
    statusGreen = Color(0xFF60DC99),
    statusGreenBg = Color(0xFF105B33),
    statusRed = Color(0xFFFF8080),
    statusRedBg = Color(0xFF6B1E22),
    statusOrange = Color(0xFFFEBB7E),
    statusOrangeBg = Color(0xFF5A3718),
    badgeStationGold = Color(0xFFFFC86B),
    badgeStationInk = Color(0xFF262C57),
)

val DaylightTransitLightColors = AlongColors(
    isDark = false,
    canvasBackdrop = Color(0xFFEEF1F6),
    surfaceHud = Color(0xFAFAFBFD),
    surfaceCard = Color(0xFFFAFBFD),
    glassHud = AlongGlassFill(top = Color(0xCCFFFFFF), bottom = Color(0xC0FAFBFD)),
    glassCard = AlongGlassFill(top = Color(0xDEFFFFFF), bottom = Color(0xD4FAFBFD)),
    glassHudHighContrast = AlongGlassFill(top = Color(0xF2FFFFFF), bottom = Color(0xEEFAFBFD)),
    glassCardHighContrast = AlongGlassFill(top = Color(0xF8FFFFFF), bottom = Color(0xF5FAFBFD)),
    glassHighlight = Color(0xFFFFFFFF),
    mapCaption = Color(0xD1FAFBFD),
    surfaceInset = Color(0xFFF2F5FA),
    surfaceChip = Color(0xFFE6EBF3),
    borderSubtle = Color(0xFFD5DCE6),
    borderStrong = Color(0xFFB7C3D4),
    divider = Color(0xFFE0E6EE),
    textPrimary = Color(0xFF262C57),
    textSecondary = Color(0xFF4A517B),
    textTertiary = Color(0xFF5F6790),
    accentTeal = Color(0xFF0D766A),
    onAccentTeal = Color(0xFFFFFFFF),
    accentTealOnTint = Color(0xFF095E54),
    accentAmber = Color(0xFFFFC86B),
    onAccentAmber = Color(0xFF262C57),
    accentAmberText = Color(0xFF8A5A00),
    accentGoldCta = Color(0xFFD49B00),
    onAccentGoldCta = Color(0xFF181E38),
    accentGoldText = Color(0xFF7A5C00),
    statusGreen = Color(0xFF1E7334),
    statusGreenBg = Color(0xFFDDF5E4),
    statusRed = Color(0xFFC62828),
    statusRedBg = Color(0xFFFDE5E5),
    statusOrange = Color(0xFF9A5200),
    statusOrangeBg = Color(0xFFFFEBD6),
    badgeStationGold = Color(0xFFFFC86B),
    badgeStationInk = Color(0xFF262C57),
)

/** Standard Taiwan rail network brand accents used in badges and map tracks. */
object TransitLineColors {
    val AirportPurple = Color(0xFF8E44AD)
    val BannanBlue = Color(0xFF0070BD)
    val TamsuiRed = Color(0xFFD92B3A)
    val SongshanGreen = Color(0xFF008659)
    val TraNavy = Color(0xFF2A589C)
    val ThsrOrange = Color(0xFFEB6834)
    val TrackTealDark = Color(0xFF45D3C0)
    val TrackTealLight = Color(0xFF0D766A)
}

@Immutable
data class AlongTypography(
    val hudClock: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 14.sp,
        lineHeight = 18.sp,
        fontFeatureSettings = "tnum",
    ),
    val panelTitle: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 17.sp,
        lineHeight = 22.sp,
    ),
    val cardTitle: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 14.sp,
        lineHeight = 19.sp,
    ),
    val metricValue: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Bold,
        fontSize = 14.sp,
        lineHeight = 18.sp,
        fontFeatureSettings = "tnum",
    ),
    val metricValueLarge: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.ExtraBold,
        fontSize = 18.sp,
        lineHeight = 22.sp,
        fontFeatureSettings = "tnum",
    ),
    val bodyCompact: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 12.sp,
        lineHeight = 16.sp,
        fontFeatureSettings = "tnum",
    ),
    val microLabel: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.Medium,
        fontSize = 10.sp,
        lineHeight = 13.sp,
        letterSpacing = 0.25.sp,
    ),
    val chipLabel: TextStyle = TextStyle(
        fontFamily = FontFamily.SansSerif,
        fontWeight = FontWeight.SemiBold,
        fontSize = 11.sp,
        lineHeight = 14.sp,
        fontFeatureSettings = "tnum",
    ),
)

@Immutable
data class AlongDimens(
    val cornerCard: Dp = 16.dp,
    val cornerControl: Dp = 12.dp,
    val cornerChip: Dp = 8.dp,
    val touchTargetMin: Dp = MIN_TOUCH_TARGET_DP,
    val hudEdgePadding: Dp = 12.dp,
    /** The edge of a glass surface. */
    val hairline: Dp = 1.dp,
)

private val LocalAlongColors = staticCompositionLocalOf { SlateCockpitDarkColors }
private val LocalColorsOnHudGlass = staticCompositionLocalOf { SlateCockpitDarkColors }
private val LocalColorsOnCardGlass = staticCompositionLocalOf { SlateCockpitDarkColors }
private val LocalAlongTypography = staticCompositionLocalOf { AlongTypography() }
private val LocalAlongDimens = staticCompositionLocalOf { AlongDimens() }

object AlongTheme {
    val colors: AlongColors
        @Composable
        @ReadOnlyComposable
        get() = LocalAlongColors.current

    /** Decision 2607: for text on a pill of [AlongColors.glassHud]; inside an `AlongHudPill` [colors] is this. */
    val colorsOnHudGlass: AlongColors
        @Composable
        @ReadOnlyComposable
        get() = LocalColorsOnHudGlass.current

    /** For text on a see-through card of [AlongColors.glassCard]; inside one [colors] is this. */
    val colorsOnCardGlass: AlongColors
        @Composable
        @ReadOnlyComposable
        get() = LocalColorsOnCardGlass.current

    val typography: AlongTypography
        @Composable
        @ReadOnlyComposable
        get() = LocalAlongTypography.current

    val dimens: AlongDimens
        @Composable
        @ReadOnlyComposable
        get() = LocalAlongDimens.current
}

/** [content] with [colors] as its [AlongTheme.colors]: a glass surface's own inks. */
@Composable
internal fun WithAlongColors(colors: AlongColors, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalAlongColors provides colors, content = content)
}

/** Provides AlongTheLine design tokens in either Dark Cockpit or Daylight Transit theme. */
@Composable
fun AlongTheme(
    darkTheme: Boolean = true,
    content: @Composable () -> Unit,
) {
    val highContrast by AndroidContrastPolicy.highContrast.collectAsState()
    val colors = remember(darkTheme, highContrast) {
        (if (darkTheme) SlateCockpitDarkColors else DaylightTransitLightColors).let { if (highContrast) it.withHighContrast() else it }
    }
    val onHudGlass = remember(colors) { colors.onGlass(colors.glassHud) }
    val onCardGlass = remember(colors) { colors.onGlass(colors.glassCard) }
    val reduceMotion by AndroidMotionPolicy.reduceMotion.collectAsState()
    CompositionLocalProvider(
        LocalAlongColors provides colors,
        LocalColorsOnHudGlass provides onHudGlass,
        LocalColorsOnCardGlass provides onCardGlass,
        LocalAlongTypography provides AlongTypography(),
        LocalAlongDimens provides AlongDimens(),
        LocalReduceMotion provides reduceMotion,
        content = content,
    )
}
