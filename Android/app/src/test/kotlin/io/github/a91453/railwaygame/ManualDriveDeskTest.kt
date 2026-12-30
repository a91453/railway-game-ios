package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** Decision 2455: GameCore remembers one run, the one taken over last, in one world; the desk keeps to the one that is driven. */
class ManualDriveDeskTest {
    /** A GameCore that remembers as `WorldBox.drivenRunTrack` does, and measures from the run it remembers. */
    private class Core : ManualDriveCore {
        /** Micrometres to train 1's stop now, and to where the way kept clear ends, from the stop back. */
        var toStop = 1_347_526_010L
        var heldShortOfStop: Double? = 500.0
        var isStanding = false
        var stop = 2L
        var takeOvers = 0
        private val remembered = HashMap<Long, ManualDriveTakeOver>()

        override fun canDrive(world: Long, trainId: Long) = trainId in 1..2
        override fun takeOver(world: Long, trainId: Long, assists: Boolean, protects: Boolean): ManualDriveTakeOver? {
            takeOvers += 1
            if (isStanding) return null
            return ManualDriveSamples.run(ManualDriveSamples.ISLAND, "trainId" to trainId, "stopMicrometres" to toStop, "stop" to stop).also { remembered[world] = it }
        }

        override fun clearEnd(world: Long, run: ManualDriveTakeOver): Double? {
            val known = remembered[world] ?: return null
            if (known.trainId != run.trainId || known.stop != run.stop || known.cycle != run.cycle) return null
            return heldShortOfStop?.let { known.stopMetres - it }
        }

        override fun settle(world: Long, run: DrivenRun): ManualDriveSettleAnswer? = null
        override fun hud(world: Long, trainId: Long): DriverHudFacts? = null
    }

    private val core = Core()
    private val desk = ManualDriveDesk(core)

    private fun take(train: Long = 1, world: Long = 7) = requireNotNull(desk.look(world, train, assists = true, wantsRun = true).run)

    private fun shortOf(run: ManualDriveTakeOver, world: Long = 7) = desk.signal(world, run).clearEnd?.let { run.stopMetres - it }

    @Test fun theRunDrivenIsAskedAboutAsItIs() {
        val run = take()
        repeat(3) { assertEquals(500.0, shortOf(run)!!, 1e-6) }
        assertEquals("not taken over again for it", 1, core.takeOvers)
        core.heldShortOfStop = null
        assertNull("clear to the stop", desk.signal(7, run).clearEnd)
    }

    /** The same train 400 m on: the same stop and trip, so GameCore cannot tell, and would measure from another place. */
    @Test fun lookedAtAgain_itIsStillMeasuredFromWhereItWasTakenOver() {
        val run = take()
        core.toStop -= 400_000_000
        take()
        assertEquals(500.0, shortOf(run)!!, 1e-6)
        val asked = core.takeOvers
        assertEquals(500.0, shortOf(run)!!, 1e-6)
        assertEquals("once is enough", asked, core.takeOvers)
    }

    @Test fun anotherTrainLookedAt_orAnotherWorldInItsPlace_losesNothing() {
        val run = take()
        take(train = 2)
        assertEquals(500.0, shortOf(run)!!, 1e-6)
        assertEquals("the world a purchase put in its place", 500.0, shortOf(run, world = 8)!!, 1e-6)
    }

    @Test fun aTrainThatHasGoneOn_saysNothingOfTheRun() {
        val run = take()
        take(train = 2)
        core.stop = 3
        assertNull(desk.signal(7, run).clearEnd)
        core.isStanding = true
        assertNull(desk.signal(7, run).clearEnd)
    }

    @Test fun onlyWhatIsWantedIsAsked() {
        val standing = desk.look(7, 1, assists = true, wantsRun = false)
        assertEquals(true to null, standing.canDrive to standing.run)
        for (id in listOf(0L, -1L, 99L, Long.MIN_VALUE, Long.MAX_VALUE)) assertEquals(false, desk.look(7, id, assists = true, wantsRun = true).canDrive)
        assertEquals("a train that cannot be driven is not taken over", 0, core.takeOvers)
        val run = take()
        assertSame(run, run.also { desk.signal(7, it) })
    }
}
