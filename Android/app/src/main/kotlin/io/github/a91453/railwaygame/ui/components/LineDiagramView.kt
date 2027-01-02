package io.github.a91453.railwaygame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.a91453.railwaygame.DiagramDirection
import io.github.a91453.railwaygame.DiagramTrip
import io.github.a91453.railwaygame.LineDiagram
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.theme.AlongTheme

/**
 * Decision 1715: a line's train diagram (運行圖) from [LineDiagramMath]: station
 * rows down the left (all names up to eight stations, then the terminals and
 * an even spread), time across with a mark every 15 minutes, the line's
 * cadence (outbound solid, inbound dashed, both in the line's colour), the
 * "now" line, and the line's trains on it now (filled while moving, a ring
 * while stopped, a small arrow for the way they head).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LineDiagramView(
    diagram: LineDiagram,
    lineName: String,
    lineColor: Color,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    if (!diagram.drawable) {
        Text(
            text = stringResource(R.string.diagram_empty),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
            modifier = modifier.padding(vertical = 8.dp),
        )
        return
    }
    val description = stringResource(R.string.diagram_a11y_fmt, lineName)
    val nowLabel = stringResource(R.string.diagram_now)
    val measurer = rememberTextMeasurer()
    val labelStyle = remember(c.textSecondary) { TextStyle(color = c.textSecondary, fontSize = 10.sp) }
    val tickStyle = remember(c.textTertiary) { TextStyle(color = c.textTertiary, fontSize = 9.sp) }
    val shape = RoundedCornerShape(12.dp)

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            DiagramLegend(stringResource(R.string.diagram_outbound), lineColor, dashed = false)
            DiagramLegend(stringResource(R.string.diagram_inbound), lineColor, dashed = true)
            DiagramLegend(nowLabel, c.accentGoldText, dashed = false)
        }
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(240.dp)
                .background(c.surfaceInset, shape)
                .border(1.dp, c.divider, shape)
                .semantics { contentDescription = description },
        ) {
            val gutter = 76.dp.toPx()
            val right = size.width - 10.dp.toPx()
            val top = 12.dp.toPx()
            val bottom = size.height - 20.dp.toPx()
            if (right <= gutter || bottom <= top) return@Canvas
            fun x(t: Float) = gutter + (right - gutter) * t.coerceIn(0f, 1f)
            fun y(v: Float) = top + (bottom - top) * v.coerceIn(0f, 1f)

            // Time marks and their clock labels.
            for (tick in diagram.ticks) {
                val tx = x(tick.t)
                drawLine(c.divider, Offset(tx, top), Offset(tx, bottom), strokeWidth = 1f)
                val measured = measurer.measure(tick.label, tickStyle, maxLines = 1)
                val lx = labelStart(tx, measured.size.width, gutter, size.width)
                drawText(measured, topLeft = Offset(lx, bottom + 3.dp.toPx()))
            }

            // Station rows and names.
            val labelWidth = (gutter - 8.dp.toPx()).toInt().coerceAtLeast(1)
            for (station in diagram.stations) {
                val sy = y(station.y)
                drawLine(
                    color = if (station.labelled) c.borderStrong.copy(alpha = 0.55f) else c.divider.copy(alpha = 0.6f),
                    start = Offset(gutter, sy),
                    end = Offset(right, sy),
                    strokeWidth = if (station.labelled) 1.2f else 0.8f,
                )
                if (station.labelled) {
                    val measured = measurer.measure(
                        text = station.name,
                        style = labelStyle,
                        overflow = TextOverflow.Ellipsis,
                        maxLines = 1,
                        constraints = Constraints(maxWidth = labelWidth),
                    )
                    val ly = labelStart(sy, measured.size.height, 0f, size.height)
                    drawText(measured, topLeft = Offset(4.dp.toPx(), ly))
                }
            }

            // The cadence: outbound solid, inbound dashed.
            val strokeWidth = 2.dp.toPx()
            for (trip in diagram.trips) drawTrip(trip, lineColor, strokeWidth, { x(it) }, { y(it) })

            // Now.
            val nowX = x(diagram.window.nowT)
            drawLine(c.accentGoldText, Offset(nowX, top - 6.dp.toPx()), Offset(nowX, bottom), strokeWidth = 1.5.dp.toPx())

            // The line's trains now.
            val radius = 4.5.dp.toPx()
            for (train in diagram.liveTrains) {
                val center = Offset(x(train.t), y(train.y))
                drawCircle(c.surfaceCard, radius = radius + 2.dp.toPx(), center = center)
                if (train.moving) {
                    drawCircle(lineColor, radius = radius, center = center)
                } else {
                    drawCircle(lineColor, radius = radius - 1.dp.toPx(), center = center, style = Stroke(width = 2.dp.toPx()))
                }
                val dir = train.direction ?: continue
                val sign = if (dir == DiagramDirection.OUTBOUND) 1f else -1f
                val tip = center.y + sign * (radius + 7.dp.toPx())
                val baseY = center.y + sign * (radius + 2.5.dp.toPx())
                val half = 3.5.dp.toPx()
                val arrow = Path().apply {
                    moveTo(center.x, tip)
                    lineTo(center.x - half, baseY)
                    lineTo(center.x + half, baseY)
                    close()
                }
                drawPath(arrow, c.textPrimary)
            }
        }
    }
}

private fun DrawScope.drawTrip(
    trip: DiagramTrip,
    color: Color,
    strokeWidth: Float,
    x: (Float) -> Float,
    y: (Float) -> Float,
) {
    if (trip.points.size < 2) return
    val path = Path()
    trip.points.forEachIndexed { i, p ->
        if (i == 0) path.moveTo(x(p.t), y(p.y)) else path.lineTo(x(p.t), y(p.y))
    }
    // Direction is told by the stroke as well as the slope, never by colour alone.
    val inbound = trip.direction == DiagramDirection.INBOUND
    drawPath(
        path = path,
        color = color.copy(alpha = if (inbound) 0.8f else 0.95f),
        style = Stroke(
            width = strokeWidth,
            cap = StrokeCap.Round,
            join = StrokeJoin.Round,
            pathEffect = if (inbound) PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.5.dp.toPx()), 0f) else null,
        ),
    )
}

@Composable
private fun DiagramLegend(label: String, color: Color, dashed: Boolean) {
    val c = AlongTheme.colors
    Row(
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Canvas(modifier = Modifier.size(width = 22.dp, height = 10.dp)) {
            drawLine(
                color = color,
                start = Offset(0f, size.height / 2f),
                end = Offset(size.width, size.height / 2f),
                strokeWidth = 2.dp.toPx(),
                pathEffect = if (dashed) PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()), 0f) else null,
            )
        }
        Text(text = label, color = c.textSecondary, style = AlongTheme.typography.microLabel, maxLines = 1)
    }
}

/**
 * Where a label of [length] centred on [center] begins, kept between [low] and [high].
 * Decision 2609: one longer than that room, in a narrow window or with large text,
 * begins at [low]; `coerceIn` alone throws there.
 */
internal fun labelStart(center: Float, length: Int, low: Float, high: Float): Float =
    (center - length / 2f).coerceIn(low, maxOf(low, high - length))
