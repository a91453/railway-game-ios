package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrainBoardLOD.Point
import io.github.a91453.railwaygame.Map3DTrainDestination.Names
import io.github.a91453.railwaygame.Map3DTrainDestination.Service
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/** Decision 2376: which signs are drawn and with what, without Filament. */
class TrainBoardLayerTest {
    private val glyphs get() = TrainBoardGlyphFileTest.glyphs

    private class Hand : TrainBoardLayer.Hand<String> {
        val live = HashSet<String>()
        val mounted = HashMap<Int, Int>()
        val lettered = HashMap<Int, String>()
        val lit = HashMap<Int, Pair<Float, Float>>()
        var uploads = 0
        var changes = 0
        var mounts = 0

        override fun upload(mesh: PackedMesh3D): String {
            assertTrue("a board mesh must not be empty", mesh.vertexCount > 0 && mesh.indexCount > 0)
            return "mesh ${uploads++}".also(live::add)
        }
        override fun drop(mesh: String) {
            assertTrue("a mesh still drawn is let go", mesh !in lettered.values)
            assertTrue(live.remove(mesh))
        }
        override fun mount(slot: Int, car: Int, sign: TrainBoardSign) {
            assertNull(mounted.put(slot, car))
            mounts += 1
        }
        override fun letters(slot: Int, sign: TrainBoardSign, mesh: String?, columns: Int) {
            changes += 1
            if (mesh == null) lettered.remove(slot) else {
                assertTrue(mesh in live && columns > 0)
                lettered[slot] = mesh
            }
        }
        override fun light(slot: Int, letters: Float, face: Float) {
            lit[slot] = letters to face
        }
        override fun clear(slot: Int) {
            mounted.remove(slot)
            lettered.remove(slot)
            lit.remove(slot)
        }
    }

    private val hand = Hand()
    private val waiting = ArrayDeque<Runnable>()
    private val layer = TrainBoardLayer(hand, Executor(waiting::add)).also { it.glyphs = glyphs }
    private val front = TrainBoardSign(TrainBoardSign.Place.FRONT, Point(0f, 3f, 0f), Point(0f, 0f, -1f), Point(0f, 1f, 0f), Point(1f, 0f, 0f), 1.4f, 0.22f, 0.006f)
    private val eye = Point(0f, 3f, 0f)

    private fun says(name: String, service: Service? = null) = TrainBoardSays(service, Names(name), null)

    /** A sign [metres] west of the eye, facing it. */
    private fun offer(car: Int, metres: Float, says: TrainBoardSays, isOwnEnd: Boolean = false) =
        layer.offer(car, floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, -metres, 0f, 0f, 1f), front, says, isOwnEnd)

    private fun step(seconds: Double = 0.0, lights: Float = 1f, hides: Boolean = false, reduceMotion: Boolean = false) =
        layer.step(eye, hides, seconds, reduceMotion, lights)

    private fun work() {
        while (true) (waiting.removeFirstOrNull() ?: return).run()
    }

    @Test
    fun aTextsMeshIsMadeOnceOffTheThread() {
        offer(7, 10f, says("台中"))
        step()
        assertEquals("its plain face until the letters are there", emptyMap<Int, String>(), hand.lettered)
        assertTrue(hand.lit.values.single().let { (letters, face) -> letters == 0f && face > TrainBoardGlow.UNLIT })
        repeat(5) {
            offer(7, 10f, says("台中"))
            step()
        }
        assertEquals("asked for once", 1, waiting.size)
        work()
        repeat(50) { frame ->
            offer(7, 10f + frame * 0.1f, says("台中"))
            offer(8, 12f, says("台中"))
            step(frame / 60.0)
        }
        assertEquals(1, hand.uploads)
        assertEquals("one mesh, two signs", 1, hand.lettered.values.toSet().size)
        assertEquals("the letters are touched once a sign", 2, hand.changes)
        assertEquals(2, hand.mounts)
        offer(7, 10f, says("高雄"))
        step()
        work()
        offer(7, 10f, says("高雄"))
        step()
        assertEquals(2, hand.uploads)
    }

    @Test
    fun nearLettersFarFacePastThatNothing() {
        val told = says("台中")
        val share = TrainBoardScript(told, glyphs).litShare
        offer(1, 10f, told)
        step()
        work()
        fun at(metres: Float): Pair<Float, Float>? {
            offer(1, metres, told)
            step()
            return hand.lit[0]
        }
        assertEquals(1f to TrainBoardGlow.UNLIT, at(10f))
        assertEquals(setOf(0), hand.lettered.keys)
        // Half way over, then the face alone, as bright as the letters were on the whole.
        assertTrue(at(30f)!!.let { (letters, face) -> letters in share..1f && face in TrainBoardGlow.UNLIT..share })
        val (_, far) = at(60f)!!
        assertEquals(share, far, 1e-5f)
        assertTrue(hand.lettered.isEmpty())
        assertEquals(share, at(120f)!!.second, 1e-5f)
        assertEquals(share / 2, at(150f)!!.second, 1e-3f)
        assertNull(at(180f))
        assertNull("from behind", at(-5f))
        assertTrue(hand.mounted.isEmpty())
    }

    @Test
    fun theFaceFromAfarDoesNotFlickerAsTheLanguagesTurn() {
        val told = TrainBoardSays(Service.HIGH_SPEED, Names("左營", chinese = "左營", latin = "Zuoying"), RegionalBasemapMap.TAIWAN)
        assertEquals(2, TrainBoardScript(told, glyphs).pages.size)
        val seen = (0 until 60).map { second ->
            offer(1, 60f, told)
            step(second / 3.0)
            hand.lit.getValue(0)
        }
        assertEquals(1, seen.toSet().size)
    }

    @Test
    fun atMost24TheNearestFirstAndNoTrainAtAll() {
        step()
        assertEquals(0, layer.shown)
        repeat(3) { round ->
            for (car in 0 until 60) offer(car, 100f - car + round, says("站 $car"))
            step()
            assertEquals(Map3DTrainBoardLOD.MOST, layer.shown)
            assertEquals((36 until 60).toSet(), hand.mounted.values.toSet())
        }
        assertEquals("each kept its place", 24, hand.mounts)
        step()
        assertEquals(0, layer.shown)
        assertTrue(hand.mounted.isEmpty())
    }

    @Test
    fun theMeshesKeptAreFewAndNoneStillDrawnGoes() {
        for (round in 0 until 40) {
            repeat(2) {
                for (car in 0 until 24) offer(car, 5f + car / 2f, says("$round-$car"))
                step()
                work()
            }
            assertTrue(hand.live.size <= TrainBoardLayer.KEPT + 24)
        }
        step()
        assertTrue("${hand.live.size}", hand.live.size <= TrainBoardLayer.KEPT)
        // One being made as the cache is emptied is not taken in after.
        offer(1, 5f, says("late"))
        step()
        layer.clear()
        assertTrue(hand.live.isEmpty() && hand.mounted.isEmpty())
        work()
        step()
        assertTrue(hand.live.isEmpty())
    }

    @Test
    fun theCabHidesItsOwnEndsAlone() {
        offer(1, 5f, says("台中"), isOwnEnd = true)
        offer(2, 6f, says("高雄"))
        step(hides = true)
        assertEquals(setOf(2), hand.mounted.values.toSet())
        offer(1, 5f, says("台中"), isOwnEnd = true)
        offer(2, 6f, says("高雄"))
        step(hides = false)
        assertEquals(setOf(1, 2), hand.mounted.values.toSet())
        layer.unmount()
        assertTrue(hand.mounted.isEmpty())
    }

    @Test
    fun dimByDayAndFullAtNight() {
        assertEquals(0.6f, TrainBoardGlow.strength(0f), 1e-6f)
        assertEquals(0.6f, TrainBoardGlow.strength(0.45f), 1e-6f)
        assertEquals(1f, TrainBoardGlow.strength(0.60f), 1e-6f)
        assertEquals(1f, TrainBoardGlow.strength(1f), 1e-6f)
        val rising = (0..100).map { TrainBoardGlow.strength(it / 100f) }
        assertEquals(rising.sorted(), rising)
        // The map's own dusk (`nightFall`).
        val map = StringsAndWiringTestSources.repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/FilamentMap3D.kt").readText()
        assertTrue("smoothstep(0.45f, 0.60f, lights)" in map)
    }

    /** With short texts the turns are iOS's; with Reduce Motion the first stays. */
    @Test
    fun theLanguagesTurnAsIosDoes() {
        val told = TrainBoardSays(null, Names("左營", chinese = "左營", latin = "Zuoying"), RegionalBasemapMap.TAIWAN)
        val own = Map3DTrainDestination(told.service, told.names, told.region, Map3DTrainBoardText(glyphs))
        val script = TrainBoardScript(told, glyphs)
        for (tenth in -40..200) {
            val seconds = tenth / 10.0 + 0.05
            assertEquals("$seconds", own.texts[own.shown(seconds)!!.index], script.shown(seconds, false)!!.text)
            assertEquals("左營", script.shown(seconds, true)!!.text)
        }
        assertEquals("左營", script.shown(Double.NaN, false)!!.text)
    }

    @Test
    fun nothingToSayOrNoLettersIsNoSign() {
        for (name in listOf("", "  ", "\uE000\uE001")) offer(1, 5f, says(name))
        layer.glyphs = null
        offer(1, 5f, says("台中"))
        step()
        assertEquals(0, layer.shown)
        // A letter that is not there is left out of the rest.
        assertEquals(1, TrainBoardScript(says("台\uE000中"), glyphs).pages.size)
    }

    /** Decision 2465 (P3-2): missing glyphs separated by spaces have positive width but zero rectangles, and must never produce a 0-vertex mesh. */
    @Test
    fun glyphlessTextWithSpacesProducesNoPagesAndNoZeroVertexMesh() {
        val glyphless = "\uE000 \uE001"
        val layout = glyphs.layout(glyphless)
        assertTrue("space gives positive width", layout.width > 0)
        assertTrue("no glyph rectangles", layout.rectangles.isEmpty())

        val script = TrainBoardScript(says(glyphless), glyphs)
        assertTrue(script.pages.isEmpty())
        assertEquals(0f, script.litShare, 0f)
        assertNull(script.shown(0.0, reduceMotion = false))
        assertNull(script.shown(0.0, reduceMotion = true))

        offer(1, 5f, says(glyphless))
        step()
        work()
        step()
        assertEquals(0, layer.shown)
        assertEquals(0, hand.uploads)
        assertTrue(waiting.isEmpty())

        // When the first language has no drawable glyphs, the next language still shows safely under Reduce Motion.
        val fallback = TrainBoardSays(null, Names(glyphless, chinese = glyphless, latin = "Taipei"), RegionalBasemapMap.TAIWAN)
        val fallbackScript = TrainBoardScript(fallback, glyphs)
        assertEquals(listOf("Taipei"), fallbackScript.pages.map { it.text })
        assertEquals("Taipei", fallbackScript.shown(1.0, reduceMotion = true)?.text)
        offer(2, 5f, fallback)
        step()
        work()
        offer(2, 5f, fallback)
        step()
        assertEquals(1, layer.shown)
        assertEquals(1, hand.uploads)
    }

    @Test
    fun aTextTooLongIsShownInParts() {
        val long = "Limited Express Shin-Yatsushiro via Kumamoto and Shin-Tosu ".repeat(6).trim()
        val pages = TrainBoardScript(says(long), glyphs).pages
        assertTrue(pages.size > 3)
        assertEquals("not a word is lost", long, pages.joinToString(" ") { it.text })
        val unbroken = "站名很長的車站".repeat(40)
        assertEquals(unbroken, TrainBoardScript(says(unbroken), glyphs).pages.joinToString("") { it.text })
        for (page in pages + TrainBoardScript(says(unbroken), glyphs).pages) {
            assertTrue(page.width <= Map3DTrainBoardText.COLUMNS)
            assertTrue(TrainBoardMesh.letters(glyphs.layout(page.text)).indexCount / 3 <= 300)
        }
    }

    /** Every station of the five maps, in each of its map's languages, with the longest words before it. */
    @Test
    fun noStationsSignIsMoreThan300Triangles() {
        val folders = mapOf(
            RegionalBasemapMap.TAIWAN to "RealRailways", RegionalBasemapMap.HONG_KONG to "MapPacks/hongkong", RegionalBasemapMap.KYUSHU to "MapPacks/fukuoka",
            RegionalBasemapMap.KANSAI to "MapPacks/kansai", RegionalBasemapMap.ROVANIEMI to "MapPacks/rovaniemi",
        )
        var most = 0
        var parted = 0
        var count = 0
        for ((region, folder) in folders) {
            val stations = RealRailwayData.stations { StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/$folder/$it").readBytes() }
            assertTrue(stations.isNotEmpty())
            for (station in stations) {
                val names = Names(station.chinese, station.chinese, station.japanese, station.english?.let(ExplorationBounty::shownStationName))
                val texts = Map3DTrainDestination(null, names, region, Map3DTrainBoardText(glyphs)).texts
                val pages = TrainBoardScript(TrainBoardSays(null, names, region), glyphs).pages
                assertTrue(station.chinese, pages.isNotEmpty())
                val still = (0 until 4).map { TrainBoardScript(TrainBoardSays(null, names, region), glyphs).shown(it * 3.0, reduceMotion = true)!!.text }.distinct()
                assertEquals("with Reduce Motion the first language alone, and whole", texts[0].replace(" ", ""), still.joinToString("").replace(" ", ""))
                if (pages.size > texts.size) parted += 1
                for (page in pages) most = maxOf(most, TrainBoardMesh.letters(glyphs.layout(page.text)).indexCount / 3)
                count += 1
            }
        }
        println("$count stations: at most $most triangles, $parted shown in parts")
        assertTrue("$most", most <= 300)
        assertTrue(TrainBoardMesh.box().indexCount / 3 == 10)
    }

    /** Decision 2592 (AUD-06): submitting work after executor shutdown must never throw RejectedExecutionException. */
    @Test
    fun submittingAfterExecutorShutdownDoesNotThrowRejectedExecutionException() {
        val shutdownHand = Hand()
        val pool = Executors.newSingleThreadExecutor()
        val shutdownLayer = TrainBoardLayer(shutdownHand, pool).also { it.glyphs = glyphs }
        pool.shutdownNow()
        val mat = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, -10f, 0f, 0f, 1f)
        repeat(3) {
            shutdownLayer.offer(1, mat, front, says("台中"), isOwnEnd = false)
            shutdownLayer.step(eye, hidesOwnEnds = false, seconds = 0.0, reduceMotion = false, lights = 1f)
        }
        assertEquals("sign stays mounted with plain face", 1, shutdownLayer.shown)
        assertEquals("no letters uploaded while worker is shut down", 0, shutdownHand.uploads)
        assertTrue(shutdownHand.lettered.isEmpty())

        // If a submission is rejected once and the worker later accepts, the key is not stuck in `asked`.
        var reject = true
        val retryHand = Hand()
        val retryQueue = ArrayDeque<Runnable>()
        val retryLayer = TrainBoardLayer(retryHand, Executor { task ->
            if (reject) throw RejectedExecutionException("shutting down")
            retryQueue.add(task)
        }).also { it.glyphs = glyphs }

        retryLayer.offer(1, mat, front, says("高雄"), isOwnEnd = false)
        retryLayer.step(eye, hidesOwnEnds = false, seconds = 0.0, reduceMotion = false, lights = 1f)
        assertTrue(retryQueue.isEmpty())

        reject = false
        retryLayer.offer(1, mat, front, says("高雄"), isOwnEnd = false)
        retryLayer.step(eye, hidesOwnEnds = false, seconds = 0.0, reduceMotion = false, lights = 1f)
        assertEquals("rejected key was rolled back and retried cleanly", 1, retryQueue.size)
        retryQueue.removeFirst().run()
        retryLayer.offer(1, mat, front, says("高雄"), isOwnEnd = false)
        retryLayer.step(eye, hidesOwnEnds = false, seconds = 0.0, reduceMotion = false, lights = 1f)
        assertEquals(1, retryHand.uploads)
    }
}
