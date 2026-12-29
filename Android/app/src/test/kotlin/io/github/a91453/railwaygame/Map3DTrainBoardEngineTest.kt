package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Base64
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DTrainBoardLOD as Lod
import io.github.a91453.railwaygame.Map3DTrainBoardSlots as Slots
import io.github.a91453.railwaygame.Map3DTrainBoardText as Dots
import io.github.a91453.railwaygame.Map3DTrainDestination as Destination

/**
 * Decision 2368: the trains' lit destination signs. `train_board_ios.txt` is
 * what `Map3DTrainBoardTests.swift` writes: every word, dot, place and pick has
 * to come out the same here.
 */
class Map3DTrainBoardEngineTest {
    private companion object {
        /** iOS's own letters, out of its generated source. */
        val glyphs: Map3DBoardGlyphs by lazy {
            val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DBoardGlyphsData.swift").readText()
            Map3DBoardGlyphs(Base64.getMimeDecoder().decode(source.substringAfter("\"\"\"").substringBefore("\"\"\"")))
        }
        val dots by lazy { Dots(glyphs) }
        val ios: List<List<String>> by lazy {
            checkNotNull(Map3DTrainBoardEngineTest::class.java.classLoader?.getResource("train_board_ios.txt")).readText()
                .split("\n").filter { it.isNotEmpty() }.map { it.split("\t") }
        }

        fun rows(kind: String) = ios.filter { it[0] == kind }.also { assertTrue("no $kind", it.isNotEmpty()) }

        /** FNV-1a over a picture's bytes. */
        fun digest(bytes: ByteArray): String {
            var hash = 0xCBF29CE484222325uL
            for (byte in bytes) hash = (hash xor byte.toUByte().toULong()) * 0x100000001B3uL
            return hash.toString(16).padStart(16, '0')
        }

        const val LONG = "Limited Express Shin-Yatsushiro via Kumamoto and Shin-Tosu"
    }

    /** `state × 6364136223846793005 + 1442695040888963407`, as iOS's. */
    private class Seeded(private var state: ULong) {
        fun next(count: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % count.toULong()).toInt()
        }
    }

    @Test
    fun theLettersAreIosOwn() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DBoardGlyphsData.swift").readText()
        assertEquals(Regex("""// (\d+) glyphs""").find(source)!!.groupValues[1].toInt(), glyphs.count)
        val once = listOf("桜", "薬", "呉", "帰", "対", "区", "横", "数")
        assertEquals("none of them the font's box", once.size, once.map { glyphs.glyph(it) }.toSet().size)
        assertNull(glyphs.glyph("\uE000"))
        // Cut short, the letters before the cut are read and nothing fails.
        assertEquals(0, Map3DBoardGlyphs(ByteArray(0)).count)
        assertEquals(0, Map3DBoardGlyphs(byteArrayOf(0x41, 3)).count)
        assertEquals(0, Map3DBoardGlyphs(byteArrayOf(0x41, 3, 2, 0, 0)).count)
    }

    @Test
    fun theWordsAndTheirTurnsAreIosOwn() {
        val words = rows("W")
        assertEquals(Destination.Service.entries.map { it.rawValue }, words.map { it[1] })
        for (row in words) {
            val service = Destination.Service.entries.first { it.rawValue == row[1] }
            assertEquals(row.drop(2), Destination.Language.entries.map(service::word))
        }
        var sign: Destination? = null
        for (row in ios) {
            when (row[0]) {
                "D" -> {
                    fun part(at: Int) = row[at].ifEmpty { null }
                    sign = Destination(
                        Destination.Service.entries.firstOrNull { it.rawValue == row[1] },
                        Destination.Names(row[2], part(3), part(4), part(5)), RegionalBasemapMap.of(row[6]), dots,
                    )
                    assertEquals(row[7], sign.texts.joinToString("|"))
                }
                "U" -> {
                    val seconds = row[1].toDouble()
                    val shown = sign!!.shown(seconds)
                    assertEquals("$row", row[2].toInt(), shown?.index ?: -1)
                    assertEquals("$row", row[3].toDouble(), shown?.since ?: -1.0, 1e-6)
                    assertEquals("$row", row[4].toInt(), sign.shown(seconds, reduceMotion = true)?.index ?: -1)
                }
            }
        }
    }

    @Test
    fun aSignWithNothingToSayShowsNothing() {
        for (names in listOf(null, Destination.Names(""), Destination.Names("  \n"), Destination.Names("\uE000"))) {
            val none = Destination(null, names, RegionalBasemapMap.TAIWAN, dots)
            assertEquals(emptyList<String>(), none.texts)
            assertNull(none.shown(1.0))
        }
        val one = Destination(null, Destination.Names("臺中"), RegionalBasemapMap.TAIWAN, dots)
        assertEquals(listOf("台中"), one.texts)
        assertEquals(Destination.Turn(0, 0.0), one.shown(Double.NaN))
    }

    @Test
    fun everyDotIsIosOwn() {
        for (row in rows("T")) {
            val bitmap = dots.bitmap(row[1])
            val width = dots.width(row[1])
            assertEquals(row[1], row[2].toInt(), width)
            assertEquals(row[1], row[3], digest(bitmap))
            assertEquals(row[1], row[4].toInt(), bitmap.count { it.toInt() != 0 })
            val front = Dots.shown(width, 1.40f, 0.22f)
            val side = Dots.shown(width, 0.90f, 0.18f)
            assertEquals(row[1], row.subList(5, 9).map { it.toInt() }, listOf(front.first, front.count, side.first, side.count))
            assertEquals(row[1], row[9].toDouble(), Dots.litShare(bitmap, front.count), 1e-6)
        }
        val width = dots.width(LONG)
        for (row in rows("O")) {
            val offset = Dots.offset(width, row[1].toDouble())
            assertEquals("$row", row[2].toInt(), offset)
            assertEquals("$row", row[3], digest(dots.bitmap(LONG, offset)))
        }
    }

    @Test
    fun aTextRunsAlongOnlyWhenItHasTo() {
        assertFalse(Dots.runs(256))
        assertTrue(Dots.runs(257))
        assertEquals(0, Dots.offset(256, 100.0))
        assertEquals(0, Dots.offset(400, 100.0, reduceMotion = true))
        for (seconds in listOf(Double.NaN, Double.POSITIVE_INFINITY, -5.0, 1e300)) assertTrue(Dots.offset(400, seconds) in 0 until 448)
        val round = dots.width(LONG) + Dots.GAP
        assertArrayEquals(dots.bitmap(LONG), dots.bitmap(LONG, round))
        assertArrayEquals(dots.bitmap(LONG, round - 1), dots.bitmap(LONG, -1))
        for ((width, height) in listOf(0f to 1f, 1f to 0f, Float.NaN to 1f, 1f to Float.POSITIVE_INFINITY, -1f to 1f)) {
            assertEquals(Dots.Shown(0, 256), Dots.shown(10, width, height))
        }
        assertEquals(0.0, Dots.litShare(ByteArray(4_096), 0), 0.0)
    }

    @Test
    fun the129thTextTakesThePlaceOfTheOneUnseenLongest() {
        val slots = Slots()
        assertEquals(128, Slots.COUNT)
        for (index in 0 until 128) assertEquals(Slots.Place(index, true, null), slots.place("text $index"))
        assertEquals(Slots.Place(0, false, null), slots.place("text 0"))
        assertEquals(Slots.Place(1, true, "text 1"), slots.place("text 128"))
        assertEquals(128, slots.texts.size)
        assertFalse("text 1" in slots.texts)
        // The same 600 as iOS, in the same order.
        val ours = Slots()
        for (row in rows("S")) {
            val place = ours.place(row[1], row[2].toInt())
            assertEquals("$row", row.drop(3), listOf("${place.slot}", if (place.isStale) "1" else "0", place.evicted ?: "", "${place.x}", "${place.y}"))
        }
    }

    @Test
    fun aSignFadesAsIosDoes() {
        for (row in rows("B")) {
            val blend = Lod.blend(row[1].toDouble())
            assertEquals("$row", row[2].toDouble(), blend.letters, 1e-6)
            assertEquals("$row", row[3].toDouble(), blend.face, 1e-6)
        }
        assertEquals(0.51, Lod.blend(29.9).letters, 1e-6)
        assertEquals(Lod.Blend(0.5, 0.5), Lod.blend(30.0))
        assertEquals(Lod.Blend(0.0, 1.0), Lod.blend(120.0))
        for (distance in listOf(180.0, Double.NaN, Double.POSITIVE_INFINITY, -1.0)) assertEquals(Lod.Blend.NONE, Lod.blend(distance))
    }

    @Test
    fun theNearest24AreIosOwn() {
        val told = rows("P").groupBy { it[1].toInt() }
        // The slots' numbers come first out of the same row of numbers.
        val random = Seeded(2_368uL)
        repeat(600 - 129) {
            random.next(170)
            random.next(3)
        }
        var worst = 0.0
        for ((scene, reach) in listOf(40, 80, 160, 320, 640, 1_280, 1_600, 2_000).withIndex()) {
            fun point(within: Int): Lod.Point {
                val x = (random.next(2 * within) - within).toFloat() / 8f
                val y = (random.next(2 * within) - within).toFloat() / 8f / 4f
                return Lod.Point(x, y, (random.next(2 * within) - within).toFloat() / 8f)
            }
            val eye = point(100)
            val signs = List(80) {
                val centre = point(reach)
                val normal = point(8)
                Lod.Candidate(centre, normal, random.next(8) == 0)
            }
            val picks = Lod.picks(signs, eye, hidesOwnEnds = scene % 2 == 1)
            val his = told[scene].orEmpty()
            assertEquals("scene $scene", his.map { it[3].toInt() }, picks.map { it.index })
            assertTrue(picks.size <= Lod.MOST)
            for ((row, pick) in his.zip(picks)) {
                for ((at, mine) in listOf(pick.distance, pick.blend.letters, pick.blend.face).withIndex()) worst = maxOf(worst, abs(mine - row[4 + at].toDouble()))
            }
        }
        assertTrue("off iOS's by $worst", worst <= 1e-6)
        assertTrue("a full 24 in some", told.values.any { it.size == Lod.MOST })
        println("Train boards: ${ios.size} rows, off iOS's by $worst")
    }

    @Test
    fun theTrainsOwnEndsAreLeftOutInTheCab() {
        val eye = Lod.Point(0f, 0f, 0f)
        fun sign(x: Float, own: Boolean = false) = Lod.Candidate(Lod.Point(x, 0f, 0f), Lod.Point(-1f, 0f, 0f), own)
        assertEquals(listOf(1), Lod.picks(listOf(sign(3f, own = true), sign(4f)), eye, hidesOwnEnds = true).map { it.index })
        assertEquals(listOf(0, 1, 2), Lod.picks(listOf(sign(3f), sign(3f), sign(3f)), eye).map { it.index })
        assertEquals(emptyList<Lod.Pick>(), Lod.picks(listOf(sign(Float.NaN), sign(181f)), eye))
        assertTrue(Lod.hidesOwnEnds(Map3DFollowEngine.View.CAB))
        assertFalse(Lod.hidesOwnEnds(null))
    }
}
