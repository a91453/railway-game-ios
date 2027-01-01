package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/**
 * Decision 2559: a load the player cancels never comes back over the screen, uses up no free map,
 * and leaves nothing turning or locked.
 */
class WorldLoadCancelTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val desk = WorldLoadDesk()

    private fun begin(kind: WorldLoadKind = WorldLoadKind.NEW_GAME) = desk.begin(kind, "Kyushu")!!

    // MARK: The ticket

    @Test
    fun aLoad_saysHowFarItIs_andGoesAway() {
        assertNull(desk.progress.value)
        assertFalse("nothing to cancel", desk.cancel())
        val load = begin()
        assertEquals(WorldLoadProgress(WorldLoadKind.NEW_GAME, "Kyushu", WorldLoadPhase.OPENING), desk.progress.value)
        assertTrue(load.reach(WorldLoadPhase.SAVING_FIRST))
        assertEquals(WorldLoadPhase.SAVING_FIRST, desk.progress.value?.phase)
        assertTrue(load.take())
        assertFalse(desk.progress.value!!.canCancel)
        load.end()
        assertNull(desk.progress.value)
    }

    @Test
    fun aButtonPressedTwice_beginsOneLoad() {
        val first = begin()
        assertNull(desk.begin(WorldLoadKind.SAVE, "Slot"))
        assertEquals("Kyushu", desk.progress.value?.label)
        first.end()
        assertNotNull(desk.begin(WorldLoadKind.SAVE, "Slot"))
    }

    @Test
    fun onceTaken_itIsTooLateToCancel() {
        val load = begin()
        assertTrue(load.take())
        assertFalse(desk.cancel())
        assertTrue(load.isWanted)
    }

    @Test
    fun aCancelledLoad_neitherShowsNorEndsTheOneBegunAfterIt() {
        val old = begin()
        assertTrue(desk.cancel())
        assertFalse(desk.cancel())
        val next = desk.begin(WorldLoadKind.SAVE, "Slot")!!
        assertFalse(old.reach(WorldLoadPhase.OPENING))
        assertFalse(old.take())
        old.end()
        assertEquals(WorldLoadProgress(WorldLoadKind.SAVE, "Slot"), desk.progress.value)
        assertTrue(next.take())
    }

    @Test
    fun cancelAndTakeAtOnce_exactlyOneWins() {
        repeat(500) {
            val load = begin()
            val gate = CyclicBarrier(2)
            var cancelled = false
            val player = thread { gate.await(); cancelled = desk.cancel() }
            gate.await()
            val taken = load.take()
            player.join()
            assertTrue("both or neither", taken != cancelled)
            load.end()
            assertNull(desk.progress.value)
        }
    }

    // MARK: A new game or a save over the game on the screen

    /** What [GameSession] does with a switch: the free map is recorded for a world that took the screen alone. */
    private class Switching(private val desk: WorldLoadDesk) {
        val steps = ArrayList<String>()
        var freeMap: String? = null

        fun run(load: WorldLoadDesk.Ticket, region: String, save: (() -> Boolean)? = null, open: () -> Long?): WorldSwitchOutcome {
            val outcome = switchWorld(
                saveFirst = save,
                load = load,
                discard = { world -> steps += "free $world" },
                open = { steps += "open"; open() },
                swap = { world -> steps += "swap $world" },
            )
            if (outcome == WorldSwitchOutcome.SWITCHED) freeMap = region
            load.end()
            return outcome
        }
    }

    @Test
    fun cancelledWhileTheMapIsMade_theWorldIsLetGoOf_andNoFreeMapIsUsed() {
        val game = Switching(desk)
        val outcome = game.run(begin(), "kyushu") { assertTrue(desk.cancel()); 42L }
        assertEquals(WorldSwitchOutcome.CANCELLED, outcome)
        assertEquals(listOf("open", "free 42"), game.steps)
        assertNull(game.freeMap)
        assertNull(desk.progress.value)

        // Another map may still be the free one.
        assertEquals(WorldSwitchOutcome.SWITCHED, game.run(begin(), "hongKong") { 43L })
        assertEquals("hongKong", game.freeMap)
    }

    @Test
    fun cancelledBeforeItsTurn_savesAndOpensNothing() {
        val game = Switching(desk)
        val load = begin()
        desk.cancel()
        assertEquals(WorldSwitchOutcome.CANCELLED, game.run(load, "kyushu", save = { game.steps += "save"; true }) { 42L })
        assertEquals(emptyList<String>(), game.steps)
    }

    @Test
    fun cancelledWhileTheGameIsSavedFirst_theSaveIsKept_andNothingIsOpened() {
        val game = Switching(desk)
        val outcome = game.run(
            begin(), "kyushu",
            save = {
                assertEquals(WorldLoadPhase.SAVING_FIRST, desk.progress.value?.phase)
                game.steps += "save"
                desk.cancel()
            },
        ) { 42L }
        assertEquals(WorldSwitchOutcome.CANCELLED, outcome)
        assertEquals(listOf("save"), game.steps)
    }

    @Test
    fun aLoadThatFails_saysSo_unlessThePlayerCancelledIt() {
        val game = Switching(desk)
        assertEquals(WorldSwitchOutcome.OPEN_FAILED, game.run(begin(), "kyushu") { null })
        assertEquals(WorldSwitchOutcome.CANCELLED, game.run(begin(), "kyushu") { desk.cancel(); null })
        assertNull(game.freeMap)
        assertNull(desk.progress.value)
    }

    // MARK: The cold start

    /** A GameCore whose read of a save waits to be let through. */
    private class SlowBridge : SaveBridge {
        val reading = CountDownLatch(1)
        val goOn = CountDownLatch(1)
        val freed = CountDownLatch(1)
        val loads = AtomicInteger()

        override fun load(save: ByteArray): Long {
            val turn = loads.incrementAndGet()
            // The second start finds no library, as on the JVM: what it says is the first one's answer no more.
            if (turn > 1) throw UnsatisfiedLinkError("no GameCoreC")
            reading.countDown()
            goOn.await(10, TimeUnit.SECONDS)
            return 7L
        }

        override fun free(world: Long) {
            assertEquals(7L, world)
            freed.countDown()
        }

        override fun hasMap(world: Long) = true
        override fun suspendedImport(world: Long, sidecar: ByteArray) = 0
        override fun saveWorld(world: Long): ByteArray? = null
        override fun suspendedExport(world: Long): ByteArray? = null
    }

    private fun waitFor(what: String, holds: () -> Boolean) {
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!holds()) {
            assertTrue("never: $what", System.nanoTime() < until)
            Thread.sleep(5)
        }
    }

    @Test
    fun aColdStartCancelled_staysCancelled_whenTheGameComesLate_andMayBeTriedAgain() {
        val root = tempDir.newFolder("files")
        val repo = SaveSlotRepository(root)
        repo.saveSlot("Autosave", true, "save".toByteArray(), 1, 0L, 0, 0, 0)
        val mark = File(File(root, "saves"), SaveSlotRepository.LAUNCH_MARK_NAME)
        val bridge = SlowBridge()
        val session = GameSession(save = { "demo".toByteArray() }, saveRepository = repo, saveBridge = bridge)
        try {
            assertTrue(bridge.reading.await(10, TimeUnit.SECONDS))
            assertSame(SessionState.Loading, session.state.value)
            assertEquals(WorldLoadKind.COLD_START, session.openingProgress.value?.kind)
            assertTrue("the save being read is marked", mark.isFile)

            assertTrue(session.cancelOpening())
            assertFalse("pressed twice", session.cancelOpening())
            assertSame(SessionState.Stopped, session.state.value)
            assertNull(session.openingProgress.value)
            // The player stopped it: the save is not passed by at the next start as one the app died reading.
            assertFalse(mark.exists())

            // Tried again at once: it waits for the read that was cancelled, whose world nobody sees.
            session.retry()
            assertSame(SessionState.Loading, session.state.value)
            assertEquals(1, bridge.loads.get())
            bridge.goOn.countDown()
            assertTrue("the late world is let go of", bridge.freed.await(10, TimeUnit.SECONDS))
            waitFor("the second start's own answer") { session.state.value is SessionState.Failed }
            assertEquals(LoadFailure.ENGINE_UNAVAILABLE, (session.state.value as SessionState.Failed).failure)
            assertNull(session.openingProgress.value)
            assertFalse("nothing is loading", session.cancelOpening())
            assertFalse(mark.exists())
        } finally {
            bridge.goOn.countDown()
            session.close()
        }
    }

    // MARK: Words and wiring

    private fun source(name: String) =
        File("src/main/kotlin/io/github/a91453/railwaygame/$name").readText()

    @Test
    fun everyMomentOfALoad_hasWordsOfItsOwn() {
        val opening = WorldLoadKind.entries.map { worldLoadText(WorldLoadProgress(it)) }
        assertEquals(opening.size, opening.toSet().size)
        for (kind in WorldLoadKind.entries) {
            assertEquals(R.string.loading_saving_first, worldLoadText(WorldLoadProgress(kind, phase = WorldLoadPhase.SAVING_FIRST)))
            assertEquals(R.string.loading_almost_ready, worldLoadText(WorldLoadProgress(kind, phase = WorldLoadPhase.FINISHING)))
        }
    }

    @Test
    fun theScreen_offersTheWayOut_andTheFreeMapIsRecordedForAnOpenedWorldAlone() {
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("onCancel = { session.cancelOpening() }"))
        assertTrue(screen.contains("WorldLoadDialog(session.worldLoadProgress, onCancel = { session.cancelWorldLoad() })"))
        assertTrue(screen.contains(") { request.claimedFreeMap?.let(recordFreeMap) }"))
        assertEquals("recorded nowhere else", 2, Regex("recordFreeMap\\b").findAll(screen).count())

        val session = source("GameSession.kt")
        val newWorld = session.substring(session.indexOf("private fun startNewWorld("))
        val switched = newWorld.indexOf("WorldSwitchOutcome.SWITCHED ->")
        val started = newWorld.indexOf("onStarted?.invoke()")
        assertTrue(switched in 0 until started)
        assertTrue(started < newWorld.indexOf("WorldSwitchOutcome.OPEN_FAILED ->"))
        assertEquals(1, Regex("onStarted\\?\\.invoke").findAll(session).count())

        val ui = source("WorldLoadingUi.kt")
        assertTrue(ui.contains("BackHandler { onCancel() }"))
        assertTrue(ui.contains("Dialog(onDismissRequest = onCancel"))
        assertTrue(ui.contains("R.string.action_cancel"))
        assertTrue(ui.contains("liveRegion = LiveRegionMode.Polite"))
    }
}
