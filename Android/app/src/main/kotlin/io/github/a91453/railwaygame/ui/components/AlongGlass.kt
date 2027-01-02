package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.Dp
import io.github.a91453.railwaygame.ui.theme.AlongGlassFill
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/** How far down a glass surface the light of its upper edge reaches. */
private const val HIGHLIGHT_REACH = 0.45f

/**
 * Decision 2564: a glass surface like the iOS app's, without the blur: the map is a SurfaceView,
 * which Compose cannot blur. A soft shadow, a slightly see-through [fill], a hairline edge, and
 * inside it a line of light fading down from the top. Gradients only, so it costs no more per
 * frame than a plain card, in the low-power mode too.
 */
@Composable
fun Modifier.alongGlass(
    shape: Shape,
    fill: AlongGlassFill,
    elevation: Dp,
    borderColor: Color = AlongTheme.colors.borderSubtle,
    borderWidth: Dp = AlongTheme.dimens.hairline,
): Modifier {
    val c = AlongTheme.colors
    val body = remember(fill) { Brush.verticalGradient(listOf(fill.top, fill.bottom)) }
    val light = remember(c) { Brush.verticalGradient(0f to c.glassHighlight, HIGHLIGHT_REACH to c.glassHighlight.copy(alpha = 0f)) }
    val shade = if (c.isDark) Color.Black else c.textPrimary
    return this
        .shadow(elevation, shape, clip = false, ambientColor = shade, spotColor = shade)
        .background(body, shape)
        // The edge is drawn after the light, over its outer part.
        .border(borderWidth, borderColor, shape)
        .border(borderWidth + AlongTheme.dimens.hairline, light, shape)
}
