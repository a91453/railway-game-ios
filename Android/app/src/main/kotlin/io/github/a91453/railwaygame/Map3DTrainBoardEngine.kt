package io.github.a91453.railwaygame

import java.text.Normalizer
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

// Decision 2368: the trains' lit destination signs: what they say, their dots,
// the one picture the dots are kept on, and which signs are drawn how far off.
//
// This file is the numbers alone, line by line iOS's `Map3DTrainDestination.swift`,
// `Map3DTrainBoardText.swift` and `Map3DTrainBoardLOD.swift`; change both
// together (`train_board_ios.txt` compares them). Nothing draws them yet.

/**
 * The boards' letters on 16 cells a side, read from [packed]: iOS's
 * `Map3DBoardGlyphs.packed` out of its Base64 (each: the character in UTF-8, its
 * width less one, its rectangles' count, then two bytes a rectangle).
 */
internal class Map3DBoardGlyphs(packed: ByteArray) {
    data class Rectangle(val x: Int, val y: Int, val width: Int, val height: Int)
    data class Glyph(val width: Int, val rectangles: List<Rectangle>)
    class Line(val width: Int, val rectangles: List<Rectangle>)

    private val glyphs = HashMap<String, Glyph>()

    init {
        fun byte(at: Int) = packed[at].toInt() and 0xFF
        var index = 0
        while (index < packed.size) {
            val lead = byte(index)
            val length = if (lead < 0x80) 1 else if (lead < 0xE0) 2 else if (lead < 0xF0) 3 else 4
            if (index + length + 2 > packed.size) break
            val character = normal(String(packed, index, length, Charsets.UTF_8))
            index += length
            val width = byte(index) + 1
            val count = byte(index + 1)
            index += 2
            if (index + 2 * count > packed.size) break
            glyphs[character] = Glyph(width, List(count) { n ->
                val place = byte(index + 2 * n)
                val size = byte(index + 2 * n + 1)
                Rectangle(place shr 4, place and 15, (size shr 4) + 1, (size and 15) + 1)
            })
            index += 2 * count
        }
    }

    val count: Int get() = glyphs.size

    fun glyph(character: String): Glyph? = glyphs[normal(character)]

    /** [text] on one line; a character with no glyph is left out. */
    fun layout(text: String): Line {
        var x = 0
        val rectangles = ArrayList<Rectangle>()
        for (character in characters(text)) {
            if (isSpace(character)) {
                x += SPACE_WIDTH
                continue
            }
            val glyph = glyphs[character] ?: continue
            glyph.rectangles.mapTo(rectangles) { Rectangle(x + it.x, it.y, it.width, it.height) }
            x += glyph.width
        }
        return Line(x, rectangles)
    }

    companion object {
        const val GRID = 16
        const val SPACE_WIDTH = 5

        private fun normal(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFC)

        private fun isSpace(character: String): Boolean {
            val point = character.codePointAt(0)
            return Character.isWhitespace(point) || Character.isSpaceChar(point)
        }

        /** What iOS takes as one character: a letter with the marks that follow it, one written in two as one. */
        private fun characters(text: String): List<String> {
            val all = normal(text)
            val found = ArrayList<String>()
            var index = 0
            while (index < all.length) {
                var end = index + Character.charCount(all.codePointAt(index))
                while (end < all.length) {
                    val next = all.codePointAt(end)
                    val isMark = when (Character.getType(next).toByte()) {
                        Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK -> true
                        else -> false
                    }
                    if (!isMark) break
                    end += Character.charCount(next)
                }
                found.add(all.substring(index, end))
                index = end
            }
            return found
        }
    }
}

/** One sign's text as dots, 255 lit and 0 not, a glyph's cell to a dot. */
internal class Map3DTrainBoardText(private val glyphs: Map3DBoardGlyphs) {
    /** [text]'s width in dots. */
    fun width(text: String): Int = glyphs.layout(text).width

    /** [text] as [COLUMNS] × [ROWS] bytes, row by row from the top left: in the middle when it fits, or [offset] dots along its run. */
    fun bitmap(text: String, offset: Int = 0): ByteArray {
        val dots = ByteArray(COLUMNS * ROWS)
        val line = glyphs.layout(text)
        fun draw(left: Int) {
            for (r in line.rectangles) {
                val first = max(0, left + r.x)
                val end = min(COLUMNS, left + r.x + r.width)
                if (first >= end) continue
                for (y in max(0, r.y) until min(ROWS, r.y + r.height)) dots.fill(-1, y * COLUMNS + first, y * COLUMNS + end)
            }
        }
        if (runs(line.width)) {
            val round = line.width + GAP
            val along = Math.floorMod(offset, round)
            draw(-along)
            draw(round - along)
        } else {
            draw((COLUMNS - line.width) / 2)
        }
        return dots
    }

    /** The dots a sign shows: from [first], [count] across. */
    data class Shown(val first: Int, val count: Int)

    companion object {
        /** The dots a sign's picture holds, across and down. */
        const val COLUMNS = 256
        const val ROWS = Map3DBoardGlyphs.GRID

        /** Between the end of a text that runs along and its start coming round again, in dots. */
        const val GAP = 48

        /** A text that runs along stands still this long first, in seconds, then goes this many dots a second. */
        const val HOLD = 1.0
        const val DOTS_PER_SECOND = 40.0

        fun runs(width: Int): Boolean = width > COLUMNS

        /** How far a text [width] dots wide has run along [seconds] after it came up. */
        fun offset(width: Int, seconds: Double, reduceMotion: Boolean = false): Int {
            if (!runs(width) || reduceMotion || !seconds.isFinite() || seconds <= HOLD) return 0
            val round = (width + GAP).toDouble()
            val since = seconds % (HOLD + round / DOTS_PER_SECOND)
            return if (since <= HOLD) 0 else min(floor((since - HOLD) * DOTS_PER_SECOND).toInt(), width + GAP - 1)
        }

        /** How long a text [width] dots wide takes to be read once. */
        fun showing(width: Int, least: Double, reduceMotion: Boolean = false): Double {
            if (!runs(width) || reduceMotion) return least
            return max(least, HOLD + (width + GAP) / DOTS_PER_SECOND)
        }

        /** The dots a sign [width] by [height] metres shows: square ones, or all of a longer text's; always round the middle. */
        fun shown(textWidth: Int, width: Float, height: Float): Shown {
            if (!width.isFinite() || !height.isFinite() || width <= 0 || height <= 0) return Shown(0, COLUMNS)
            val square = floor(min(width / height, COLUMNS.toFloat()) * ROWS).toInt()
            var count = min(COLUMNS, max(max(square, textWidth), 1))
            if ((COLUMNS - count) % 2 != 0) count = min(COLUMNS, count + 1)
            return Shown((COLUMNS - count) / 2, count)
        }

        /** The share of [count] columns' dots that are lit, 0 to 1. */
        fun litShare(bitmap: ByteArray, count: Int = COLUMNS): Double =
            if (count <= 0) 0.0 else min(1.0, bitmap.count { it.toInt() != 0 }.toDouble() / (count * ROWS))
    }
}

/** Which text is where on the one picture ([WIDTH] × [HEIGHT]) of all the signs' dots: the text unseen longest gives up its place to a new one. */
internal class Map3DTrainBoardSlots {
    data class Place(
        val slot: Int,
        /** Whether its dots have to be written: the text is new here, or has run along since. */
        val isStale: Boolean,
        /** The text that gave up its place. */
        val evicted: String?,
    ) {
        val x: Int get() = slot % ACROSS * Map3DTrainBoardText.COLUMNS
        val y: Int get() = slot / ACROSS * Map3DTrainBoardText.ROWS
    }

    private class Entry(val text: String, var offset: Int, var used: Long)

    private val entries = ArrayList<Entry>()
    private val slots = HashMap<String, Int>()
    private var clock = 0L

    /** The texts held, by place. */
    val texts: List<String> get() = entries.map { it.text }

    /** [text]'s place, [offset] dots along, now the one seen last. */
    fun place(text: String, offset: Int = 0): Place {
        clock += 1
        slots[text]?.let { slot ->
            val entry = entries[slot]
            val isStale = entry.offset != offset
            entry.offset = offset
            entry.used = clock
            return Place(slot, isStale, null)
        }
        val entry = Entry(text, offset, clock)
        if (entries.size < COUNT) {
            entries.add(entry)
            slots[text] = entries.size - 1
            return Place(entries.size - 1, true, null)
        }
        var oldest = 0
        for (index in entries.indices) if (entries[index].used < entries[oldest].used) oldest = index
        val evicted = entries[oldest].text
        slots.remove(evicted)
        slots[text] = oldest
        entries[oldest] = entry
        return Place(oldest, true, evicted)
    }

    companion object {
        const val WIDTH = 1_024
        const val HEIGHT = 512
        const val ACROSS = WIDTH / Map3DTrainBoardText.COLUMNS
        const val COUNT = ACROSS * (HEIGHT / Map3DTrainBoardText.ROWS)
    }
}

/** Which signs are drawn and how, by how far off they are. */
internal object Map3DTrainBoardLOD {
    /** To here a sign's letters are drawn, in metres from the eye; from [FADE] it fades, and past [REACH] there is none. */
    const val LETTERS = 30.0
    const val FADE = 120.0
    const val REACH = 180.0

    /** The letters give way to the plain face over this many metres, half of them each side of [LETTERS]. */
    const val CROSSFADE = 10.0

    /** The most signs drawn at once. */
    const val MOST = 24

    /** How strongly a sign shows its letters and its plain face, each 0 to 1. */
    data class Blend(val letters: Double, val face: Double) {
        companion object {
            val NONE = Blend(0.0, 0.0)
        }
    }

    fun blend(distance: Double): Blend {
        if (!(distance >= 0 && distance < REACH)) return Blend.NONE
        val near = min(1.0, max(0.0, (LETTERS + CROSSFADE / 2 - distance) / CROSSFADE))
        val far = min(1.0, max(0.0, (REACH - distance) / (REACH - FADE)))
        return Blend(near, (1 - near) * far)
    }

    /** A place or a way in the scene's metres: x east, y up, z south. */
    data class Point(val x: Float, val y: Float, val z: Float)

    data class Candidate(
        val centre: Point,
        /** The way it faces. */
        val normal: Point,
        /** Whether it is on an end of the train the camera follows. */
        val isOwnEnd: Boolean = false,
    )

    /** [index]: its place among the candidates. */
    data class Pick(val index: Int, val distance: Double, val blend: Blend)

    /** Whether the followed train's own end signs are left out: from its cab they would be read from behind. */
    fun hidesOwnEnds(view: Map3DFollowEngine.View?): Boolean = view == Map3DFollowEngine.View.CAB

    /** The signs of [candidates] to draw for an eye at [eye]: those that face it within [REACH], nearest first, at most [MOST]. */
    fun picks(candidates: List<Candidate>, eye: Point, hidesOwnEnds: Boolean = false): List<Pick> {
        val picks = ArrayList<Pick>()
        for ((index, sign) in candidates.withIndex()) {
            if (hidesOwnEnds && sign.isOwnEnd) continue
            val x = eye.x.toDouble() - sign.centre.x.toDouble()
            val y = eye.y.toDouble() - sign.centre.y.toDouble()
            val z = eye.z.toDouble() - sign.centre.z.toDouble()
            if (!(x * sign.normal.x.toDouble() + y * sign.normal.y.toDouble() + z * sign.normal.z.toDouble() > 0)) continue
            val distance = sqrt(x * x + y * y + z * z)
            val blend = blend(distance)
            if (blend == Blend.NONE) continue
            picks.add(Pick(index, distance, blend))
        }
        picks.sortWith(compareBy({ it.distance }, { it.index }))
        return if (picks.size > MOST) ArrayList(picks.subList(0, MOST)) else picks
    }
}

/** What a sign says: a text for each of its map's languages, none twice, one after another. */
internal class Map3DTrainDestination(
    service: Service?,
    names: Names?,
    region: RegionalBasemapMap?,
    dots: Map3DTrainBoardText,
) {
    enum class Language { CHINESE, JAPANESE, ENGLISH, FINNISH, SWEDISH }

    /** The kind of service a sign names beside the station; a metro's names none. */
    enum class Service(val rawValue: String, private val words: List<String>) {
        LOCAL("local", listOf("區間", "普通", "Local", "Lähijuna", "Närtåg")),
        FAST_LOCAL("fastLocal", listOf("區間快", "区間快速", "Fast Local", "Lähijuna", "Närtåg")),
        ORDINARY("ordinary", listOf("普通", "普通", "Local", "Lähijuna", "Närtåg")),
        RAPID("rapid", listOf("快速", "快速", "Rapid", "Pikajuna", "Snälltåg")),
        LIMITED_EXPRESS("limitedExpress", listOf("特急", "特急", "Limited Express", "Pikajuna", "Snälltåg")),
        TZE_CHIANG("tzeChiang", listOf("自強", "自強", "Tze-Chiang", "Tze-Chiang", "Tze-Chiang")),
        TAROKO("taroko", listOf("太魯閣", "太魯閣", "Taroko", "Taroko", "Taroko")),
        PUYUMA("puyuma", listOf("普悠瑪", "普悠瑪", "Puyuma", "Puyuma", "Puyuma")),
        CHU_KUANG("chuKuang", listOf("莒光", "莒光", "Chu-Kuang", "Chu-Kuang", "Chu-Kuang")),
        HIGH_SPEED("highSpeed", listOf("高鐵", "高鉄", "HSR", "HSR", "HSR")),
        SHINKANSEN("shinkansen", listOf("新幹線", "新幹線", "Shinkansen", "Shinkansen", "Shinkansen")),
        DIRECT("direct", listOf("直達", "直通", "Express", "Pikajuna", "Snälltåg")),
        INTER_CITY("interCity", listOf("IC", "IC", "IC", "IC", "IC")),
        PENDOLINO("pendolino", listOf("Pendolino", "Pendolino", "Pendolino", "Pendolino", "Pendolino")),
        NIGHT("night", listOf("夜車", "夜行", "Night Train", "Yöjuna", "Nattåg")),

        /** A ring line's train, which ends nowhere. */
        LOOP("loop", listOf("環狀", "環状", "Loop", "Rengas", "Ring")),

        /** A train running empty. */
        EMPTY("empty", listOf("回送", "回送", "Not in Service", "Ei matkustajille", "Ej i trafik")),
        ;

        fun word(language: Language): String = words[language.ordinal]
    }

    /** A station's names, as far as they are known: [own] what the game calls it, [latin] its English one and a Finnish station's own. */
    data class Names(val own: String, val chinese: String? = null, val japanese: String? = null, val latin: String? = null) {
        fun name(language: Language): String = when (language) {
            Language.CHINESE -> chinese
            Language.JAPANESE -> japanese
            Language.ENGLISH, Language.FINNISH, Language.SWEDISH -> latin
        } ?: own
    }

    data class Turn(val index: Int, val since: Double)

    val texts: List<String>
    private val widths: List<Int>

    init {
        val said = LinkedHashSet<String>()
        for (language in languages(region).ifEmpty { listOf(null) }) {
            val word = language?.let { service?.word(it) }
            val name = names?.let { if (language == null) it.own else it.name(language) }
            // As the platforms' boards write it: 臺 as 台.
            said.add(listOfNotNull(word, name).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" ").replace('臺', '台'))
        }
        val lit = said.map { it to dots.width(it) }.filter { it.second > 0 }
        texts = lit.map { it.first }
        widths = lit.map { it.second }
    }

    /** Which text shows [seconds] on, and how long it has been up; `null` for a sign with nothing to say. With Reduce Motion the first, still. */
    fun shown(seconds: Double, reduceMotion: Boolean = false): Turn? {
        if (texts.isEmpty()) return null
        if (reduceMotion || !seconds.isFinite()) return Turn(0, 0.0)
        val turns = widths.map { Map3DTrainBoardText.showing(it, TURN) }
        val round = turns.sum()
        var left = seconds % round
        if (left < 0) left += round
        for ((index, turn) in turns.withIndex()) {
            if (left < turn) return Turn(index, left)
            left -= turn
        }
        return Turn(0, 0.0)
    }

    companion object {
        /** How long each language shows, in seconds (longer for a text that runs along the sign). */
        const val TURN = 3.0

        /** The languages of [region]'s signs, the first the one that stays with Reduce Motion; none for a map of no real place. */
        fun languages(region: RegionalBasemapMap?): List<Language> = when (region) {
            RegionalBasemapMap.TAIWAN, RegionalBasemapMap.HONG_KONG -> listOf(Language.CHINESE, Language.ENGLISH)
            RegionalBasemapMap.KYUSHU, RegionalBasemapMap.KANSAI -> listOf(Language.JAPANESE, Language.ENGLISH)
            RegionalBasemapMap.ROVANIEMI -> listOf(Language.FINNISH, Language.SWEDISH, Language.ENGLISH)
            null -> emptyList()
        }
    }
}
