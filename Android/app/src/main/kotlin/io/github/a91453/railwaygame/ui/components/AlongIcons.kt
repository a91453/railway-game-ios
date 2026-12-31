package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Crisp geometric transit and HUD glyphs using clean 2dp-proportioned line strokes. */
enum class AlongGlyph {
    Menu,
    Train,
    Lines,
    Station,
    Timetable,
    Build,
    Fleet,
    Layers,
    Camera3D,
    Target,
    Eye,
    Bell,
    Settings,
    Undo,
    Play,
    Pause,
    Close,
    Check,
    ChevronRight,
    MapPin,

    /** Decision 2314: the sights, iOS's `star.fill`. */
    Star,
    Wrench,
    Bus,
    Elevation,
    Spark,
    Expand,
    Shrink,
    WholeView,
    Plus,
    Minus,
    People,

    /** Decision 2325: the photo mode, iOS's `camera.fill`. */
    PhotoCamera,

    /** Decision 2333: the photo mode's composition lines, iOS's `squareshape.split.3x3`. */
    PhotoGrid,

    /** Decision 2504: triangular warning sign, iOS's `MapGlyph.warning`. */
    Warning,
}

@Composable
fun AlongGlyphIcon(
    glyph: AlongGlyph,
    tint: Color,
    modifier: Modifier = Modifier,
    size: Dp = 18.dp,
) {
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val strokeWidth = w * 0.105f
        val stroke = Stroke(width = strokeWidth, cap = StrokeCap.Round, join = StrokeJoin.Round)

        when (glyph) {
            AlongGlyph.Menu -> {
                for (y in listOf(0.26f, 0.50f, 0.74f)) {
                    drawLine(tint, Offset(w * 0.18f, h * y), Offset(w * 0.82f, h * y), strokeWidth, StrokeCap.Round)
                }
            }
            AlongGlyph.Train -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.24f, h * 0.14f),
                    size = Size(w * 0.52f, h * 0.58f),
                    cornerRadius = CornerRadius(w * 0.14f, w * 0.14f),
                    style = stroke,
                )
                drawLine(tint, Offset(w * 0.26f, h * 0.44f), Offset(w * 0.74f, h * 0.44f), strokeWidth * 0.85f)
                drawCircle(tint, radius = w * 0.055f, center = Offset(w * 0.37f, h * 0.58f))
                drawCircle(tint, radius = w * 0.055f, center = Offset(w * 0.63f, h * 0.58f))
                drawLine(tint, Offset(w * 0.34f, h * 0.72f), Offset(w * 0.24f, h * 0.88f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.66f, h * 0.72f), Offset(w * 0.76f, h * 0.88f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Lines -> {
                val p = Path().apply {
                    moveTo(w * 0.20f, h * 0.74f)
                    lineTo(w * 0.44f, h * 0.50f)
                    lineTo(w * 0.58f, h * 0.50f)
                    lineTo(w * 0.80f, h * 0.26f)
                }
                drawPath(p, tint, style = stroke)
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.20f, h * 0.74f))
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.51f, h * 0.50f))
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.80f, h * 0.26f))
            }
            AlongGlyph.Station -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.16f, h * 0.26f),
                    size = Size(w * 0.68f, h * 0.48f),
                    cornerRadius = CornerRadius(w * 0.1f, w * 0.1f),
                    style = stroke,
                )
                drawLine(tint, Offset(w * 0.12f, h * 0.82f), Offset(w * 0.88f, h * 0.82f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.50f, h * 0.26f), Offset(w * 0.50f, h * 0.74f), strokeWidth * 0.8f)
            }
            AlongGlyph.Timetable -> {
                drawCircle(tint, radius = w * 0.36f, center = Offset(w * 0.5f, h * 0.52f), style = stroke)
                drawLine(tint, Offset(w * 0.50f, h * 0.34f), Offset(w * 0.50f, h * 0.53f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.50f, h * 0.53f), Offset(w * 0.65f, h * 0.61f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Build -> {
                // Track sleeper + rail build mark
                drawLine(tint, Offset(w * 0.24f, h * 0.82f), Offset(w * 0.38f, h * 0.18f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.76f, h * 0.82f), Offset(w * 0.62f, h * 0.18f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.30f, h * 0.36f), Offset(w * 0.70f, h * 0.36f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.24f, h * 0.56f), Offset(w * 0.76f, h * 0.56f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.18f, h * 0.74f), Offset(w * 0.82f, h * 0.74f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Fleet -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.14f, h * 0.30f),
                    size = Size(w * 0.72f, h * 0.36f),
                    cornerRadius = CornerRadius(w * 0.12f, w * 0.12f),
                    style = stroke,
                )
                drawLine(tint, Offset(w * 0.38f, h * 0.30f), Offset(w * 0.38f, h * 0.66f), strokeWidth * 0.8f)
                drawLine(tint, Offset(w * 0.62f, h * 0.30f), Offset(w * 0.62f, h * 0.66f), strokeWidth * 0.8f)
                drawLine(tint, Offset(w * 0.18f, h * 0.76f), Offset(w * 0.82f, h * 0.76f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Layers -> {
                val top = Path().apply {
                    moveTo(w * 0.50f, h * 0.18f)
                    lineTo(w * 0.84f, h * 0.36f)
                    lineTo(w * 0.50f, h * 0.54f)
                    lineTo(w * 0.16f, h * 0.36f)
                    close()
                }
                drawPath(top, tint, style = stroke)
                val mid = Path().apply {
                    moveTo(w * 0.18f, h * 0.54f)
                    lineTo(w * 0.50f, h * 0.70f)
                    lineTo(w * 0.82f, h * 0.54f)
                }
                drawPath(mid, tint, style = stroke)
                val bot = Path().apply {
                    moveTo(w * 0.18f, h * 0.70f)
                    lineTo(w * 0.50f, h * 0.86f)
                    lineTo(w * 0.82f, h * 0.70f)
                }
                drawPath(bot, tint, style = stroke)
            }
            AlongGlyph.Camera3D -> {
                val hex = Path().apply {
                    moveTo(w * 0.50f, h * 0.14f)
                    lineTo(w * 0.82f, h * 0.32f)
                    lineTo(w * 0.82f, h * 0.68f)
                    lineTo(w * 0.50f, h * 0.86f)
                    lineTo(w * 0.18f, h * 0.68f)
                    lineTo(w * 0.18f, h * 0.32f)
                    close()
                }
                drawPath(hex, tint, style = stroke)
                drawLine(tint, Offset(w * 0.50f, h * 0.50f), Offset(w * 0.50f, h * 0.86f), strokeWidth * 0.85f)
                drawLine(tint, Offset(w * 0.50f, h * 0.50f), Offset(w * 0.82f, h * 0.32f), strokeWidth * 0.85f)
                drawLine(tint, Offset(w * 0.50f, h * 0.50f), Offset(w * 0.18f, h * 0.32f), strokeWidth * 0.85f)
            }
            AlongGlyph.PhotoCamera -> {
                val body = Path().apply {
                    moveTo(w * 0.14f, h * 0.32f)
                    lineTo(w * 0.32f, h * 0.32f)
                    lineTo(w * 0.40f, h * 0.20f)
                    lineTo(w * 0.60f, h * 0.20f)
                    lineTo(w * 0.68f, h * 0.32f)
                    lineTo(w * 0.86f, h * 0.32f)
                    lineTo(w * 0.86f, h * 0.80f)
                    lineTo(w * 0.14f, h * 0.80f)
                    close()
                }
                drawPath(body, tint, style = stroke)
                drawCircle(tint, radius = w * 0.14f, center = Offset(w * 0.50f, h * 0.55f), style = stroke)
            }
            AlongGlyph.PhotoGrid -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.12f, h * 0.12f),
                    size = Size(w * 0.76f, h * 0.76f),
                    cornerRadius = CornerRadius(w * 0.14f, w * 0.14f),
                    style = stroke,
                )
                for (share in listOf(0.373f, 0.627f)) {
                    drawLine(tint, Offset(w * share, h * 0.12f), Offset(w * share, h * 0.88f), strokeWidth * 0.75f)
                    drawLine(tint, Offset(w * 0.12f, h * share), Offset(w * 0.88f, h * share), strokeWidth * 0.75f)
                }
            }
            AlongGlyph.Star -> {
                val path = Path().apply {
                    for (point in 0 until 10) {
                        // Point up, the inner corners of a regular five-pointed star between its tips.
                        val angle = Math.toRadians(36.0 * point - 90.0)
                        val radius = w * if (point % 2 == 0) 0.44f else 0.18f
                        val x = w * 0.5f + radius * kotlin.math.cos(angle).toFloat()
                        val y = h * 0.53f + radius * kotlin.math.sin(angle).toFloat()
                        if (point == 0) moveTo(x, y) else lineTo(x, y)
                    }
                    close()
                }
                drawPath(path, tint)
            }
            AlongGlyph.Target -> {
                drawCircle(tint, radius = w * 0.30f, center = Offset(w * 0.5f, h * 0.5f), style = stroke)
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.5f, h * 0.5f))
                drawLine(tint, Offset(w * 0.5f, h * 0.12f), Offset(w * 0.5f, h * 0.26f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.5f, h * 0.74f), Offset(w * 0.5f, h * 0.88f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.12f, h * 0.5f), Offset(w * 0.26f, h * 0.5f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.74f, h * 0.5f), Offset(w * 0.88f, h * 0.5f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Eye -> {
                val path = Path().apply {
                    moveTo(w * 0.12f, h * 0.50f)
                    quadraticTo(w * 0.50f, h * 0.16f, w * 0.88f, h * 0.50f)
                    quadraticTo(w * 0.50f, h * 0.84f, w * 0.12f, h * 0.50f)
                    close()
                }
                drawPath(path, tint, style = stroke)
                drawCircle(tint, radius = w * 0.11f, center = Offset(w * 0.5f, h * 0.5f))
            }
            AlongGlyph.Bell -> {
                val bell = Path().apply {
                    moveTo(w * 0.26f, h * 0.66f)
                    lineTo(w * 0.26f, h * 0.44f)
                    quadraticTo(w * 0.26f, h * 0.20f, w * 0.50f, h * 0.20f)
                    quadraticTo(w * 0.74f, h * 0.20f, w * 0.74f, h * 0.44f)
                    lineTo(w * 0.74f, h * 0.66f)
                    lineTo(w * 0.82f, h * 0.72f)
                    lineTo(w * 0.18f, h * 0.72f)
                    close()
                }
                drawPath(bell, tint, style = stroke)
                drawCircle(tint, radius = w * 0.06f, center = Offset(w * 0.50f, h * 0.82f))
            }
            AlongGlyph.Settings -> {
                drawCircle(tint, radius = w * 0.22f, center = Offset(w * 0.5f, h * 0.5f), style = stroke)
                for (i in 0 until 6) {
                    val angle = Math.toRadians(i * 60.0)
                    val dx = kotlin.math.cos(angle).toFloat()
                    val dy = kotlin.math.sin(angle).toFloat()
                    drawLine(
                        tint,
                        Offset(w * 0.5f + dx * w * 0.27f, h * 0.5f + dy * h * 0.27f),
                        Offset(w * 0.5f + dx * w * 0.39f, h * 0.5f + dy * h * 0.39f),
                        strokeWidth,
                        StrokeCap.Round,
                    )
                }
            }
            AlongGlyph.Undo -> {
                val p = Path().apply {
                    moveTo(w * 0.22f, h * 0.44f)
                    lineTo(w * 0.60f, h * 0.44f)
                    quadraticTo(w * 0.82f, h * 0.44f, w * 0.82f, h * 0.62f)
                    quadraticTo(w * 0.82f, h * 0.78f, w * 0.54f, h * 0.78f)
                    lineTo(w * 0.34f, h * 0.78f)
                }
                drawPath(p, tint, style = stroke)
                val arrow = Path().apply {
                    moveTo(w * 0.36f, h * 0.28f)
                    lineTo(w * 0.20f, h * 0.44f)
                    lineTo(w * 0.36f, h * 0.60f)
                }
                drawPath(arrow, tint, style = stroke)
            }
            AlongGlyph.Play -> {
                val p = Path().apply {
                    moveTo(w * 0.30f, h * 0.22f)
                    lineTo(w * 0.78f, h * 0.50f)
                    lineTo(w * 0.30f, h * 0.78f)
                    close()
                }
                drawPath(p, tint)
            }
            AlongGlyph.Pause -> {
                drawRoundRect(tint, Offset(w * 0.26f, h * 0.22f), Size(w * 0.16f, h * 0.56f), CornerRadius(w * 0.04f))
                drawRoundRect(tint, Offset(w * 0.58f, h * 0.22f), Size(w * 0.16f, h * 0.56f), CornerRadius(w * 0.04f))
            }
            AlongGlyph.Close -> {
                drawLine(tint, Offset(w * 0.26f, h * 0.26f), Offset(w * 0.74f, h * 0.74f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.74f, h * 0.26f), Offset(w * 0.26f, h * 0.74f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Check -> {
                val p = Path().apply {
                    moveTo(w * 0.22f, h * 0.52f)
                    lineTo(w * 0.42f, h * 0.72f)
                    lineTo(w * 0.80f, h * 0.30f)
                }
                drawPath(p, tint, style = stroke)
            }
            AlongGlyph.ChevronRight -> {
                val p = Path().apply {
                    moveTo(w * 0.36f, h * 0.24f)
                    lineTo(w * 0.64f, h * 0.50f)
                    lineTo(w * 0.36f, h * 0.76f)
                }
                drawPath(p, tint, style = stroke)
            }
            AlongGlyph.MapPin -> {
                val pin = Path().apply {
                    moveTo(w * 0.50f, h * 0.86f)
                    quadraticTo(w * 0.22f, h * 0.56f, w * 0.22f, h * 0.38f)
                    quadraticTo(w * 0.22f, h * 0.16f, w * 0.50f, h * 0.16f)
                    quadraticTo(w * 0.78f, h * 0.16f, w * 0.78f, h * 0.38f)
                    quadraticTo(w * 0.78f, h * 0.56f, w * 0.50f, h * 0.86f)
                    close()
                }
                drawPath(pin, tint, style = stroke)
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.50f, h * 0.38f))
            }
            AlongGlyph.Wrench -> {
                drawLine(tint, Offset(w * 0.24f, h * 0.76f), Offset(w * 0.62f, h * 0.38f), strokeWidth * 1.25f, StrokeCap.Round)
                drawCircle(tint, radius = w * 0.16f, center = Offset(w * 0.68f, h * 0.32f), style = stroke)
            }
            AlongGlyph.Bus -> {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.20f, h * 0.20f),
                    size = Size(w * 0.60f, h * 0.54f),
                    cornerRadius = CornerRadius(w * 0.12f),
                    style = stroke,
                )
                drawLine(tint, Offset(w * 0.22f, h * 0.48f), Offset(w * 0.78f, h * 0.48f), strokeWidth * 0.8f)
                drawCircle(tint, radius = w * 0.055f, center = Offset(w * 0.34f, h * 0.62f))
                drawCircle(tint, radius = w * 0.055f, center = Offset(w * 0.66f, h * 0.62f))
            }
            AlongGlyph.Elevation -> {
                val up = Path().apply {
                    moveTo(w * 0.34f, h * 0.38f)
                    lineTo(w * 0.50f, h * 0.20f)
                    lineTo(w * 0.66f, h * 0.38f)
                }
                val dn = Path().apply {
                    moveTo(w * 0.34f, h * 0.62f)
                    lineTo(w * 0.50f, h * 0.80f)
                    lineTo(w * 0.66f, h * 0.62f)
                }
                drawPath(up, tint, style = stroke)
                drawPath(dn, tint, style = stroke)
            }
            AlongGlyph.Expand -> {
                // Two arrows out to opposite corners.
                val p = Path().apply {
                    moveTo(w * 0.56f, h * 0.20f); lineTo(w * 0.80f, h * 0.20f); lineTo(w * 0.80f, h * 0.44f)
                    moveTo(w * 0.80f, h * 0.20f); lineTo(w * 0.57f, h * 0.43f)
                    moveTo(w * 0.44f, h * 0.80f); lineTo(w * 0.20f, h * 0.80f); lineTo(w * 0.20f, h * 0.56f)
                    moveTo(w * 0.20f, h * 0.80f); lineTo(w * 0.43f, h * 0.57f)
                }
                drawPath(p, tint, style = stroke)
            }
            AlongGlyph.Shrink -> {
                // The same two arrows, inward.
                val p = Path().apply {
                    moveTo(w * 0.58f, h * 0.20f); lineTo(w * 0.58f, h * 0.42f); lineTo(w * 0.80f, h * 0.42f)
                    moveTo(w * 0.58f, h * 0.42f); lineTo(w * 0.82f, h * 0.18f)
                    moveTo(w * 0.42f, h * 0.80f); lineTo(w * 0.42f, h * 0.58f); lineTo(w * 0.20f, h * 0.58f)
                    moveTo(w * 0.42f, h * 0.58f); lineTo(w * 0.18f, h * 0.82f)
                }
                drawPath(p, tint, style = stroke)
            }
            AlongGlyph.WholeView -> {
                // A frame's four corners round a dot.
                val p = Path().apply {
                    moveTo(w * 0.20f, h * 0.38f); lineTo(w * 0.20f, h * 0.20f); lineTo(w * 0.38f, h * 0.20f)
                    moveTo(w * 0.62f, h * 0.20f); lineTo(w * 0.80f, h * 0.20f); lineTo(w * 0.80f, h * 0.38f)
                    moveTo(w * 0.80f, h * 0.62f); lineTo(w * 0.80f, h * 0.80f); lineTo(w * 0.62f, h * 0.80f)
                    moveTo(w * 0.38f, h * 0.80f); lineTo(w * 0.20f, h * 0.80f); lineTo(w * 0.20f, h * 0.62f)
                }
                drawPath(p, tint, style = stroke)
                drawCircle(tint, radius = w * 0.09f, center = Offset(w * 0.50f, h * 0.50f))
            }
            AlongGlyph.Plus -> {
                drawLine(tint, Offset(w * 0.50f, h * 0.22f), Offset(w * 0.50f, h * 0.78f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.22f, h * 0.50f), Offset(w * 0.78f, h * 0.50f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.Minus -> {
                drawLine(tint, Offset(w * 0.22f, h * 0.50f), Offset(w * 0.78f, h * 0.50f), strokeWidth, StrokeCap.Round)
            }
            AlongGlyph.People -> {
                // One person before another.
                drawCircle(tint, radius = w * 0.13f, center = Offset(w * 0.39f, h * 0.33f), style = stroke)
                val p = Path().apply {
                    moveTo(w * 0.14f, h * 0.80f)
                    cubicTo(w * 0.14f, h * 0.50f, w * 0.64f, h * 0.50f, w * 0.64f, h * 0.80f)
                    close()
                    moveTo(w * 0.62f, h * 0.22f)
                    cubicTo(w * 0.77f, h * 0.24f, w * 0.77f, h * 0.43f, w * 0.62f, h * 0.45f)
                    moveTo(w * 0.72f, h * 0.59f)
                    cubicTo(w * 0.82f, h * 0.63f, w * 0.86f, h * 0.71f, w * 0.86f, h * 0.80f)
                }
                drawPath(p, tint, style = stroke)
            }
            AlongGlyph.Spark -> {
                drawLine(tint, Offset(w * 0.50f, h * 0.14f), Offset(w * 0.50f, h * 0.86f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.14f, h * 0.50f), Offset(w * 0.86f, h * 0.50f), strokeWidth, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.26f, h * 0.26f), Offset(w * 0.74f, h * 0.74f), strokeWidth * 0.8f, StrokeCap.Round)
                drawLine(tint, Offset(w * 0.74f, h * 0.26f), Offset(w * 0.26f, h * 0.74f), strokeWidth * 0.8f, StrokeCap.Round)
            }
            AlongGlyph.Warning -> {
                val triangle = Path().apply {
                    moveTo(w * 0.50f, h * 0.16f)
                    lineTo(w * 0.86f, h * 0.82f)
                    lineTo(w * 0.14f, h * 0.82f)
                    close()
                }
                drawPath(triangle, tint, style = stroke)
                drawLine(tint, Offset(w * 0.50f, h * 0.39f), Offset(w * 0.50f, h * 0.60f), strokeWidth, StrokeCap.Round)
                drawCircle(tint, radius = w * 0.055f, center = Offset(w * 0.50f, h * 0.71f))
            }
        }
    }
}
