package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrainBoardLOD.Point
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.Executor
import java.util.concurrent.RejectedExecutionException

/** Decision 2376: what a train's signs say: of [region]'s languages, [service] and the station of [names]. */
internal data class TrainBoardSays(
    val service: Map3DTrainDestination.Service?,
    val names: Map3DTrainDestination.Names?,
    val region: RegionalBasemapMap?,
)

/**
 * The pages a sign shows in turn: its languages' texts, one too long for a sign's mesh
 * ([TrainBoardMesh.MOST_RECTANGLES]) or for its dots in parts, broken between words where it can be.
 */
internal class TrainBoardScript(says: TrainBoardSays, private val glyphs: Map3DBoardGlyphs) {
    class Page(val text: String, val width: Int)

    val pages: List<Page>

    /** How many of them the first language's text takes. */
    private val firstPages: Int

    /** The share of its dots a sign lights, the mean of its pages': seen from afar it does not flicker as they change. */
    val litShare: Float

    init {
        val texts = Map3DTrainDestination(says.service, says.names, says.region, Map3DTrainBoardText(glyphs)).texts
        val shares = ArrayList<Float>()
        val byText = texts.map(::parts).filter { it.isNotEmpty() }
        firstPages = byText.firstOrNull()?.size ?: 0
        pages = byText.flatten().map { text ->
            val line = glyphs.layout(text)
            val shown = Map3DTrainBoardText.shown(line.width, TrainBoardAnchors.FRONT_WIDTH, TrainBoardAnchors.FRONT_HEIGHT).count
            shares += line.rectangles.sumOf { it.width * it.height } / (shown * Map3DTrainBoardText.ROWS).toFloat()
            Page(text, line.width)
        }
        litShare = if (shares.isEmpty()) 0f else shares.average().toFloat().coerceIn(0f, 1f)
    }

    /** The page [seconds] on, `null` with nothing to say. With Reduce Motion the first language alone: still, unless it takes more than one. */
    fun shown(seconds: Double, reduceMotion: Boolean): Page? {
        if (pages.isEmpty()) return null
        val turning = if (reduceMotion) firstPages else pages.size
        if (turning <= 1 || !seconds.isFinite()) return pages[0]
        return pages[(seconds.mod(turning * Map3DTrainDestination.TURN) / Map3DTrainDestination.TURN).toInt().coerceIn(0, turning - 1)]
    }

    private fun fits(text: String): Boolean {
        val line = glyphs.layout(text)
        return line.rectangles.isNotEmpty() && line.rectangles.size <= TrainBoardMesh.MOST_RECTANGLES && line.width <= Map3DTrainBoardText.COLUMNS
    }

    private fun parts(text: String): List<String> {
        if (glyphs.layout(text).rectangles.isEmpty()) return emptyList()
        if (fits(text)) return listOf(text)
        val parts = ArrayList<String>()
        fun add(part: String) {
            if (glyphs.layout(part).rectangles.isNotEmpty()) parts += part
        }
        var part = ""
        for (word in text.split(' ').filter { it.isNotEmpty() }) {
            val longer = if (part.isEmpty()) word else "$part $word"
            if (fits(longer)) {
                part = longer
                continue
            }
            add(part)
            part = ""
            if (fits(word)) {
                part = word
                continue
            }
            // A word longer than a sign: letter by letter.
            var at = 0
            while (at < word.length) {
                val end = at + Character.charCount(word.codePointAt(at))
                val letter = word.substring(at, end)
                if (part.isNotEmpty() && !fits(part + letter)) {
                    add(part)
                    part = ""
                }
                part += letter
                at = end
            }
        }
        add(part)
        return parts
    }
}

/**
 * Decision 2376: which of the trains' signs are in the scene, and with what: at most
 * [Map3DTrainBoardLOD.MOST], each keeping its place from frame to frame. A text's mesh is made once,
 * on [worker], and kept while it is among the [KEPT] seen last; until it is there the sign shows its plain
 * face. [M] is a mesh on the GPU, so all but [Hand] runs in a test. The main thread's own.
 */
internal class TrainBoardLayer<M : Any>(private val hand: Hand<M>, private val worker: Executor) {
    /** What the layer has done to the scene. */
    interface Hand<M> {
        fun upload(mesh: PackedMesh3D): M
        fun drop(mesh: M)

        /** Puts the sign of [slot] on the car [car], its letters away. */
        fun mount(slot: Int, car: Int, sign: TrainBoardSign)

        /** The sign shows [mesh], [columns] dots across its width; `null` puts its letters away. */
        fun letters(slot: Int, sign: TrainBoardSign, mesh: M?, columns: Int)

        /** How brightly its letters and its face glow, 1 for a sign at night. */
        fun light(slot: Int, letters: Float, face: Float)

        /** Takes the sign of [slot] out of the scene; nothing of it still draws a mesh of [upload]. */
        fun clear(slot: Int)
    }

    private class Stood(val car: Int, val sign: TrainBoardSign, val script: TrainBoardScript)

    private class Slot(val car: Int, val sign: TrainBoardSign) {
        var page: String? = null
    }

    /** The letters to draw with; no sign is drawn without. */
    @Volatile var glyphs: Map3DBoardGlyphs? = null

    private val stood = ArrayList<Stood>()
    private val candidates = ArrayList<Map3DTrainBoardLOD.Candidate>()
    private val slots = arrayOfNulls<Slot>(Map3DTrainBoardLOD.MOST)
    private val scripts = HashMap<TrainBoardSays, TrainBoardScript>()
    private val meshes = LinkedHashMap<String, M>(16, 0.75f, true)
    private val asked = HashSet<String>()
    private val made = ConcurrentLinkedQueue<Pair<String, PackedMesh3D>>()

    /** How many signs are in the scene. */
    val shown: Int get() = slots.count { it != null }

    /** Offers a sign on the car [car], whose model stands at [matrix] (column-major 4 × 4), for the next [step]. */
    fun offer(car: Int, matrix: FloatArray, sign: TrainBoardSign, says: TrainBoardSays, isOwnEnd: Boolean) {
        val glyphs = glyphs ?: return
        if (scripts.size > MOST_SCRIPTS) scripts.clear()
        val script = scripts.getOrPut(says) { TrainBoardScript(says, glyphs) }
        if (script.pages.isEmpty()) return
        fun turned(v: Point, w: Float) = Point(
            matrix[0] * v.x + matrix[4] * v.y + matrix[8] * v.z + matrix[12] * w,
            matrix[1] * v.x + matrix[5] * v.y + matrix[9] * v.z + matrix[13] * w,
            matrix[2] * v.x + matrix[6] * v.y + matrix[10] * v.z + matrix[14] * w,
        )
        stood += Stood(car, sign, script)
        candidates += Map3DTrainBoardLOD.Candidate(turned(sign.centre, 1f), turned(sign.normal, 0f), isOwnEnd)
    }

    /** Shows the signs offered since the last step to an eye at [eye]; [lights] is how far the city's lights are on, 0 to 1. */
    fun step(eye: Point, hidesOwnEnds: Boolean, seconds: Double, reduceMotion: Boolean, lights: Float) {
        takeMade()
        val picks = Map3DTrainBoardLOD.picks(candidates, eye, hidesOwnEnds)
        val place = IntArray(picks.size) { n -> stood[picks[n].index].let { one -> slots.indexOfFirst { it != null && it.car == one.car && it.sign === one.sign } } }
        for (slot in slots.indices) if (slots[slot] != null && slot !in place) clear(slot)
        for ((n, pick) in picks.withIndex()) {
            val one = stood[pick.index]
            var slotIndex = place[n]
            val slot = if (slotIndex < 0) {
                slotIndex = slots.indexOfFirst { it == null }
                if (slotIndex < 0) continue
                place[n] = slotIndex
                Slot(one.car, one.sign).also {
                    slots[slotIndex] = it
                    hand.mount(slotIndex, one.car, one.sign)
                }
            } else {
                slots[slotIndex] ?: continue
            }
            val page = if (pick.blend.letters > 0) one.script.shown(seconds, reduceMotion) else null
            // One wanted stays among those seen last, so it is never let go while it is drawn.
            // Decision 2387: a full-colour sign's letters are white, a mesh of their own.
            val key = page?.let { meshKey(it.text, one.sign.isFullColour) }
            val mesh = if (page != null && key != null) meshes[key] ?: ask(page.text, one.sign.isFullColour) else null
            val text = key.takeIf { mesh != null }
            if (text != slot.page) {
                slot.page = text
                hand.letters(slotIndex, one.sign, mesh, if (page == null) 0 else Map3DTrainBoardText.shown(page.width, one.sign.width, one.sign.height).count)
            }
            val glow = TrainBoardGlow.of(pick.blend, one.script.litShare, lights, hasLetters = mesh != null)
            hand.light(slotIndex, glow.letters, glow.face)
        }
        stood.clear()
        candidates.clear()
        while (meshes.size > KEPT) meshes.entries.iterator().let { oldest ->
            val mesh = oldest.next().value
            oldest.remove()
            hand.drop(mesh)
        }
    }

    /** Takes every sign out of the scene; before a car goes. The texts' meshes stay. */
    fun unmount() {
        for (slot in slots.indices) if (slots[slot] != null) clear(slot)
        stood.clear()
        candidates.clear()
    }

    /** The same, and lets go of the meshes; what is seen again is made anew. */
    fun clear() {
        unmount()
        meshes.values.forEach(hand::drop)
        meshes.clear()
        asked.clear()
        made.clear()
        scripts.clear()
    }

    private fun clear(slot: Int) {
        slots[slot] = null
        hand.clear(slot)
    }

    private fun ask(text: String, isFullColour: Boolean = false): M? {
        val glyphs = glyphs ?: return null
        val key = meshKey(text, isFullColour)
        if (asked.add(key)) {
            try {
                worker.execute {
                    val line = glyphs.layout(text)
                    if (line.rectangles.isNotEmpty()) {
                        made += key to TrainBoardMesh.letters(line, if (isFullColour) TrainBoardMesh.WHITE else TrainBoardMesh.AMBER)
                    }
                }
            } catch (_: RejectedExecutionException) {
                asked.remove(key)
            }
        }
        return null
    }

    /** Which of [meshes] a text's letters are, in amber or, for a full-colour sign, in white. */
    private fun meshKey(text: String, isFullColour: Boolean) = if (isFullColour) "$text\u001F" else text

    private fun takeMade() {
        while (true) {
            val (text, mesh) = made.poll() ?: return
            // One asked for before a [clear] is not wanted now.
            if (asked.remove(text) && text !in meshes) meshes[text] = hand.upload(mesh)
        }
    }

    companion object {
        /** The texts whose meshes are kept: more than twice what is drawn at once. */
        const val KEPT = 64
        private const val MOST_SCRIPTS = 512
    }
}

/** How brightly a sign glows: [letters] and the [face] behind them, or from afar the face alone. */
internal data class TrainBoardGlow(val letters: Float, val face: Float) {
    companion object {
        const val DAY = 0.6f

        /** How much the unlit dots shine of the lit ones. */
        const val UNLIT = 0.06f

        /** The map's own night (`nightFall` of the 3D map's lighting): 0 to [lights] 0.45, 1 from 0.60. */
        fun strength(lights: Float): Float {
            val t = ((lights - 0.45f) / 0.15f).coerceIn(0f, 1f)
            return DAY + (1 - DAY) * t * t * (3 - 2 * t)
        }

        /** A sign whose letters are not made yet shows what they come to from afar. */
        fun of(blend: Map3DTrainBoardLOD.Blend, share: Float, lights: Float, hasLetters: Boolean): TrainBoardGlow {
            val strength = strength(lights)
            val near = blend.letters.toFloat()
            val far = blend.face.toFloat()
            if (!hasLetters) return TrainBoardGlow(0f, strength * share * (near + far))
            return TrainBoardGlow(strength * (near + far * share), strength * (far * share + near * UNLIT))
        }
    }
}
