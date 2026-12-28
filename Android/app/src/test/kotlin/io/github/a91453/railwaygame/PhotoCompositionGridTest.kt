package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.PhotoCompositionGrid.Line
import io.github.a91453.railwaygame.PhotoCompositionGrid.Stroke
import io.github.a91453.railwaygame.StringsAndWiringTestSources.source
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.pow

/** Decision 2333: the photo mode's composition lines, held to iOS's own (`PhotoCompositionGrid.swift`). */
class PhotoCompositionGridTest {
    private val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/PhotoCompositionGrid.swift").readText()

    // iOS's own figures

    /** A share as Swift writes it: `0`, `0.5`, `1.0 / 3`. */
    private fun share(text: String): Double = text.split(" / ").map(String::toDouble).reduce(Double::div)

    private fun table(name: String) = swift.substringAfter("public static let $name = [\n", "").ifEmpty {
        swift.substringAfter("public static let $name: [", "").substringAfter("] = [\n")
    }.substringBefore("\n    ]\n").lines().map { it.trim() }

    @Test
    fun theKindsAndTheirOrderAreTheSwiftSources() {
        assertEquals(Regex("""\n    case (\w+)(?=\n)""").findAll(swift).map { it.groupValues[1] }.toList(), PhotoCompositionGrid.entries.map { it.rawValue })
        val next = Regex("""\n        case \.(\w+): \.(\w+)(?=\n)""").findAll(swift).associate { it.groupValues[1] to it.groupValues[2] }
        assertEquals(next, PhotoCompositionGrid.entries.associate { it.rawValue to it.next.rawValue })
        assertEquals(listOf(PhotoCompositionGrid.THIRDS, PhotoCompositionGrid.THIRDS_AND_CROSS, PhotoCompositionGrid.OFF), PhotoCompositionGrid.entries.map { it.next })
    }

    @Test
    fun theLinesAreTheSwiftSourcesToTheLastBit() {
        val ios = table("thirdLines").map { row ->
            val (x1, y1, x2, y2) = Regex("""^Line\((.+), (.+), (.+), (.+)\),$""").find(row)!!.groupValues.drop(1).map(::share)
            Line(x1, y1, x2, y2)
        }
        assertEquals(4, ios.size)
        assertEquals(ios, PhotoCompositionGrid.THIRD_LINES)
        for (line in listOf(
            "public static let crossReach = ${PhotoCompositionGrid.CROSS_REACH}\n",
            "let reach = Self.crossReach * min(width, height)\n",
            "let x = reach / width, y = reach / height\n",
            "return Self.thirdLines + [Line(0.5 - x, 0.5, 0.5 + x, 0.5), Line(0.5, 0.5 - y, 0.5, 0.5 + y)]\n",
        )) assertTrue(line, line in swift)
    }

    @Test
    fun theStrokesAreTheSwiftSources() {
        val ios = table("strokes").map { row ->
            val (rgb, opacity, width) = Regex("""^Stroke\(rgb: 0x(\w{6}), opacity: ([0-9.]+), width: ([0-9.]+)\),$""").find(row)!!.destructured
            Stroke(rgb.toInt(16), opacity.toDouble(), width.toDouble())
        }
        assertEquals(3, ios.size)
        assertEquals(ios, PhotoCompositionGrid.STROKES)
    }

    // The same figures `PhotoCompositionGridTests.swift` holds iOS to

    private fun assertLines(expected: List<Line>, lines: List<Line>) {
        assertEquals(expected.size, lines.size)
        for ((a, b) in expected.zip(lines)) {
            for (side in listOf(Line::x1, Line::y1, Line::x2, Line::y2)) assertEquals(side(a), side(b), 1e-11)
        }
    }

    @Test
    fun theLinesLieOnTheThirdsAndTheCentre() {
        val third = 0.333333333333
        val twoThirds = 0.666666666667
        val thirds = listOf(
            Line(third, 0.0, third, 1.0), Line(twoThirds, 0.0, twoThirds, 1.0),
            Line(0.0, third, 1.0, third), Line(0.0, twoThirds, 1.0, twoThirds),
        )
        val crosses = listOf(
            Triple(390.0, 844.0, listOf(Line(0.465, 0.5, 0.535, 0.5), Line(0.5, 0.483827014218, 0.5, 0.516172985782))),
            Triple(844.0, 390.0, listOf(Line(0.483827014218, 0.5, 0.516172985782, 0.5), Line(0.5, 0.465, 0.5, 0.535))),
            Triple(1_024.0, 1_024.0, listOf(Line(0.465, 0.5, 0.535, 0.5), Line(0.5, 0.465, 0.5, 0.535))),
        )
        for ((width, height, cross) in crosses) {
            assertLines(emptyList(), PhotoCompositionGrid.OFF.lines(width, height))
            assertLines(thirds, PhotoCompositionGrid.THIRDS.lines(width, height))
            assertLines(thirds + cross, PhotoCompositionGrid.THIRDS_AND_CROSS.lines(width, height))
        }
        for ((width, height) in listOf(0.0 to 400.0, 400.0 to 0.0, -1.0 to 400.0, Double.NaN to 400.0, 400.0 to Double.POSITIVE_INFINITY)) {
            for (grid in PhotoCompositionGrid.entries) assertEquals("$width x $height", emptyList<Line>(), grid.lines(width, height))
        }
    }

    @Test
    fun theLinesShowOnAnySky() {
        fun over(behind: List<Double>, stroke: Stroke) =
            behind.zip(listOf(16, 8, 0)) { own, shift -> own + ((stroke.rgb shr shift and 0xFF) / 255.0 - own) * stroke.opacity }
        fun luminance(colour: List<Double>) = colour.zip(listOf(0.2126, 0.7152, 0.0722)) { c, share ->
            share * if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        }.sum()
        fun contrast(a: List<Double>, b: List<Double>): Double {
            val (low, high) = listOf(luminance(a), luminance(b)).sorted()
            return (high + 0.05) / (low + 0.05)
        }
        for (grey in 0..255) {
            val behind = List(3) { grey / 255.0 }
            val edge = PhotoCompositionGrid.STROKES.dropLast(1).fold(behind, ::over)
            val line = over(edge, PhotoCompositionGrid.STROKES.last())
            assertTrue("grey $grey", maxOf(contrast(line, edge), contrast(edge, behind), contrast(line, behind)) >= 3.0)
        }
    }

    // The app

    @Test
    fun theLinesTakeNoTouch_stayAsTheButtonsGo_andAreNotInThePicture() {
        val bar = source("ui/components/PhotoModeBar.kt")
        val drawn = bar.indexOf("if (mode.grid != PhotoCompositionGrid.OFF) CompositionGrid(mode.grid)")
        assertTrue("before the buttons are put away", drawn in 1 until bar.indexOf("if (!mode.showsControls) {"))
        val overlay = bar.substringAfter("private fun CompositionGrid(").substringBefore("\n}\n")
        assertTrue(overlay.contains("Canvas(Modifier.fillMaxSize()) {"))
        for (word in listOf("clickable", "pointerInput", "semantics", "contentDescription")) assertFalse(word, overlay.contains(word))
        // The picture is read from the map's own texture; the lines are drawn nowhere but in the bar.
        assertTrue(source("FilamentMap3D.kt").contains("surfaceView.bitmap?.let { PhotoPicture(it, seen) }"))
        for (file in listOf("FilamentMap3D.kt", "PhotoPictures.kt")) assertFalse(file, source(file).contains("PhotoCompositionGrid"))
    }

    @Test
    fun theButtonSaysWhatIsShown() {
        val button = source("ui/components/PhotoModeBar.kt").substringAfter("horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)")
            .substringBefore("glyph = AlongGlyph.Close")
        for (part in listOf(
            "glyph = AlongGlyph.PhotoGrid", "contentDescription = PhotoCompositionGrid.name(words)", "onClick = mode::changeGrid",
            "stateDescription = mode.grid.title(words)", "onClick(label = PhotoCompositionGrid.hint(words), action = null)",
        )) assertTrue(part, button.contains(part))
        assertEquals("a finger's room", 48f, MIN_TOUCH_TARGET_DP.value)
    }

    /** The two apps say the same: English and Chinese as the Swift source has them, Japanese as its table does. */
    @Test
    fun theWordsAreTheSwiftSources() {
        val here = (listOf<(DisplayLanguage) -> String>(PhotoCompositionGrid::name, PhotoCompositionGrid::hint) + PhotoCompositionGrid.entries.map { it::title })
            .map { said -> Triple(said(DisplayLanguage.ENGLISH), said(DisplayLanguage.TRADITIONAL_CHINESE), said(DisplayLanguage.JAPANESE)) }
        val ios = Regex("""language\.text\("([^"]+)", "([^"]+)"\)""").findAll(swift).map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(ios, here.map { it.first to it.second })
        val japanese = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles()!!.flatMap { it.readLines() }.toSet()
        for ((english, _, said) in here) assertTrue(english, "$english\t$said" in japanese)
    }
}
