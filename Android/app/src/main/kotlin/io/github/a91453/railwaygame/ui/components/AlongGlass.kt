package io.github.a91453.railwaygame.ui.components

import android.graphics.Paint
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Dp
import io.github.a91453.railwaygame.ui.theme.AlongGlassFill
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/** How far down a glass surface the light of its upper edge reaches. */
private const val HIGHLIGHT_REACH = 0.45f

/** The light that comes back along the lower edge, of the upper one's. */
private const val LOWER_LIGHT = 0.30f
private const val SHADOW_ALPHA = 0.28f

/**
 * Decision 2564: a glass surface like the iOS app's, without the blur: the map is a SurfaceView,
 * which Compose cannot blur. A soft shadow, a see-through [fill], a hairline edge, and inside it a
 * line of light, strongest at the top and back again faintly at the bottom (decision 2607).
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
    val light = remember(c.glassHighlight) {
        Brush.verticalGradient(
            0f to c.glassHighlight,
            HIGHLIGHT_REACH to c.glassHighlight.copy(alpha = 0f),
            1f to c.glassHighlight.copy(alpha = c.glassHighlight.alpha * LOWER_LIGHT),
        )
    }
    return this
        .softShadow(shape, elevation, if (c.isDark) Color.Black else c.textPrimary)
        .background(body, shape)
        // The edge is drawn after the light, over its outer part.
        .border(borderWidth, borderColor, shape)
        .border(borderWidth + AlongTheme.dimens.hairline, light, shape)
}

/**
 * Decision 2607: a shadow round [shape] and none under it. The platform's elevation shadow is also
 * drawn under a see-through surface, where it would show as a dark patch in the glass.
 */
private fun Modifier.softShadow(shape: Shape, elevation: Dp, colour: Color): Modifier = drawWithCache {
    val outline = Path().apply { addOutline(shape.createOutline(size, layoutDirection, this@drawWithCache)) }
    val framed = outline.asAndroidPath()
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        setShadowLayer(elevation.toPx() * 1.5f, 0f, elevation.toPx() * 0.4f, colour.copy(alpha = SHADOW_ALPHA).toArgb())
    }
    onDrawBehind {
        clipPath(outline, ClipOp.Difference) { drawIntoCanvas { it.nativeCanvas.drawPath(framed, paint) } }
    }
}
