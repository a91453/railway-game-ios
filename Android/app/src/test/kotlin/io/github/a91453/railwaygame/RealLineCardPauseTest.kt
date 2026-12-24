package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1938: the game stands still while the real lines' prices are open (iOS decision 1932). */
class RealLineCardPauseTest {
    /** The session's speed with the card opened and closed and the player's own choices, as [GameSession] puts them together. */
    private class Game(var speed: Speed) {
        private val pause = RealLineCardPause()
        fun card(open: Boolean) { speed = pause.cardChanged(open, speed) }
        fun choose(chosen: Speed) { pause.playerChoseSpeed(); speed = chosen }
    }

    private val running = Speed.entries.filter { it != Speed.PAUSED }

    @Test fun openingPauses_andClosingGivesBackTheSpeedItRanAt() {
        for (speed in running) {
            val game = Game(speed)
            game.card(open = true)
            assertEquals(Speed.PAUSED, game.speed)
            game.card(open = false)
            assertEquals(speed, game.speed)
        }
    }

    @Test fun aGameAlreadyPausedStaysPaused() {
        val game = Game(Speed.PAUSED)
        game.card(open = true)
        game.card(open = false)
        assertEquals(Speed.PAUSED, game.speed)
        // Nor does it remember a speed from an earlier time.
        game.choose(Speed.X60)
        game.card(open = true)
        game.card(open = false)
        game.choose(Speed.PAUSED)
        game.card(open = true)
        game.card(open = false)
        assertEquals(Speed.PAUSED, game.speed)
    }

    @Test fun whatThePlayerChoosesWithTheCardOpenStands() {
        for (chosen in Speed.entries) {
            val game = Game(Speed.X10)
            game.card(open = true)
            game.choose(chosen)
            game.card(open = false)
            assertEquals(chosen, game.speed)
        }
    }

    @Test fun openedOrClosedTwice_andOverAndOver_itNeverStaysPaused() {
        val game = Game(Speed.X600)
        game.card(open = false)
        assertEquals(Speed.X600, game.speed)
        repeat(20) {
            game.card(open = true)
            game.card(open = true)
            assertEquals(Speed.PAUSED, game.speed)
            game.card(open = false)
            game.card(open = false)
            assertEquals(Speed.X600, game.speed)
        }
    }

    @Test fun theSessionAndTheScreenAreWiredToIt() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("_speed.value = realLineCardPause.cardChanged(open, _speed.value)"))
        assertTrue(session.contains("fun setSpeed(speed: Speed) {\n        realLineCardPause.playerChoseSpeed()"))
        // Every way to open or close the build panel changes this one value, so none has to remember the pause.
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("val realLineCardOpen = isRunning && !hudHidden && activePanel == HudPanel.BUILD"))
        assertTrue(screen.contains("LaunchedEffect(session, realLineCardOpen) { session.setRealLineCardOpen(realLineCardOpen) }"))
        // The buy buttons are on no other panel.
        assertEquals(1, Regex("""onBuyLine = """).findAll(screen).count())
        assertTrue(screen.contains("HudPanel.BUILD -> BuildPanelLeaf("))
    }
}
