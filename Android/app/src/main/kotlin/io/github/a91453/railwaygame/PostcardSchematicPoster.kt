package io.github.a91453.railwaygame

import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2353: the postcard with the official-looking route map
// (`PostcardSchematicEngine`, decision 2350) on it. The card's places are iOS's
// `PostcardLayout`, and the rest its `PostcardSchematicPoster.swift`, rule for
// rule. Pure Kotlin, JVM-testable; `NetworkPostcard.kt` draws it.

/** Where each part of the postcard goes, in points of a card [WIDTH] by [HEIGHT], 4:5 upright. */
internal object PostcardPosterLayout {
    const val WIDTH = 400.0
    const val HEIGHT = 500.0
    const val CORNER_RADIUS = 15.0
    const val MAP_CORNER_RADIUS = 9.0

    // Android's own: no station master beside the title, and a postmark (decision 2030).
    val title = ScreenFrame(18.0, 16.0, 264.0, 36.0)
    val subtitle = ScreenFrame(19.0, 52.0, 262.0, 14.0)
    val postmark = ScreenFrame(290.0, 13.0, 92.0, 58.0)

    /** What the map, the legend and the figures share: under the title, over the credit. */
    val body = ScreenFrame(14.0, 82.0, 372.0, 384.0)
    val credit = ScreenFrame(18.0, 474.0, 286.0, 12.0)
    val signature = ScreenFrame(308.0, 472.0, 74.0, 16.0)

    /** The widest a tall map is: always, on the route map, for the names beside its lines. */
    const val TALL_MAP_WIDTH = 250.0
    const val TALL_MAP_NARROWEST = 160.0
    const val GAP = 8.0
    const val FIGURE_SPACING = 6.0
    const val TALL_FIGURE_HEIGHT = 58.0
    const val WIDE_FIGURE_HEIGHT = 54.0
    const val LEGEND_ROW = 18.0
    const val WIDE_LEGEND_LIMIT = 4
    const val FIGURE_LIMIT = 3

    data class Parts(val map: ScreenFrame, val legend: List<ScreenFrame>, val figures: List<ScreenFrame>)

    /**
     * The parts of a card with [legend] entries to name and [figures] figures, of which it has room for [FIGURE_LIMIT].
     * A tall card's map is no wider than [aspect], its width over its height, needs.
     */
    fun parts(shape: PostcardSchematicResult.Shape, legend: Int, figures: Int, aspect: Double = 1.0): Parts {
        val shownFigures = figures.coerceIn(0, FIGURE_LIMIT)
        val right = body.x + body.width
        val bottom = body.y + body.height
        return when (shape) {
            PostcardSchematicResult.Shape.TALL -> {
                val map = ScreenFrame(body.x, body.y, (body.height * aspect).coerceIn(TALL_MAP_NARROWEST, TALL_MAP_WIDTH), body.height)
                val x = map.x + map.width + GAP
                val figureFrames = List(shownFigures) { index ->
                    val foot = bottom - (shownFigures - 1 - index) * (TALL_FIGURE_HEIGHT + FIGURE_SPACING)
                    ScreenFrame(x, foot - TALL_FIGURE_HEIGHT, right - x, TALL_FIGURE_HEIGHT)
                }
                val floor = (figureFrames.firstOrNull()?.y ?: bottom) - GAP
                val fit = max(0, ((floor - body.y - GAP) / LEGEND_ROW).toInt())
                Parts(map, List(legend.coerceIn(0, fit)) { ScreenFrame(x, body.y + GAP + it * LEGEND_ROW, right - x, LEGEND_ROW) }, figureFrames)
            }
            PostcardSchematicResult.Shape.WIDE -> {
                val figureTop = bottom - WIDE_FIGURE_HEIGHT
                val legendTop = figureTop - GAP - if (legend > 0) LEGEND_ROW else 0.0
                val map = ScreenFrame(body.x, body.y, body.width, legendTop - body.y - if (legend > 0) 2.0 else GAP)
                val slots = legend.coerceIn(0, WIDE_LEGEND_LIMIT)
                val slot = body.width / max(slots, 1)
                val width = (body.width - FIGURE_SPACING * max(shownFigures - 1, 0)) / max(shownFigures, 1)
                Parts(
                    map,
                    List(slots) { ScreenFrame(body.x + it * slot, legendTop, slot, LEGEND_ROW) },
                    List(shownFigures) { ScreenFrame(body.x + it * (width + FIGURE_SPACING), figureTop, width, WIDE_FIGURE_HEIGHT) },
                )
            }
        }
    }
}

/** The route map fitted to a postcard. A large network's takes a while: never on the main thread. */
class PostcardSchematicPoster private constructor(
    /** Which way round the card stands: as the drawing itself asks, whatever the land's shape. */
    override val shape: PostcardSchematicResult.Shape,
    val drawing: PostcardSchematicResult,
) : PostcardPosterMap {
    override val aspect: Double get() = 1.0

    /** Nothing on it: no station but depots. */
    override val isEmpty: Boolean get() = drawing.dots.isEmpty()

    companion object {
        /** A plain station's mark on a map of up to 40 stations, smaller than an interchange's; `Density` has every map's. */
        const val PLAIN_DOT_RADIUS = 2.0
        const val PLAIN_DOT_EDGE = 0.9

        /** How far the edge round a line faint on the paper reaches past it. */
        const val FAINT_EDGE = 0.4

        /** What is under a name: the paper, this opaque, this far inside the name's own frame. */
        const val HALO_OPACITY = 0.85
        const val HALO_INSET = 1.0

        fun of(input: PostcardSchematicInput, hasLegend: Boolean): PostcardSchematicPoster {
            // The wide card is always asked first. The drawing's own shape can
            // change with the room it is given, so asking either card by turns
            // could leave a squarish network small on a tall one.
            val wide = layout(input, PostcardSchematicResult.Shape.WIDE, hasLegend)
            val shape = wide.aspectShape
            return PostcardSchematicPoster(shape, if (shape == PostcardSchematicResult.Shape.WIDE) wide else layout(input, shape, hasLegend))
        }

        private fun layout(input: PostcardSchematicInput, shape: PostcardSchematicResult.Shape, hasLegend: Boolean): PostcardSchematicResult {
            val map = PostcardPosterLayout.parts(shape, if (hasLegend) 1 else 0, 0).map
            return PostcardSchematicEngine.layout(input, map.width, map.height)
        }
    }
}

/**
 * How far the plate is turned about its middle, in degrees clockwise on the
 * screen (whose y runs down): a slanted name climbs to the right.
 */
internal val PostcardSchematicResult.Label.clockwiseDegrees: Float get() = if (angle == 0) 0f else -angle.toFloat()

/** The way a pen takes along a stroke with its corners rounded; a closed one ends where it starts. */
internal class PostcardStrokeOutline(val start: ScreenPoint, val steps: List<Step>) {
    sealed interface Step {
        val end: ScreenPoint

        data class Line(override val end: ScreenPoint) : Step

        /** Round a corner: a cubic curve and its two control points. */
        data class Curve(val control: ScreenPoint, val otherControl: ScreenPoint, override val end: ScreenPoint) : Step
    }
}

private class StrokeTurn(val entry: ScreenPoint, val control: ScreenPoint, val otherControl: ScreenPoint, val exit: ScreenPoint)

/** No steps with fewer than two points. */
internal fun PostcardSchematicResult.Stroke.outline(): PostcardStrokeOutline {
    if (points.size < 2) return PostcardStrokeOutline(points.firstOrNull() ?: ScreenPoint(0.0, 0.0), emptyList())
    val turns = points.indices.map { turnAt(it) }
    val steps = mutableListOf<PostcardStrokeOutline.Step>()
    for (turn in turns.drop(1) + if (isClosed) listOf(turns[0]) else emptyList()) {
        steps += PostcardStrokeOutline.Step.Line(turn.entry)
        if (turn.entry != turn.exit) steps += PostcardStrokeOutline.Step.Curve(turn.control, turn.otherControl, turn.exit)
    }
    return PostcardStrokeOutline(turns[0].exit, steps)
}

/**
 * Where the arc at a corner leaves the leg before it and joins the one after.
 * It takes at most half of either leg, which the radius alone does not
 * promise: a sharp corner's arc starts further off than its radius.
 */
private fun PostcardSchematicResult.Stroke.turnAt(index: Int): StrokeTurn {
    val corner = points[index]
    val count = points.size
    val square = StrokeTurn(corner, corner, corner, corner)
    if (cornerRadii[index] <= 0 || !isClosed && (index == 0 || index == count - 1)) return square
    val before = points[(index + count - 1) % count]
    val after = points[(index + 1) % count]
    val inX = corner.x - before.x
    val inY = corner.y - before.y
    val outX = after.x - corner.x
    val outY = after.y - corner.y
    val inLength = sqrt(inX * inX + inY * inY)
    val outLength = sqrt(outX * outX + outY * outY)
    if (inLength <= 0 || outLength <= 0) return square
    val ux = inX / inLength
    val uy = inY / inLength
    val vx = outX / outLength
    val vy = outY / outLength
    val cosine = ux * vx + uy * vy
    // Straight on, or straight back: nothing to round.
    if (cosine >= 1 - 1e-9 || cosine <= -1 + 1e-9) return square
    // The tangent of half the turn, and of a quarter of it.
    val half = sqrt((1 - cosine) / (1 + cosine))
    val quarter = (sqrt(1 + half * half) - 1) / half
    val reach = min(cornerRadii[index] * half, min(inLength, outLength) / 2)
    // The usual cubic for an arc: 4/3 of that tangent times the radius.
    val handle = 4.0 / 3.0 * quarter * (reach / half)
    val entry = ScreenPoint(corner.x - ux * reach, corner.y - uy * reach)
    val exit = ScreenPoint(corner.x + vx * reach, corner.y + vy * reach)
    return StrokeTurn(
        entry, ScreenPoint(entry.x + ux * handle, entry.y + uy * handle),
        ScreenPoint(exit.x - vx * handle, exit.y - vy * handle), exit,
    )
}
