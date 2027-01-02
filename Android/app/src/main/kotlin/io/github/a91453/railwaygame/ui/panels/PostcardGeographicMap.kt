package io.github.a91453.railwaygame.ui.panels

import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.withTransform
import io.github.a91453.railwaygame.PostcardGeographicPoster
import io.github.a91453.railwaygame.PostcardNetwork
import io.github.a91453.railwaygame.PostcardPosterLayout
import io.github.a91453.railwaygame.ScreenFrame
import io.github.a91453.railwaygame.ScreenPoint

// Decision 2413: draws the postcard's map of the lines where they really run,
// as iOS's `PostcardCard` does: the land, the sea, the track, the lines, the
// stations, the names.

/** The ground and the marks on it: iOS's `Palette`, a light map and a dark one. */
internal class PostcardGround private constructor(val land: Color, val water: Color, val track: Color, val marker: Color, val ink: Color) {
    companion object {
        private val Light = PostcardGround(Color(0xFFECEEF6), Color(0xFF7FB8E0), Color(0xFF10917F), Color(0xFFFFFFFF), Color(0xFF262C57))
        private val Dark = PostcardGround(Color(0xFF262C57), Color(0xFF3E6E99), Color(0xFF45D3C0), Color(0xFF30376A), Color(0xFFECEEF6))

        fun of(dark: Boolean) = if (dark) Dark else Light
    }
}

/**
 * [poster] in its place at [frame], in points of [unit] pixels each. [name]
 * writes a station's name in the middle of a frame of the card, in an ink.
 */
internal fun DrawScope.drawPostcardGeography(
    poster: PostcardGeographicPoster, frame: ScreenFrame, unit: Float, dark: Boolean, name: (PostcardNetwork.Label, ScreenFrame, Color) -> Unit,
) {
    val network = poster.network ?: return
    val ground = PostcardGround.of(dark)
    val density = network.density
    withTransform({
        scale(unit, unit, pivot = Offset.Zero)
        translate(frame.x.toFloat(), frame.y.toFloat())
    }) {
        val corner = CornerRadius(PostcardPosterLayout.MAP_CORNER_RADIUS.toFloat())
        val whole = Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, Size(frame.width.toFloat(), frame.height.toFloat())), corner)) }
        clipPath(whole) {
            drawPath(whole, ground.land)
            poster.sea?.let { sea ->
                val cell = sea.cell.toFloat()
                val water = Path()
                for (run in sea.runs) {
                    // A hair over a cell, so the cells meet without seams.
                    water.addRect(Rect(run.start * cell, run.row * cell, run.end * cell + 0.05f, (run.row + 1) * cell + 0.05f))
                }
                drawPath(water, ground.water)
            }
            for (piece in network.track) drawPath(piece.path(), ground.track, style = round(PostcardNetwork.TRACK_WIDTH))
            val strokes = network.strokes.map { it.points.path() to Color(0xFF000000.toInt() or it.rgb) }
            // What is under every line under all of them, so none is cut by the one beside it.
            for ((path, _) in strokes) drawPath(path, ground.marker, style = round(network.lineWidth + density.casing))
            for ((path, color) in strokes) drawPath(path, color, style = round(network.lineWidth))
            for (label in network.labels) {
                val leader = label.leader ?: continue
                drawLine(ground.ink, leader.first().offset(), leader.last().offset(), strokeWidth = 0.8f)
            }
            // Decision 2610: the ends and interchanges over all the others.
            for (dot in network.dots.sortedBy { it.isHub }) {
                val radius = if (dot.isHub) density.hubDotRadius else density.plainDotRadius
                val edge = if (dot.isHub) density.hubDotEdge else density.plainDotEdge
                val ink = if (dot.isHub) ground.ink else ground.ink.copy(alpha = density.plainDotEdgeOpacity.toFloat())
                for ((color, half) in listOf(ink to radius + edge, ground.marker to radius)) {
                    if (dot.from == dot.to) {
                        drawCircle(color, half.toFloat(), dot.from.offset())
                    } else {
                        drawLine(color, dot.from.offset(), dot.to.offset(), strokeWidth = (2 * half).toFloat(), cap = StrokeCap.Round)
                    }
                }
            }
        }
    }
    // Each name with its plate, in the order they were placed.
    for (label in network.labels) {
        val place = label.frame.copy(x = frame.x + label.frame.x, y = frame.y + label.frame.y)
        val topLeft = Offset((place.x * unit).toFloat(), (place.y * unit).toFloat())
        val size = Size((place.width * unit).toFloat(), (place.height * unit).toFloat())
        val corner = CornerRadius((if (label.isHub) PostcardNetwork.HUB_PLATE_CORNER else PostcardNetwork.PLATE_CORNER).toFloat() * unit)
        val opacity = if (label.isHub) PostcardNetwork.HUB_PLATE_OPACITY else PostcardNetwork.PLATE_OPACITY
        drawRoundRect(ground.land.copy(alpha = opacity.toFloat()), topLeft, size, corner)
        if (label.isHub) {
            val edge = Stroke(PostcardNetwork.HUB_PLATE_EDGE.toFloat() * unit)
            drawRoundRect(ground.ink.copy(alpha = PostcardNetwork.HUB_PLATE_EDGE_OPACITY.toFloat()), topLeft, size, corner, edge)
        }
        name(label, place, ground.ink)
    }
}

private fun round(width: Double) = Stroke(width = width.toFloat(), cap = StrokeCap.Round, join = StrokeJoin.Round)

private fun ScreenPoint.offset() = Offset(x.toFloat(), y.toFloat())

private fun List<ScreenPoint>.path() = Path().also { path ->
    for ((i, point) in withIndex()) if (i == 0) path.moveTo(point.x.toFloat(), point.y.toFloat()) else path.lineTo(point.x.toFloat(), point.y.toFloat())
}
