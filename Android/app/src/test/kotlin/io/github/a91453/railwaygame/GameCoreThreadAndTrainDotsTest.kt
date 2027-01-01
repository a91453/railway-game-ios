package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Decision 2437: the GameCore thread's stack, and the 2D map's trains sent only when they changed. */
class GameCoreThreadAndTrainDotsTest {
    private val source = Any()

    /** Trains as [GameCoreNative.trains] writes them: number, longitude, latitude, bearing, state. */
    private fun trains(vararg rows: DoubleArray): DoubleArray = rows.fold(DoubleArray(0)) { all, row -> all + row }
    private fun train(id: Int, longitude: Double = 121.5, latitude: Double = 25.0, bearing: Double = 90.0, state: Int = 1) =
        doubleArrayOf(id.toDouble(), longitude, latitude, bearing, state.toDouble())

    private fun TrainDotsGate.isDue(trains: DoubleArray, source: Any = this@GameCoreThreadAndTrainDotsTest.source, revision: Long = 1L) =
        isDue(source, revision, trains.size / GameCoreNative.TRAIN_STRIDE, trains)

    @Test
    fun aPausedGameSendsItsTrainsOnce() {
        val gate = TrainDotsGate()
        assertTrue("the first frame", gate.isDue(trains(train(1), train(2))))
        // Every tick reads the trains into a new array: the same trains, not the same object.
        repeat(20) { assertFalse(gate.isDue(trains(train(1), train(2)))) }
    }

    @Test
    fun aGameWithoutTrainsSendsNoneOnceAndClearsTheLastOne() {
        val gate = TrainDotsGate()
        assertTrue("a new source is told there are none", gate.isDue(trains()))
        assertFalse(gate.isDue(trains()))
        assertTrue(gate.isDue(trains(train(1))))
        assertTrue("the last train went", gate.isDue(trains()))
        assertFalse(gate.isDue(trains()))
    }

    @Test
    fun goingOnAfterAPauseSendsEachMove() {
        val gate = TrainDotsGate()
        assertTrue(gate.isDue(trains(train(1))))
        assertFalse(gate.isDue(trains(train(1))))
        for (step in 1..5) assertTrue(gate.isDue(trains(train(1, longitude = 121.5 + step * 1e-7))))
        assertFalse("paused again", gate.isDue(trains(train(1, longitude = 121.5 + 5 * 1e-7))))
    }

    @Test
    fun whateverIsDrawnOfATrainCounts() {
        val changes = mapOf(
            "number" to train(3), "longitude" to train(2, longitude = 121.6), "latitude" to train(2, latitude = 25.1),
            "bearing" to train(2, bearing = 91.0), "state" to train(2, state = 0),
        )
        for ((what, changed) in changes) {
            val gate = TrainDotsGate()
            assertTrue(gate.isDue(trains(train(1), train(2))))
            assertTrue(what, gate.isDue(trains(train(1), changed)))
            assertFalse(what, gate.isDue(trains(train(1), changed)))
        }
    }

    @Test
    fun aTrainBoughtOrSoldDuringAPauseIsShown() {
        val gate = TrainDotsGate()
        assertTrue(gate.isDue(trains(train(1))))
        assertTrue("bought", gate.isDue(trains(train(1), train(2))))
        assertFalse(gate.isDue(trains(train(1), train(2))))
        assertTrue("sold", gate.isDue(trains(train(1))))
    }

    @Test
    fun aStyleSetAgainDuringAPauseGetsTheSameTrains() {
        val gate = TrainDotsGate()
        val paused = trains(train(1), train(2))
        assertTrue(gate.isDue(paused))
        val reloaded = Any()
        assertTrue("its source is new and empty", gate.isDue(paused, source = reloaded))
        assertFalse(gate.isDue(paused, source = reloaded))
    }

    @Test
    fun aSaveOpenedOrALineBuiltDuringAPauseSendsThemAgain() {
        val gate = TrainDotsGate()
        val paused = trains(train(1))
        assertTrue(gate.isDue(paused, revision = 1L))
        assertTrue("another map, though its trains stand alike", gate.isDue(paused, revision = 2L))
        assertFalse(gate.isDue(paused, revision = 2L))
        // The map is told a moment before its first frame: both the old trains and the new ones go through.
        assertTrue(gate.isDue(paused, revision = 3L))
        assertTrue(gate.isDue(trains(train(7, longitude = 135.5, latitude = 34.7)), revision = 3L))
    }

    @Test
    fun theMapAsksBeforeItMakesTheGeoJson() {
        val map = StringsAndWiringTestSources.source("TrainMap.kt")
        val collect = map.substring(map.indexOf("LaunchedEffect(trains, frameFlow) {"), map.indexOf("AndroidView({ view }, modifier)"))
        assertTrue(collect.indexOf("trainDots.isDue(source, latestMap.revision, ") in 1 until collect.indexOf("source.setGeoJson(trainFeatures(current))"))
        assertEquals("the one place that makes them", 1, Regex("""\(trainFeatures\(""").findAll(map).count())
        // The track and the stations go by the map's revision, not by the tick.
        assertTrue(map.contains("LaunchedEffect(trackSource, stationSource, map.revision) {"))
    }

    @Test
    fun theGameCoreThreadIsStartedNamedAndRunsItsWork() {
        val ran = CountDownLatch(1)
        var on: Thread? = null
        val thread = gameCoreThread {
            on = Thread.currentThread()
            ran.countDown()
        }
        assertTrue(ran.await(5, TimeUnit.SECONDS))
        thread.join(5_000)
        assertEquals(thread, on)
        assertNotSame(Thread.currentThread(), thread)
        assertEquals("GameCore", thread.name)
        assertEquals("as its maker is, which kotlin's thread() did too", Thread.currentThread().isDaemon, thread.isDaemon)
    }

    @Test
    fun everyGameCoreThreadHasTheLargerStack() {
        assertEquals(4L * 1024 * 1024, GAMECORE_THREAD_STACK_BYTES)
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("Thread(null, work, \"GameCore\", GAMECORE_THREAD_STACK_BYTES).apply { start() }"))
        assertFalse("one made without a size has 1 MiB", session.contains("thread(name = \"GameCore\")"))
        // As the session is made, and when the player tries again after a game that did not open.
        assertTrue(session.contains("@Volatile private var loop = gameCoreThread { run(firstOpening) }"))
        val retry = session.substringAfter("fun retry() {").substringBefore("\n    }\n")
        assertTrue(retry.contains("loop = gameCoreThread {"))
        assertTrue("the old one ends first", retry.indexOf("ended.join()") in 1 until retry.indexOf("run(load)"))
    }
}
