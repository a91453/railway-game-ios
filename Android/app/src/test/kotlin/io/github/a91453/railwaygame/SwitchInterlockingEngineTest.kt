package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2136: the switch interlocking rules against
 * `Tests/GameCoreTests/SwitchInterlockingTests.swift` and a save GameCore wrote.
 *
 * The scene is that test's single line with a loop at M: one train at W bound
 * for M's main track and then E.
 *
 * ```
 *   n1 ──e1── n2 ──────e2────── n3 ──e3── n4
 *              ╲e4─ n5 ─e5─ n6 ─e6╱
 * ```
 *
 * Node 2 is the west switch (W's track, M's main e2 and the loop's entrance
 * e4), node 3 the east one.
 */
class SwitchInterlockingEngineTest {
    private val engine = SwitchInterlockingEngine
    private val main = SwitchLie.between(1, 2)
    private val loop = SwitchLie.between(1, 4)

    private fun forward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.FORWARD)
    private fun backward(edge: Long) = InterlockingTraversal(edge, InterlockingDirection.BACKWARD)
    private fun node(id: Long, vararg ends: Pair<Long, List<Long>>) =
        InterlockingNode(id, ends.map { InterlockingNodeEnd(it.first, it.second) })

    private val network = InterlockingNetwork(
        nodes = listOf(
            node(1, 1L to emptyList()),
            node(2, 1L to listOf(2, 4), 2L to listOf(1), 4L to listOf(1)),
            node(3, 2L to listOf(3), 3L to listOf(2, 6), 6L to listOf(3)),
            node(4, 3L to emptyList()),
            node(5, 4L to listOf(5), 5L to listOf(4)),
            node(6, 5L to listOf(6), 6L to listOf(5)),
        ),
        edges = listOf(
            InterlockingEdge(1, from = 1, to = 2, length = 8_192),
            InterlockingEdge(2, from = 2, to = 3, length = 16_384),
            InterlockingEdge(3, from = 3, to = 4, length = 8_192),
            InterlockingEdge(4, from = 2, to = 5, length = 4_700),
            InterlockingEdge(5, from = 5, to = 6, length = 8_192),
            InterlockingEdge(6, from = 6, to = 3, length = 4_700),
        ),
    )

    private val run = InterlockingRun(start = 42, length = 14_336, seconds = 120)
    private val train = InterlockingTrain(
        isTravellingToStop = true, run = run, traversal = forward(1), remainingEdges = listOf(2), reservedNodes = setOf(2),
    )

    private fun state(west: SwitchLie? = null, interlocking: Boolean = true, trafficControl: Boolean = true) =
        SwitchInterlockingState(interlocking, trafficControl, if (west == null) emptyMap() else mapOf(2L to west))

    // The tests of SwitchInterlockingTests.swift

    @Test
    fun aFourSecondThrow() {
        assertEquals(4L, SwitchInterlockingEngine.SWITCH_THROW_SECONDS)
    }

    /** The west switch lies for the loop: the train starts along its route four seconds later, the run otherwise the same. */
    @Test
    fun aSwitchLyingTheOtherWayHoldsTheTrainFourSeconds() {
        val state = state(west = loop)
        val thrown = engine.runAfterThrowingSwitches(state, network, train)
        assertEquals(run.copy(start = 46), thrown)
        val waiting = train.copy(run = thrown)
        assertEquals(46L, engine.switchesThrownUntil(state, waiting, now = 42))
        assertEquals(46L, engine.switchesThrownUntil(state, waiting, now = 45))
        assertNull("they lie, so it goes", engine.switchesThrownUntil(state, waiting, now = 46))
        assertEquals(
            "it lies the way the train went",
            mapOf(2L to main),
            engine.notingSwitches(state, network, forward(1), listOf(2)).lies,
        )
    }

    /** A switch already lying the train's way costs nothing, nor does one no train has gone through. */
    @Test
    fun aSwitchLyingItsWayOrNeverThrownCostsNothing() {
        for (lie in listOf(main, null)) {
            val state = state(west = lie)
            assertNull(engine.runAfterThrowingSwitches(state, network, train))
            val after = engine.notingSwitches(state, network, forward(1), listOf(2))
            assertEquals(main, after.lies[2])
            assertNull("not yet through the east switch", after.lies[3])
        }
    }

    /** With traffic control off there is nothing to interlock, and no switch's lie is kept. */
    @Test
    fun withoutTrafficControlNothingChanges() {
        val state = state(west = loop, trafficControl = false)
        assertNull(engine.runAfterThrowingSwitches(state, network, train))
        assertNull(engine.switchesThrownUntil(state, train, now = 0))
        assertEquals("as it was set", mapOf(2L to loop), engine.notingSwitches(state, network, forward(1), listOf(2)).lies)
    }

    /** Turned off, the switches forget how they lie; asked for what it is already, nothing changes. */
    @Test
    fun turningItOffForgetsTheLies() {
        val on = state(west = loop)
        val off = engine.settingEnabled(on, false)
        assertFalse(off.isEnabled)
        assertTrue(off.isTrafficControlEnabled)
        assertEquals(emptyMap<Long, SwitchLie>(), off.lies)
        assertSame(on, engine.settingEnabled(on, true))
        assertSame(off, engine.settingEnabled(off, false))
        assertEquals(state(), engine.settingEnabled(off, true))
    }

    /** Turned off while a train waits for its switches, it is no longer said to wait for them; its run stays as delayed. */
    @Test
    fun turningItOffWhileASwitchIsThrown() {
        val on = state(west = loop)
        val waiting = train.copy(run = engine.runAfterThrowingSwitches(on, network, train))
        val off = engine.settingEnabled(on, false)
        assertNull(engine.switchesThrownUntil(off, waiting, now = 43))
        assertNull(engine.runAfterThrowingSwitches(off, network, waiting))
        assertEquals(46L, waiting.run?.start)
    }

    /** The lies are saved by node; lies with the interlocking off, out of order or with a bad pair are refused. */
    @Test
    fun itIsSavedAndChecked() {
        val state = state().copy(lies = mapOf(3L to SwitchLie.between(6, 3), 2L to main))
        val saved = engine.savedSwitchLies(state)
        assertEquals(listOf(SavedSwitchLie(2, listOf(1, 2)), SavedSwitchLie(3, listOf(3, 6))), saved)
        assertEquals(state, engine.loadedState(isEnabled = true, isTrafficControlEnabled = true, saved = saved))
        assertEquals(state(), engine.loadedState(isEnabled = true, isTrafficControlEnabled = true, saved = null))
        assertEquals(SwitchInterlockingState(), engine.loadedState(isEnabled = false, isTrafficControlEnabled = false, saved = null))

        fun lie(node: Long, vararg edges: Long) = SavedSwitchLie(node, edges.toList())
        assertNull("off", engine.loadedState(false, true, listOf(lie(2, 1, 2))))
        assertNull("off, though empty", engine.loadedState(false, true, emptyList()))
        for (bad in listOf(
            listOf(lie(3, 2, 3), lie(2, 1, 2)),
            listOf(lie(2, 1, 2), lie(2, 1, 4)),
            listOf(lie(2, 2, 1)),
            listOf(lie(2, 2, 2)),
            listOf(lie(2, 1)),
            listOf(lie(2, 1, 2, 3)),
            listOf(lie(2)),
            listOf(lie(2, 0, 2)),
            listOf(lie(0, 1, 2)),
        )) {
            assertNull("$bad", engine.switchLies(bad))
            assertNull("$bad", engine.loadedState(true, true, bad))
        }
        assertEquals(emptyMap<Long, SwitchLie>(), engine.switchLies(emptyList()))
    }

    /**
     * The version 102 save, which GameCore wrote 45 seconds in: the train has
     * set off from W at 42 and stands there while the west switch, lying for
     * the loop, is thrown. The delay worked out here is the one in the save.
     */
    @Test
    fun theVersion102SaveHoldsTheSameDelay() {
        val world = obj(obj(StyleJson.parse(
            StringsAndWiringTestSources.repositoryFile("SaveFixtures/v102-switch-interlocking.json").readText(),
        ))["world"])
        val saved = list(world["switchLies"]).map { SavedSwitchLie(long(obj(it)["node"]), list(obj(it)["edges"]).map(::long)) }
        val state = engine.loadedState(world["switchInterlocking"] == true, world["trafficControl"] == true, saved)
        assertEquals(state(west = loop), state)
        assertEquals(saved, engine.savedSwitchLies(checkNotNull(state)))

        for (edge in list(obj(world["network"])["edges"]).map(::obj)) {
            val ours = checkNotNull(network.edge(long(edge["id"])))
            assertEquals(long(edge["from"]) to long(edge["to"]), ours.from to ours.to)
        }

        val savedTrain = obj(list(world["trains"]).single())
        val times = obj(savedTrain["times"])
        val savedRun = obj(times["run"]).let { InterlockingRun(long(it["start"]), long(it["length"]), long(it["seconds"])) }
        val movement = obj(savedTrain["movement"])
        val on = obj(obj(savedTrain["position"])["onEdge"])
        val setOff = InterlockingTrain(
            isTravellingToStop = obj(savedTrain["execution"])["phase"] == "travelling",
            run = savedRun.copy(start = long(times["departure"])),
            traversal = InterlockingTraversal(
                long(on["edge"]), InterlockingDirection.entries.single { it.rawValue == on["direction"] },
            ),
            remainingEdges = list(movement["edges"]).map(::long).drop(long(movement["cursor"]).toInt()),
            reservedNodes = list(savedTrain["reservation"]).mapNotNull { obj(it)["node"]?.let(::long) }.toSet(),
        )
        assertEquals(train, setOff)
        val thrown = engine.runAfterThrowingSwitches(state, network, setOff)
        assertEquals(savedRun, thrown)
        val now = long(obj(world["clock"])["now"])
        assertEquals(45L, now)
        assertEquals("the switch is being thrown", 46L, engine.switchesThrownUntil(state, setOff.copy(run = thrown), now))
    }

    // The rules one by one

    @Test
    fun aSwitchIsWhereAnArrivingTrainHasAChoice() {
        assertEquals(listOf(2L, 3L), (0L..7L).filter { engine.isSwitch(network, it) })
        // Three edges, but no arriving train may choose: a crossing of ways, not a switch.
        val plain = InterlockingNetwork(listOf(node(1, 1L to listOf(2), 2L to listOf(1), 3L to emptyList())), emptyList())
        assertFalse(engine.isSwitch(plain, 1))
    }

    @Test
    fun theSwitchesPassedAreInOrderEachWithItsLie() {
        val east = SwitchLie.between(3, 6)
        assertEquals(
            listOf(SwitchPassage(2, loop), SwitchPassage(3, east)),
            engine.switchesPassed(network, forward(1), listOf(4, 5, 6, 3)),
        )
        assertEquals(
            "the same lies the other way",
            listOf(SwitchPassage(3, east), SwitchPassage(2, loop)),
            engine.switchesPassed(network, backward(3), listOf(6, 5, 4, 1)),
        )
        assertEquals("trailing through a switch counts", listOf(SwitchPassage(2, main)), engine.switchesPassed(network, backward(2), listOf(1)))
        assertEquals(emptyList<SwitchPassage>(), engine.switchesPassed(network, forward(1), emptyList()))
        assertEquals("the edge it is on is unknown", emptyList<SwitchPassage>(), engine.switchesPassed(network, forward(9), listOf(2)))
        assertEquals("stops at an unknown edge", listOf(SwitchPassage(2, main)), engine.switchesPassed(network, forward(1), listOf(2, 9, 3)))
        assertEquals("stops where edges do not join", listOf(SwitchPassage(2, main)), engine.switchesPassed(network, forward(1), listOf(2, 5, 6)))
    }

    /** Two switches the other way are thrown together: the wait of one. */
    @Test
    fun severalSwitchesAreOneWait() {
        val state = state().copy(lies = mapOf(2L to loop, 3L to SwitchLie.between(3, 6)))
        val through = train.copy(remainingEdges = listOf(2, 3), reservedNodes = setOf(2, 3))
        assertEquals(run.copy(start = 46), engine.runAfterThrowingSwitches(state, network, through))
    }

    /** Only the switches the train holds are thrown for it. */
    @Test
    fun aSwitchItDoesNotHoldIsNotWaitedFor() {
        val state = state().copy(lies = mapOf(2L to main, 3L to SwitchLie.between(3, 6)))
        val through = train.copy(remainingEdges = listOf(2, 3))
        assertNull(engine.runAfterThrowingSwitches(state, network, through))
        assertNotNull(engine.runAfterThrowingSwitches(state, network, through.copy(reservedNodes = setOf(3))))
        assertNull(engine.runAfterThrowingSwitches(state, network, through.copy(reservedNodes = emptySet())))
    }

    @Test
    fun onlyAPlacedTrainOnItsWayWithARunWaits() {
        val state = state(west = loop)
        for (other in listOf(train.copy(isTravellingToStop = false), train.copy(run = null), train.copy(traversal = null))) {
            assertNull("$other", engine.runAfterThrowingSwitches(state, network, other))
        }
        assertNull(engine.switchesThrownUntil(state, null, now = 0))
        assertNull(engine.switchesThrownUntil(state, train.copy(isTravellingToStop = false), now = 0))
        assertNull(engine.switchesThrownUntil(state, train.copy(run = null), now = 0))
    }

    /** The last way through a switch is the one it keeps; the other switches stay as they were. */
    @Test
    fun aSwitchKeepsTheLastWayThroughIt() {
        val before = state().copy(lies = mapOf(2L to main, 7L to SwitchLie.between(8, 9)))
        val after = engine.notingSwitches(before, network, forward(1), listOf(4, 5))
        assertEquals(mapOf(2L to loop, 7L to SwitchLie.between(8, 9)), after.lies)
        assertEquals("the snapshot it came from is untouched", main, before.lies[2])
        assertSame(before, engine.notingSwitches(before, network, forward(1), emptyList()))
    }

    @Test
    fun aLieHasTheLowerEdgeFirst() {
        assertEquals(SwitchLie(1, 4), SwitchLie.between(4, 1))
        assertEquals(SwitchLie.between(1, 4), SwitchLie.between(4, 1))
        assertThrows(IllegalArgumentException::class.java) { SwitchLie(4, 1) }
    }

    @Test
    fun aDelayedRunSaturates() {
        assertEquals(Long.MAX_VALUE, run.copy(start = Long.MAX_VALUE - 3).delayed(by = 4).start)
        assertEquals(Long.MAX_VALUE, run.copy(start = Long.MAX_VALUE - 4).delayed(by = 4).start)
        assertEquals(Long.MIN_VALUE, run.copy(start = Long.MIN_VALUE + 3).delayed(by = -4).start)
        assertEquals(run.copy(start = 40), run.delayed(by = -2))
    }

    // Cross-platform checks

    private val swift = StringsAndWiringTestSources
        .repositoryFile("Sources/GameCore/Railway/SwitchInterlocking.swift").readText().replace(Regex("//.*"), "")

    @Test
    fun theConstantIsSwifts() {
        assertTrue("switchThrowSeconds: Int64 = ${SwitchInterlockingEngine.SWITCH_THROW_SECONDS}\n" in swift)
    }

    /** Locks the Swift rules without comments or whitespace: when they change, carry the change over, then update this. */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        assertEquals("SwitchInterlocking.swift changed: carry it over, then update this lock", "7c767087cba1c7bd", fnv1a64(swift))
    }

    private fun fnv1a64(code: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in code.replace(Regex("\\s+"), "").encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    private fun obj(value: Any?): Map<*, *> = value as Map<*, *>
    private fun list(value: Any?): List<*> = value as List<*>
    private fun long(value: Any?): Long = (value as StyleJsonNumber).text.toLong()
}
