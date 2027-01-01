package io.github.a91453.railwaygame

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Decision 2559: what is being loaded, for the words the screen says meanwhile. */
enum class WorldLoadKind {
    /** The app opens the game where the player left it. */
    COLD_START,
    /** A save the player chose. */
    SAVE,
    /** A new game on a map, the demo too. */
    NEW_GAME,
}

/** Decision 2559: how far a load has come. */
enum class WorldLoadPhase {
    OPENING,
    /** The game on the screen is saved first ("save and continue"). */
    SAVING_FIRST,
    /** The new world is there and is being put on the screen: too late to cancel. */
    FINISHING,
}

data class WorldLoadProgress(
    val kind: WorldLoadKind,
    /** The save's or the map's name as the player saw it; empty at a cold start. */
    val label: String = "",
    val phase: WorldLoadPhase = WorldLoadPhase.OPENING,
) {
    val canCancel: Boolean get() = phase != WorldLoadPhase.FINISHING
}

/**
 * Decision 2559: one load at a time, which the player may cancel until its world is taken.
 *
 * GameCore reads a save or makes a map in one call that cannot be cut short, so cancelling does not
 * stop the GameCore thread: it takes the load's [Ticket] away. The screen is free at once, and the
 * world that comes later finds its ticket gone ([Ticket.take] says `false`) and is let go of unseen.
 * [cancel] and [Ticket.take] exclude each other, so a load is either cancelled or opened, never both.
 */
class WorldLoadDesk {
    private val _progress = MutableStateFlow<WorldLoadProgress?>(null)
    /** What is loading, `null` while nothing is. */
    val progress: StateFlow<WorldLoadProgress?> = _progress
    private var current: Ticket? = null

    /** A ticket for a new load; `null` while another one is going on (a button pressed twice). */
    @Synchronized
    fun begin(kind: WorldLoadKind, label: String = ""): Ticket? {
        if (current != null) return null
        _progress.value = WorldLoadProgress(kind, label)
        return Ticket().also { current = it }
    }

    /** The player no longer wants it. `false` when there is nothing to cancel, or it is too late. */
    @Synchronized
    fun cancel(): Boolean {
        if (_progress.value?.canCancel != true) return false
        current = null
        _progress.value = null
        return true
    }

    inner class Ticket internal constructor() {
        /** Whether the load is still going on: not cancelled, not ended. */
        val isWanted: Boolean get() = synchronized(this@WorldLoadDesk) { current === this }

        /** Says how far it is; nothing once it was cancelled. */
        fun reach(phase: WorldLoadPhase): Boolean = synchronized(this@WorldLoadDesk) {
            if (current !== this) return false
            _progress.value = _progress.value?.copy(phase = phase)
            true
        }

        /** The world is there. `false` when the player cancelled meanwhile: it must not be shown. */
        fun take(): Boolean = reach(WorldLoadPhase.FINISHING)

        /** The load is over, however it went; another one may begin. */
        fun end() = synchronized(this@WorldLoadDesk) {
            if (current === this) {
                current = null
                _progress.value = null
            }
        }
    }
}
