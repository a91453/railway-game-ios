package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.PostcardSchematicInput.Line
import io.github.a91453.railwaygame.PostcardSchematicInput.Station
import io.github.a91453.railwaygame.PostcardSchematicResult.Label
import io.github.a91453.railwaygame.PostcardSchematicResult.Shape
import io.github.a91453.railwaygame.PostcardSchematicResult.Stroke
import io.github.a91453.railwaygame.PostcardStrokeOutline.Step
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2353: the postcard with the route map: how the card is laid out for
 * it and what is drawn. iOS's `PostcardSchematicPosterTests.swift` checks the
 * same rules.
 */
class PostcardSchematicPosterTest {
    private fun input(vararg places: Pair<Double, Double>, isDepot: Boolean = false) = PostcardSchematicInput(
        places.mapIndexed { i, (x, y) -> Station(i + 1L, "S${i + 1}", x, y, isDepot) },
        if (places.size > 1) listOf(Line(1, "BL", 0x1273E0, stops = places.indices.map { it + 1L })) else emptyList(),
    )

    private fun stroke(points: List<Pair<Double, Double>>, radii: List<Double>, isClosed: Boolean = false) =
        Stroke(1, 0, 4.0, points.map { (x, y) -> ScreenPoint(x, y) }, radii, isClosed)

    private fun size(shape: Shape, legend: Int) = PostcardPosterLayout.parts(shape, legend, 0).map.let { it.width to it.height }

    // The card

    @Test
    fun thePlacesAreIosOwn() {
        val layout = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/NetworkPostcard.swift").readText()
        val poster = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/PostcardSchematicPoster.swift").readText()
        fun number(value: Double) = if (value == value.toInt().toDouble()) "${value.toInt()}" else "$value"
        fun frame(name: String, f: ScreenFrame) =
            "public static let $name = Frame(x: ${number(f.x)}, y: ${number(f.y)}, width: ${number(f.width)}, height: ${number(f.height)})"
        with(PostcardPosterLayout) {
            for (line in listOf(
                "size = (width: $WIDTH, height: $HEIGHT)", "cornerRadius = $CORNER_RADIUS", "mapCornerRadius = $MAP_CORNER_RADIUS",
                "tallMapWidest = $TALL_MAP_WIDTH", "gap = $GAP", "figureSpacing = $FIGURE_SPACING", "tallFigureHeight = $TALL_FIGURE_HEIGHT",
                "wideFigureHeight = $WIDE_FIGURE_HEIGHT", "legendRow = $LEGEND_ROW", "wideLegendLimit = $WIDE_LEGEND_LIMIT", "figureLimit = $FIGURE_LIMIT",
            )) assertTrue(line, "public static let $line\n" in layout)
            for (line in listOf(frame("body", body), frame("credit", credit), frame("wordmark", signature))) assertTrue(line, line in layout)
        }
        for (line in listOf(
            "plainDotRadius = ${PostcardSchematicPoster.PLAIN_DOT_RADIUS}", "plainDotEdge = ${PostcardSchematicPoster.PLAIN_DOT_EDGE}",
            "faintEdge = ${PostcardSchematicPoster.FAINT_EDGE}", "haloOpacity = ${PostcardSchematicPoster.HALO_OPACITY}",
            "haloInset = ${PostcardSchematicPoster.HALO_INSET}",
        )) assertTrue(line, "public static let $line\n" in poster)
    }

    @Test
    fun thePartsStayOnTheCardAndApart() {
        fun right(f: ScreenFrame) = f.x + f.width
        fun foot(f: ScreenFrame) = f.y + f.height
        val fixed = with(PostcardPosterLayout) { listOf(title, subtitle, postmark, credit, signature) }
        for (shape in Shape.entries) for (legend in 0..12) for (figures in 0..6) {
            val parts = PostcardPosterLayout.parts(shape, legend, figures)
            val what = "$shape $legend $figures"
            assertEquals(what, minOf(figures, 3), parts.figures.size)
            assertEquals(what, if (shape == Shape.WIDE) minOf(legend, 4) else minOf(legend, 10), minOf(parts.legend.size, 10))
            val all = fixed + parts.map + parts.legend + parts.figures
            for ((i, a) in all.withIndex()) {
                assertTrue("$what: $a", a.x >= 4 && a.y >= 4 && right(a) <= 396 && foot(a) <= 496 && a.width > 0 && a.height > 0)
                for (b in all.drop(i + 1)) {
                    assertFalse("$what: $a $b", a.x < right(b) - 1e-9 && b.x < right(a) - 1e-9 && a.y < foot(b) - 1e-9 && b.y < foot(a) - 1e-9)
                }
            }
        }
        // The sizes decision 2350 measured its networks at.
        assertEquals(250.0 to 384.0, size(Shape.TALL, 1))
        assertEquals(372.0 to 302.0, size(Shape.WIDE, 1))
    }

    @Test
    fun theCardStandsAsTheDrawingAsks() {
        assertEquals(Shape.TALL, PostcardSchematicPoster.of(input(0.0 to 0.0, 100.0 to 9_000.0, 0.0 to 18_000.0), false).shape)
        assertEquals(Shape.WIDE, PostcardSchematicPoster.of(input(0.0 to 0.0, 9_000.0 to 100.0, 18_000.0 to 0.0), false).shape)
        // Lying more north to south than across, drawn as a slant as wide as it is high.
        val slant = input(0.0 to 0.0, 8_000.0 to 10_000.0)
        val drawn = PostcardSchematicPoster.of(slant, false)
        assertEquals(Shape.WIDE, drawn.shape)
        val (width, height) = size(Shape.WIDE, 0)
        assertEquals(PostcardSchematicEngine.layout(slant, width, height), drawn.drawing)
    }

    @Test
    fun nothingToDrawIsNoCrash() {
        for (nothing in listOf(input(), input(0.0 to 0.0, 900.0 to 0.0, isDepot = true), input(Double.NaN to 0.0, 0.0 to Double.POSITIVE_INFINITY))) {
            val poster = PostcardSchematicPoster.of(nothing, false)
            assertTrue(poster.isEmpty)
            assertEquals(Shape.WIDE, poster.shape)
            assertTrue(poster.drawing.strokes.isEmpty())
        }
        val one = PostcardSchematicPoster.of(input(500.0 to 500.0), false)
        assertFalse(one.isEmpty)
        assertEquals(listOf(ScreenPoint(186.0, 157.0)), one.drawing.dots.map { it.center })
    }

    // The strokes

    @Test
    fun aSlantedNameClimbsToTheRight() {
        val frame = ScreenFrame(0.0, 0.0, 40.0, 10.0)
        // The canvas's y runs down, so a turn anticlockwise is below zero.
        assertEquals(-45f, Label(1, "S", frame, 45, null, false).clockwiseDegrees, 0f)
        assertEquals(0f, Label(1, "S", frame, 0, null, false).clockwiseDegrees, 0f)
    }

    @Test
    fun aRightAngleIsRoundedByItsRadius() {
        val bend = stroke(listOf(0.0 to 0.0, 20.0 to 0.0, 20.0 to 20.0), listOf(0.0, 4.0, 0.0)).outline()
        assertEquals(ScreenPoint(0.0, 0.0), bend.start)
        assertEquals(3, bend.steps.size)
        val entry = (bend.steps[0] as Step.Line).end
        val curve = bend.steps[1] as Step.Curve
        assertEquals(Step.Line(ScreenPoint(20.0, 20.0)), bend.steps[2])
        assertEquals(16.0, entry.x, 1e-9)
        assertEquals(4.0, curve.end.y, 1e-9)
        val x = (entry.x + 3 * curve.control.x + 3 * curve.otherControl.x + curve.end.x) / 8 - 16
        val y = (entry.y + 3 * curve.control.y + 3 * curve.otherControl.y + curve.end.y) / 8 - 4
        assertEquals(4.0, sqrt(x * x + y * y), 0.002)
    }

    @Test
    fun aSharpCornerTakesNoMoreThanHalfOfALeg() {
        val sharp = stroke(listOf(0.0 to 0.0, 10.0 to 0.0, 0.0 to 10.0), listOf(0.0, 5.0, 0.0)).outline()
        assertEquals(5.0, (sharp.steps[0] as Step.Line).end.x, 1e-9)
    }

    @Test
    fun aRingClosesAndAStraightLineStaysOne() {
        val ring = stroke(listOf(0.0 to 0.0, 20.0 to 0.0, 20.0 to 20.0, 0.0 to 20.0), List(4) { 4.0 }, isClosed = true).outline()
        assertEquals(8, ring.steps.size)
        assertEquals(ring.start, ring.steps.last().end)
        assertEquals(4.0, ring.start.x, 1e-9)
        assertEquals(0.0, ring.start.y, 1e-9)
        val straight = stroke(listOf(0.0 to 0.0, 10.0 to 0.0, 20.0 to 0.0), listOf(0.0, 4.0, 0.0)).outline()
        assertEquals(listOf(Step.Line(ScreenPoint(10.0, 0.0)), Step.Line(ScreenPoint(20.0, 0.0))), straight.steps)
        assertTrue(stroke(emptyList(), emptyList()).outline().steps.isEmpty())
        assertTrue(stroke(listOf(1.0 to 1.0), listOf(0.0)).outline().steps.isEmpty())
        for (points in listOf(listOf(0.0 to 0.0, 10.0 to 0.0, 0.0 to 0.0), listOf(0.0 to 0.0, 0.0 to 0.0, 5.0 to 5.0))) {
            assertEquals(2, stroke(points, listOf(0.0, 4.0, 0.0)).outline().steps.size)
        }
    }
}
