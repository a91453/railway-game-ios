package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.TransitLineColors

/**
 * Stylized 2D Taipei-Taoyuan transit map backdrop rendered via Compose Canvas
 * so floating HUD mockups preview realistically without MapLibre GL surfaces.
 */
@Composable
fun TaiwanMap2DBackdrop(
    modifier: Modifier = Modifier,
    highlightBuildSegment: Boolean = false,
) {
    val c = AlongTheme.colors
    val dark = c.isDark
    val measurer = rememberTextMeasurer()

    val landBg = if (dark) Color(0xFF0E1924) else Color(0xFFEEF1F6)
    val waterColor = if (dark) Color(0xFF092538) else Color(0xFFC5DFF3)
    val roadColor = if (dark) Color(0xFF1A2D3F) else Color(0xFFFAFBFD)
    val roadCase = if (dark) Color(0xFF12202E) else Color(0xFFD5DCE6)
    val blockColor = if (dark) Color(0xFF132231) else Color(0xFFE4E9F2)
    val labelBg = if (dark) Color(0xDD0D1822) else Color(0xF2FAFBFD)
    val labelFg = if (dark) Color(0xFFEAF1F8) else Color(0xFF262C57)

    Box(modifier = modifier.fillMaxSize().background(landBg)) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height

            // Subtle urban blocks
            for ((rx, ry, rw, rh) in listOf(
                listOf(0.08f, 0.14f, 0.22f, 0.16f),
                listOf(0.36f, 0.20f, 0.24f, 0.22f),
                listOf(0.66f, 0.12f, 0.24f, 0.24f),
                listOf(0.14f, 0.54f, 0.28f, 0.24f),
                listOf(0.52f, 0.56f, 0.30f, 0.22f),
            )) {
                drawRoundRect(
                    color = blockColor,
                    topLeft = Offset(w * rx, h * ry),
                    size = Size(w * rw, h * rh),
                    cornerRadius = CornerRadius(14f, 14f),
                )
            }

            // Tamsui River winding vertically-diagonally across the basin
            val riverPath = Path().apply {
                moveTo(w * 0.42f, 0f)
                cubicTo(w * 0.48f, h * 0.28f, w * 0.34f, h * 0.56f, w * 0.40f, h * 0.84f)
                lineTo(w * 0.36f, h)
            }
            drawPath(riverPath, waterColor, style = Stroke(width = w * 0.055f, cap = StrokeCap.Round))

            // Arterial grid
            for (yFrac in listOf(0.28f, 0.48f, 0.72f)) {
                drawLine(roadCase, Offset(0f, h * yFrac), Offset(w, h * yFrac), strokeWidth = 10f)
                drawLine(roadColor, Offset(0f, h * yFrac), Offset(w, h * yFrac), strokeWidth = 6f)
            }
            for (xFrac in listOf(0.24f, 0.58f, 0.80f)) {
                drawLine(roadCase, Offset(w * xFrac, 0f), Offset(w * xFrac, h), strokeWidth = 10f)
                drawLine(roadColor, Offset(w * xFrac, 0f), Offset(w * xFrac, h), strokeWidth = 6f)
            }

            // TRA / Bannan corridor
            val bannan = Path().apply {
                moveTo(w * 0.18f, h * 0.82f)
                lineTo(w * 0.48f, h * 0.56f)
                lineTo(w * 0.68f, h * 0.44f)
                lineTo(w * 0.94f, h * 0.38f)
            }
            drawPath(bannan, TransitLineColors.BannanBlue, style = Stroke(width = 10f, cap = StrokeCap.Round, join = StrokeJoin.Round))

            val tra = Path().apply {
                moveTo(w * 0.06f, h * 0.92f)
                lineTo(w * 0.36f, h * 0.68f)
                lineTo(w * 0.68f, h * 0.44f)
                lineTo(w * 0.88f, h * 0.14f)
            }
            drawPath(tra, TransitLineColors.TraNavy, style = Stroke(width = 8f, cap = StrokeCap.Round, join = StrokeJoin.Round))

            // Airport MRT corridor (A13 -> A12 -> A8 -> A3 -> A1)
            val airportPath = Path().apply {
                moveTo(w * 0.10f, h * 0.46f)
                lineTo(w * 0.24f, h * 0.38f)
                lineTo(w * 0.46f, h * 0.36f)
                lineTo(w * 0.56f, h * 0.42f)
                lineTo(w * 0.68f, h * 0.44f)
            }
            drawPath(airportPath, TransitLineColors.AirportPurple, style = Stroke(width = 12f, cap = StrokeCap.Round, join = StrokeJoin.Round))

            if (highlightBuildSegment) {
                // Highlighted new track extension draft from A8 長庚醫院 northwest toward A9 林口
                val pStart = Offset(w * 0.34f, h * 0.37f)
                val pEnd = Offset(w * 0.22f, h * 0.22f)
                drawLine(c.accentTeal.copy(alpha = 0.26f), pStart, pEnd, strokeWidth = 26f, cap = StrokeCap.Round)
                drawLine(c.accentTeal, pStart, pEnd, strokeWidth = 10f, cap = StrokeCap.Round)
                drawCircle(c.accentGoldCta, radius = 10f, center = pStart)
                drawCircle(c.accentTeal, radius = 10f, center = pEnd)

                val extLabel = measurer.measure(
                    text = "A9 林口（預覽）",
                    style = TextStyle(fontSize = 10.sp, fontWeight = FontWeight.Bold),
                )
                val ex = (pEnd.x - extLabel.size.width / 2f).coerceIn(12f, w - extLabel.size.width - 16f)
                val ey = (pEnd.y - extLabel.size.height - 12f).coerceAtLeast(14f)
                drawRoundRect(
                    color = labelBg,
                    topLeft = Offset(ex - 6f, ey - 2f),
                    size = Size(extLabel.size.width + 12f, extLabel.size.height + 4f),
                    cornerRadius = CornerRadius(6f, 6f),
                )
                drawText(extLabel, color = c.accentTeal, topLeft = Offset(ex, ey))
            }

            // Stations + demand rings
            val stations = listOf(
                Triple(Offset(w * 0.14f, h * 0.44f), "A12 機場一航", true),
                Triple(Offset(w * 0.34f, h * 0.37f), "A8 長庚醫院", false),
                Triple(Offset(w * 0.54f, h * 0.41f), "A3 新北產業園區", false),
                Triple(Offset(w * 0.68f, h * 0.44f), "A1 台北車站", true),
                Triple(Offset(w * 0.48f, h * 0.56f), "BL10 龍山寺", false),
            )
            for ((pos, name, major) in stations) {
                if (major) {
                    drawCircle(c.accentTeal.copy(alpha = 0.22f), radius = 34f, center = pos)
                }
                drawCircle(Color(0xFF262C57), radius = if (major) 13f else 9f, center = pos)
                drawCircle(Color(0xFFFFC86B), radius = if (major) 9f else 6f, center = pos)

                val measured = measurer.measure(
                    text = name,
                    style = TextStyle(fontSize = 10.sp, fontWeight = FontWeight.SemiBold),
                )
                val lx = (pos.x - measured.size.width / 2f).coerceIn(12f, w - measured.size.width - 16f)
                val ly = (pos.y + 15f).coerceIn(12f, h - measured.size.height - 12f)
                drawRoundRect(
                    color = labelBg,
                    topLeft = Offset(lx - 6f, ly - 2f),
                    size = Size(measured.size.width + 12f, measured.size.height + 4f),
                    cornerRadius = CornerRadius(6f, 6f),
                )
                drawText(measured, color = labelFg, topLeft = Offset(lx, ly))
            }

            // Active live train markers
            for (trainPos in listOf(Offset(w * 0.44f, h * 0.365f), Offset(w * 0.62f, h * 0.43f), Offset(w * 0.80f, h * 0.41f))) {
                drawCircle(Color.White, radius = 9f, center = trainPos)
                drawCircle(TransitLineColors.AirportPurple, radius = 6.5f, center = trainPos)
            }
        }
    }
}

/**
 * Stylized 3D Taipei viaduct + Taipei 101 dusk/day scene backdrop for 3D Filament HUD previews.
 */
@Composable
fun Taipei3DSceneBackdrop(modifier: Modifier = Modifier) {
    val c = AlongTheme.colors
    val skyBrush = Brush.verticalGradient(
        listOf(Color(0xFF0B1628), Color(0xFF172D47), Color(0xFF26445F)),
    )
    Box(modifier = modifier.fillMaxSize().background(skyBrush)) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height

            // Ground plane in perspective
            drawRect(
                brush = Brush.verticalGradient(listOf(Color(0xFF132233), Color(0xFF0A121A))),
                topLeft = Offset(0f, h * 0.56f),
                size = Size(w, h * 0.44f),
            )

            // Distant city skyline & Taipei 101 silhouette
            val buildings = listOf(
                0.10f to 0.32f, 0.18f to 0.25f, 0.25f to 0.38f,
                0.70f to 0.30f, 0.82f to 0.22f, 0.90f to 0.35f,
            )
            for ((bx, bh) in buildings) {
                drawRect(
                    color = Color(0xFF1A2F44),
                    topLeft = Offset(w * bx, h * (0.56f - bh * 0.5f)),
                    size = Size(w * 0.055f, h * bh * 0.5f),
                )
            }
            // Taipei 101 stepped spire
            val tx = w * 0.76f
            for (tier in 0 until 6) {
                val tw = w * (0.046f - tier * 0.002f)
                val th = h * 0.050f
                val ty = h * (0.53f - tier * 0.047f)
                drawRect(Color(0xFF23415C), Offset(tx - tw / 2f, ty), Size(tw, th))
                drawLine(c.accentTeal.copy(alpha = 0.55f), Offset(tx - tw / 2f, ty), Offset(tx + tw / 2f, ty), 2f)
            }
            drawLine(c.accentAmber, Offset(tx, h * 0.25f), Offset(tx, h * 0.19f), 3f)

            // Perspective elevated railway viaduct
            val deck = Path().apply {
                moveTo(0f, h * 0.82f)
                lineTo(w * 0.46f, h * 0.59f)
                lineTo(w * 0.92f, h * 0.57f)
                lineTo(w, h * 0.62f)
                lineTo(w * 0.48f, h * 0.66f)
                lineTo(0f, h * 0.92f)
                close()
            }
            drawPath(deck, Color(0xFF2B3E52))
            // Track teal centre stripe
            drawLine(c.accentTeal, Offset(w * 0.02f, h * 0.86f), Offset(w * 0.47f, h * 0.62f), strokeWidth = 5f)
            drawLine(c.accentTeal, Offset(w * 0.47f, h * 0.62f), Offset(w * 0.96f, h * 0.59f), strokeWidth = 4f)

            // Viaduct piers
            for (px in listOf(0.14f, 0.28f, 0.42f, 0.60f, 0.76f)) {
                val topY = if (px < 0.46f) h * (0.86f - px * 0.46f) else h * 0.63f
                drawRect(Color(0xFF1E2E3E), Offset(w * px, topY), Size(14f, h * 0.25f))
            }

            // Moving Airport Express train consist on viaduct
            val trainBody = Path().apply {
                moveTo(w * 0.30f, h * 0.69f)
                lineTo(w * 0.54f, h * 0.57f)
                lineTo(w * 0.56f, h * 0.60f)
                lineTo(w * 0.32f, h * 0.73f)
                close()
            }
            drawPath(trainBody, TransitLineColors.AirportPurple)
            drawLine(Color(0xFFFFD87D), Offset(w * 0.33f, h * 0.695f), Offset(w * 0.52f, h * 0.595f), strokeWidth = 3f)
        }
    }
}
