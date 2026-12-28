package io.github.a91453.railwaygame

import androidx.compose.ui.graphics.compositeOver
import io.github.a91453.railwaygame.RailPassportStampEmblem.Command
import io.github.a91453.railwaygame.RailPassportStampEmblem.Point
import io.github.a91453.railwaygame.RailPassportStampEmblem.Tone
import io.github.a91453.railwaygame.ui.panels.emblemColor
import io.github.a91453.railwaygame.ui.panels.emblemSquare
import io.github.a91453.railwaygame.ui.panels.stampInk
import io.github.a91453.railwaygame.ui.theme.DaylightTransitLightColors
import io.github.a91453.railwaygame.ui.theme.SlateCockpitDarkColors
import io.github.a91453.railwaygame.ui.theme.contrastRatio
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2329: the stamps' emblems, held to iOS's own table (`RailPassportStampEmblems.swift`). */
class RailPassportStampEmblemTest {
    private val emblems = RailPassportStampEmblems.emblems
    private val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RailPassportStampEmblems.swift").readText()

    @Test
    fun theTableIsTheSwiftSourcesCharacterByCharacter() {
        val entry = Regex("""^ {8}\.init\(id: "([^"]*)", label: \.init\("([^"]*)", "([^"]*)", "([^"]*)"\), layers: \[$""")
        val layer = Regex("""^ {12}\.(fill|stroke)\(\.(\w+), (?:([0-9.]+), )?"([^"]*)"\),$""")
        val table = swift.substringAfter("public static let emblems: [RailPassportStampEmblem] = [\n").substringBefore("\n    ]\n").lines()
        val ios = table.filter { it != "        ])," }.map { line ->
            entry.find(line)?.let { "stamp|" + it.groupValues.drop(1).joinToString("|") }
                ?: layer.find(line)?.let { found ->
                    val (paint, tone, width, path) = found.destructured
                    "$paint|$tone|${width.ifEmpty { null }?.toFloat()}|$path"
                }
                ?: error("Not read: $line")
        }
        val here = emblems.flatMap { emblem ->
            listOf("stamp|${emblem.id}|${emblem.label.english}|${emblem.label.chinese}|${emblem.label.japanese}") +
                emblem.layers.map { "${if (it.width == null) "fill" else "stroke"}|${it.tone.rawValue}|${it.width}|${it.path}" }
        }
        assertEquals("15 stamps and 44 layers", 59, ios.size)
        assertEquals(ios, here)
    }

    @Test
    fun theFiguresAreTheSwiftSources() {
        for (line in listOf(
            "static let goldEdge = ${RailPassportStampEmblem.GOLD_EDGE}\n",
            "static let lockedWidth = ${RailPassportStampEmblem.LOCKED_WIDTH}\n",
            "static let lockedDash = ${RailPassportStampEmblem.LOCKED_DASH}\n",
            "static let lockedOpacity = ${RailPassportStampEmblem.LOCKED_OPACITY}\n",
            "side * (1 - ${RailPassportStampEmblem.SIDE}) / 2\n",
            "(frame == .vermilionTorii ? side * 0.10 : 0), side * ${RailPassportStampEmblem.SIDE})\n",
        )) assertTrue(line, line in swift)
        assertEquals(0.10f, RailPassportStampEmblem.GATE_DROP)
        for (frame in StationPassportFrame.entries) {
            val square = emblemSquare(100f, frame)
            assertEquals(56f, square.width, 1e-4f)
            assertEquals(56f, square.height, 1e-4f)
            assertEquals(22f, square.left, 1e-4f)
            assertEquals(if (frame == StationPassportFrame.VERMILION_TORII) 32f else 22f, square.top, 1e-4f)
        }
    }

    @Test
    fun eachStampHasItsEmblemInTheCataloguesOrder() {
        assertEquals(RailPassportStampCatalogue.stamps.map { it.id }, emblems.map { it.id })
        assertNull(RailPassportStampEmblems.emblem("nowhere"))
        for (language in AdvisorLanguage.entries) {
            val stamps = RailPassportPresenter(RailPassportProgress.EMPTY, language).regions.flatMap { it.stamps }
            assertEquals(emblems.map { it.id }.toSet(), stamps.map { it.emblem?.id }.toSet())
            assertTrue(stamps.all { it.emblem?.id == it.id && !it.emblemLabel.isNullOrBlank() })
            assertEquals(15, stamps.map { it.emblemLabel }.toSet().size)
        }
    }

    @Test
    fun everyPathIsReadAndStaysInItsSquare() {
        for (layer in emblems.flatMap { it.layers }) {
            assertEquals(layer.path, layer.path.count(Char::isLetter), layer.commands.size)
            assertFalse(layer.commands.isEmpty())
            for (point in layer.commands.flatMap(::reach)) assertTrue("$point in ${layer.path}", point.x in 0f..1f && point.y in 0f..1f)
        }
    }

    /** The points a command names, and how far a round one reaches. */
    private fun reach(command: Command): List<Point> {
        fun box(at: Point, x: Float, y: Float) = listOf(Point(at.x - x, at.y - y), Point(at.x + x, at.y + y))
        return when (command) {
            is Command.Move -> listOf(command.to)
            is Command.Line -> listOf(command.to)
            is Command.Quad -> listOf(command.control, command.to)
            is Command.Cubic -> listOf(command.first, command.second, command.to)
            Command.Close -> emptyList()
            is Command.Arc -> box(command.center, command.radius, command.radius)
            is Command.Oval ->
                if (command.degrees == 0f) box(command.center, command.radiusX, command.radiusY)
                else maxOf(command.radiusX, command.radiusY).let { box(command.center, it, it) }
        }
    }

    /** iOS's own cases (`RailPassportStampEmblemTests.swift`). */
    @Test
    fun thePathsAreReadStepByStep() {
        fun read(path: String) = RailPassportStampEmblem.commands(path)
        assertEquals(
            listOf(
                Command.Move(Point(0f, 1f)), Command.Line(Point(0.5f, 0.25f)), Command.Quad(Point(0.1f, 0.2f), Point(0.3f, 0.4f)),
                Command.Cubic(Point(0.1f, 0.2f), Point(0.3f, 0.4f), Point(0.5f, 0.6f)), Command.Close,
            ),
            read("M0 1 L0.5 0.25 Q0.1 0.2 0.3 0.4 C0.1 0.2 0.3 0.4 0.5 0.6 Z"),
        )
        assertEquals(
            listOf(
                Command.Arc(Point(0.3f, 0.6f), 0.2f, 180f, 360f), Command.Oval(Point(0.5f, 0.4f), 0.1f, 0.1f, 0f),
                Command.Oval(Point(0.5f, 0.4f), 0.2f, 0.1f, -55f),
            ),
            read("A0.3 0.6 0.2 180 360 O0.5 0.4 0.1 E0.5 0.4 0.2 0.1 -55"),
        )
        for (wrong in listOf(
            "", " ", "X0 0", "M0", "M0 0 0", "M0 x", "M0 nan", "M 0 0", "M0  0", "m0 0", "Z", "L0 0", "Z1", "M0 0 Z L1 1", "O0.5 0.5 0.1 L1 1",
        )) assertNull(wrong, read(wrong))
    }

    @Test
    fun aGoldFillHasAnEdgeAndALockedStampIsGreyDashesAlone() {
        for (emblem in emblems) {
            assertEquals(emblem.id, 2, emblem.layers.map { it.tone }.toSet().size)
            assertTrue(emblem.id, emblem.layers.any { it.tone == Tone.PRIMARY })
            assertTrue(emblem.marks(true).none { it.isDashed })
            val locked = emblem.marks(false)
            assertEquals("the whole of it, in outline", emblem.layers.map { it.commands }, locked.map { it.commands })
            assertTrue(emblem.id, locked.all { it.tone == Tone.PRIMARY && it.width == 0.04f && it.isDashed })
        }
        val anchor = RailPassportStampEmblems.emblem("jp-kansai:city:kobe")!!.marks(true)
        assertEquals(listOf(Tone.GOLD_FILL, Tone.PRIMARY, Tone.PRIMARY), anchor.map { it.tone })
        assertEquals(listOf(null, 0.02f, 0.07f), anchor.map { it.width })
    }

    /** On the stamp's own tint, all but the gold fill, whose edge is what shows on a light card. */
    @Test
    fun theAccentsCanBeSeenInBothThemes() {
        for (c in listOf(SlateCockpitDarkColors, DaylightTransitLightColors)) {
            for (stamp in RailPassportStampCatalogue.stamps) {
                val ink = stampInk(stamp.frameShape, c)
                val ground = ink.copy(alpha = 0.14f).compositeOver(c.surfaceInset)
                for (tone in RailPassportStampEmblems.emblem(stamp.id)!!.layers.map { it.tone }.toSet() - Tone.GOLD_FILL) {
                    val ratio = contrastRatio(emblemColor(tone, ink, c), ground)
                    assertTrue("${stamp.id} $tone: $ratio", ratio >= 3.0)
                }
            }
        }
    }

    /** The row is read as one, the emblem's label after the stamp's name; the picture says nothing itself. */
    @Test
    fun thePageDrawsAndReadsIt() {
        val page = StringsAndWiringTestSources.source("ui/panels/RailPassportPage.kt")
        for (line in listOf(
            "listOfNotNull(stamp.name, stamp.emblemLabel, stamp.state)", "stamp.emblemLabel?.let { PassportNote(it) }",
            "startAngleDegrees = command.start, sweepAngleDegrees = command.end - command.start, forceMoveTo = true",
        )) assertTrue(line, line in page)
    }
}
