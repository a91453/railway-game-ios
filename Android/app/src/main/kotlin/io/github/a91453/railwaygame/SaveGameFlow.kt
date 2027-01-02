package io.github.a91453.railwaygame

import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * Decision 1419: how a save and a world meet, apart from the thread and the
 * screen, so it runs in plain JVM tests with a [SaveBridge] that is not GameCore.
 */

/** What became of a save's paused lines' file when the save was read back. */
enum class SuspendedRestore {
    /** The save has no paused line. */
    NONE,
    /** Every paused line resumes to the service it ran before. */
    RESTORED,
    /** GameCore refused the file ([GameCoreNative.SUSPENDED_UNREADABLE]). */
    UNREADABLE,
    /** The file was written beside another save ([GameCoreNative.SUSPENDED_OTHER_SAVE]). */
    OTHER_SAVE,
    /** The save was written with one that is missing or damaged on the disk. */
    FILE_DAMAGED;

    /** The save itself is loaded; its paused lines do not resume to what they ran. */
    val isIncomplete: Boolean get() = this == UNREADABLE || this == OTHER_SAVE || this == FILE_DAMAGED

    companion object {
        /** From [GameCoreNative.suspendedImport]'s answer: a count, or a negative status. */
        fun ofImport(code: Int): SuspendedRestore = when {
            code >= 0 -> RESTORED
            code == GameCoreNative.SUSPENDED_OTHER_SAVE -> OTHER_SAVE
            else -> UNREADABLE
        }
    }
}

/** Why the game did not open; the screen says it in the player's language. */
enum class LoadFailure {
    /** Neither a save nor the bundled game could be read. */
    GAME_UNREADABLE,
    /** GameCore itself did not load on this device. */
    ENGINE_UNAVAILABLE,
}

/** Something the player should know that no panel is open to say. */
enum class SessionNotice {
    /** The newest save could not be read; an earlier one was opened. */
    EARLIER_SAVE_OPENED,
    /** No save could be read; the bundled game was opened. */
    SAVES_UNREADABLE,
    /** The save is open; its paused lines do not resume to what they ran before. */
    PAUSED_LINES_NOT_RESTORED,
    /** The game could not be saved when the app left the screen. */
    AUTOSAVE_FAILED,
    /** Decision 1421: the app closed while it last opened a save; that save was passed by for an earlier one. */
    CRASHED_SAVE_SKIPPED,
    /** Decision 1421: as [CRASHED_SAVE_SKIPPED], and no other save opened: the bundled game was opened. */
    CRASHED_SAVES_SKIPPED_BUNDLED_OPENED,
}

/** GameCore's calls a save passes through: [NativeSaveBridge] in the app. */
interface SaveBridge {
    /** A new world of [save]; 0 or a throw for one GameCore cannot read. */
    fun load(save: ByteArray): Long
    fun free(world: Long)
    /** Whether the world has a place on the Earth, so the map can show it. */
    fun hasMap(world: Long): Boolean
    fun suspendedImport(world: Long, sidecar: ByteArray): Int
    fun saveWorld(world: Long): ByteArray?
    fun suspendedExport(world: Long): ByteArray?
}

object NativeSaveBridge : SaveBridge {
    override fun load(save: ByteArray): Long = GameCoreNative.load(save)
    override fun free(world: Long) = GameCoreNative.free(world)
    override fun hasMap(world: Long): Boolean = GameCoreNative.anchor(world) != null
    override fun suspendedImport(world: Long, sidecar: ByteArray): Int = GameCoreNative.suspendedImport(world, sidecar)
    override fun saveWorld(world: Long): ByteArray? = GameCoreNative.saveWorld(world)
    override fun suspendedExport(world: Long): ByteArray? = GameCoreNative.suspendedExport(world)
}

/** A slot read into a world of its own. */
internal class OpenedSave(val world: Long, val slot: SaveSlotSummary, val suspended: SuspendedRestore)

/**
 * Reads [slot] into a new world, or `null` when its files cannot be read,
 * GameCore refuses the save, or the world has no map. The paused lines' file
 * is read right after the save, before the world changes; whatever becomes
 * of it, the save itself stays loaded and [OpenedSave.suspended] says what.
 */
internal fun openSlot(repo: SaveSlotRepository, slot: SaveSlotSummary, bridge: SaveBridge): OpenedSave? {
    val payload = repo.readSlot(slot.id) ?: return null
    val world = try {
        bridge.load(payload.save)
    } catch (_: Exception) {
        0L
    }
    if (world == 0L) return null
    if (!bridge.hasMap(world)) {
        bridge.free(world)
        return null
    }
    val sidecar = payload.suspendedLines
    val suspended = when {
        payload.suspendedLinesDamaged -> SuspendedRestore.FILE_DAMAGED
        sidecar == null -> SuspendedRestore.NONE
        else -> SuspendedRestore.ofImport(bridge.suspendedImport(world, sidecar))
    }
    return OpenedSave(world, slot, suspended)
}

/** The world a cold start opened. */
internal class ColdStart(
    val world: Long,
    /** The save it continues, `null` for the bundled game. */
    val slot: SaveSlotSummary?,
    val suspended: SuspendedRestore,
    /** The saves tried before it that could not be opened, newest first. */
    val unreadable: List<SaveSlotSummary>,
    /**
     * Decision 1421: the saves passed by because the app died while an
     * earlier start had one open ([SaveSlotRepository.beginColdStart]).
     */
    val skipped: List<SaveSlotSummary> = emptyList(),
) {
    /** Whether the world on the screen is the save written last, read whole: nothing to save yet. */
    val isNewestSaveAsWritten: Boolean get() = slot != null && unreadable.isEmpty() && skipped.isEmpty()

    /** What to tell the player about it, `null` when it opened as expected. */
    val notice: SessionNotice?
        get() = when {
            skipped.isNotEmpty() && slot == null -> SessionNotice.CRASHED_SAVES_SKIPPED_BUNDLED_OPENED
            skipped.isNotEmpty() -> SessionNotice.CRASHED_SAVE_SKIPPED
            unreadable.isNotEmpty() && slot == null -> SessionNotice.SAVES_UNREADABLE
            unreadable.isNotEmpty() -> SessionNotice.EARLIER_SAVE_OPENED
            suspended.isIncomplete -> SessionNotice.PAUSED_LINES_NOT_RESTORED
            else -> null
        }
}

/**
 * Decision 1829: before a cold start reads any save. When the 3D backend ended
 * the start before ([GraphicsStartupResolution.previousLaunchDiedIn3D]), the
 * save it had open is not to blame, so the newest save opens again rather than
 * an older one. The 3D view starts only once a save is open, so a save the app
 * died reading never comes with a 3D probe and is still passed by.
 */
internal fun clearSaveSuspicionAfter3DCrash(repo: SaveSlotRepository, graphics: GraphicsStartupResolution) {
    if (graphics.previousLaunchDiedIn3D) repo.clearInterruptedLoading()
}

/**
 * Opens the game where the player left it: the first of [repo]'s
 * [SaveSlotRepository.coldStartCandidates] that opens, and the bundled game
 * ([demo]) when there is no save or none opens. Throws what [SaveBridge.load]
 * throws when the bundled game itself cannot be read.
 *
 * Decision 1421: before each save is read its name is marked on the disk
 * ([SaveSlotRepository.markLoading]), and the mark stays until the game has
 * run a while ([SaveSlotRepository.markLaunchStable]). A save an earlier
 * start was reading when the app died is passed by ([ColdStart.skipped]) for
 * the next candidate, down to the bundled game, so no save ends the app at
 * every start. A read that ends with the app alive leaves no such mark.
 */
internal fun openColdStart(repo: SaveSlotRepository?, bridge: SaveBridge, demo: () -> ByteArray): ColdStart {
    val unreadable = ArrayList<SaveSlotSummary>()
    val skipped = ArrayList<SaveSlotSummary>()
    if (repo != null) {
        val suspects = repo.beginColdStart()
        for (slot in repo.coldStartCandidates()) {
            val target = LaunchTarget.of(slot)
            if (target in suspects) {
                skipped += slot
                continue
            }
            val opened = guardedRead(repo, target) { openSlot(repo, slot, bridge) }
            if (opened != null) return ColdStart(opened.world, slot, opened.suspended, unreadable, skipped)
            unreadable += slot
        }
    }
    val world = guardedRead(repo, LaunchTarget.BUNDLED_GAME) {
        val world = bridge.load(demo())
        if (world == 0L) throw IllegalArgumentException("The bundled game has no world.")
        world
    }
    return ColdStart(world, null, SuspendedRestore.NONE, unreadable, skipped)
}

/**
 * Runs [read] with [target] marked as being read. When [read] throws what
 * the game shows as "could not be opened" (an exception, or GameCore's
 * library not loading), the app lives on, so the mark is taken back:
 * [target] is no suspect at the next start. Any other error (memory, a
 * stack too deep) ends the app and leaves the mark.
 */
private inline fun <T> guardedRead(repo: SaveSlotRepository?, target: LaunchTarget, read: () -> T): T {
    repo?.markLoading(target)
    try {
        return read()
    } catch (failure: Exception) {
        repo?.markLoadEnded()
        throw failure
    } catch (failure: LinkageError) {
        repo?.markLoadEnded()
        throw failure
    }
}

/** What a slot's line in the list says of its world. */
internal class SlotStats(
    val dayNumber: Int,
    val balanceCents: Long,
    val lineCount: Int,
    val stationCount: Int,
    val trainCount: Int,
)

/**
 * Saves [world] to a slot of [repo]: the save, then its paused lines' file
 * read before the world changes (it names that very save). `null` when
 * GameCore cannot save the world or the files cannot be written; the slot's
 * earlier files stay as they were then.
 */
internal fun writeSlot(
    repo: SaveSlotRepository,
    bridge: SaveBridge,
    world: Long,
    name: String,
    isAutosave: Boolean,
    stats: SlotStats,
    /** Decision 2464: [SaveSlotSummary.gameRow]. */
    gameRow: String? = null,
): SaveSlotSummary? {
    val bytes = bridge.saveWorld(world)?.takeIf { it.isNotEmpty() } ?: return null
    val suspendedLines = bridge.suspendedExport(world)
    return runCatching {
        repo.saveSlot(
            name = name,
            isAutosave = isAutosave,
            bytes = bytes,
            dayNumber = stats.dayNumber,
            balanceCents = stats.balanceCents,
            lineCount = stats.lineCount,
            stationCount = stats.stationCount,
            trainCount = stats.trainCount,
            suspendedLines = suspendedLines,
            gameRow = gameRow,
        )
    }.getOrNull()
}

/**
 * Decision 2593 (AUD-07): bounds main-thread waits across [MainActivity.onStop] and
 * [MainActivity.onDestroy] well below Android's 5 s ANR ceiling while leaving the
 * non-daemon `GameCore` thread un-interrupted so an in-flight atomic autosave seals cleanly.
 */
internal object ActivityShutdownWaitBudget {
    const val AUTOSAVE_WAIT_MILLIS = 1_200L
    const val CLOSE_WAIT_MILLIS = 1_200L
    const val CLOSE_WAIT_AFTER_TIMEOUT_MILLIS = 800L

    fun closeWaitMillis(autosaveTimedOut: Boolean): Long =
        if (autosaveTimedOut) CLOSE_WAIT_AFTER_TIMEOUT_MILLIS else CLOSE_WAIT_MILLIS
}

enum class AutosaveResult { NOTHING_TO_SAVE, SAVED, FAILED }

/**
 * Whether the world changed since it was last saved, so leaving the screen
 * saves once and a second leave with nothing new does not push the earlier
 * autosave out with a copy of the current one.
 */
internal class UnsavedChanges(initiallyUnsaved: Boolean = false) {
    private val changes = AtomicLong(if (initiallyUnsaved) 1L else 0L)
    private val saved = AtomicLong(0L)
    private val freshGame = AtomicBoolean(false)
    private val playerChanged = AtomicBoolean(false)
    private val openedAt = AtomicLong(changes.get())

    val pending: Boolean get() = changes.get() != saved.get()

    /**
     * Decision 1421: a game just begun (the bundled one, or a new game) that
     * the player has neither changed nor saved by hand: only its clock ran.
     */
    val isUntouchedFreshGame: Boolean get() = freshGame.get() && !playerChanged.get()

    /**
     * Decision 1421: a save read back that has not moved since, not even its
     * clock: it is on the disk as it is, in the slot it was read from.
     */
    val isSaveAsReadBack: Boolean get() = !freshGame.get() && changes.get() == openedAt.get()

    /** Decision 1421: whether leaving this world for another loses something of the player's. */
    val switchGuard: WorldSwitchGuard
        get() = worldSwitchGuard(pending && !isSaveAsReadBack, isUntouchedFreshGame)

    /**
     * Another world is on the screen: [fresh] for one just begun (the
     * bundled game, a new game), not for a save read back. It does not say
     * whether that world is saved; [mark] and [markSaved] do.
     */
    fun worldOpened(fresh: Boolean) {
        freshGame.set(fresh)
        playerChanged.set(false)
        openedAt.set(changes.get())
    }

    /** The player built, bought or set something: the world is theirs now. */
    fun markPlayerChange() {
        playerChanged.set(true)
        mark()
    }

    /** The player saved the world by hand: it is theirs, and on the disk as it is now. */
    fun markSavedByPlayer() {
        freshGame.set(false)
        markSaved()
    }

    /** The world moved on: time passed, or the player built, bought, loaded or began something. */
    fun mark() {
        changes.incrementAndGet()
    }

    /** The world as it is now is on the disk. */
    fun markSaved() {
        saved.set(changes.get())
    }

    /**
     * Runs [save] when something changed since the last save that succeeded.
     * A change made while [save] runs stays pending for the next one.
     */
    fun saveIfPending(save: () -> Boolean): AutosaveResult {
        val at = changes.get()
        if (at == saved.get()) return AutosaveResult.NOTHING_TO_SAVE
        return if (save()) {
            saved.set(at)
            AutosaveResult.SAVED
        } else {
            AutosaveResult.FAILED
        }
    }
}

/** Decision 1421: what to do before another world takes the place of the one on the screen. */
enum class WorldSwitchGuard {
    /** Nothing of the player's would be lost: switch at once. */
    PROCEED,
    /** Ask first: save and switch, switch without saving, or stay. */
    CONFIRM,
}

/**
 * Whether a new game or another save may take the screen without asking:
 * yes when everything is saved ([unsavedChanges] `false`), and yes for a game
 * just begun that the player neither changed nor saved ([untouchedFreshGame]),
 * whose only change is its clock. Anything else is the player's and unsaved.
 */
internal fun worldSwitchGuard(unsavedChanges: Boolean, untouchedFreshGame: Boolean): WorldSwitchGuard =
    if (!unsavedChanges || untouchedFreshGame) WorldSwitchGuard.PROCEED else WorldSwitchGuard.CONFIRM

enum class WorldSwitchOutcome {
    SWITCHED,
    /** The game on the screen could not be saved first: it stays, nothing was opened. */
    SAVE_FAILED,
    /** The other world could not be opened: the game on the screen stays. */
    OPEN_FAILED,
    /** Decision 2559: the player cancelled before the other world was on the screen: the game there stays. */
    CANCELLED,
}

/**
 * Decision 2518: [command] as it waits for the GameCore thread, for the world counted [from]
 * alone. Once another one is [open] it is left undone, all of it: that game is not changed, not
 * charged, not marked as changed, and its screen is told nothing.
 */
internal fun <C> forWorldOnly(from: Long, open: () -> Long, command: (C) -> Unit): (C) -> Unit =
    { context -> if (open() == from) command(context) }

/**
 * Decision 1421: puts another world on the screen. With [saveFirst] (the
 * player chose to save and go on) the game on the screen is saved before
 * anything else, and when that fails nothing is opened and it stays. Then
 * [open] the other world (`null` when it cannot be), and only then [swap].
 *
 * Decision 2559: with [load], the player may cancel until the other world is taken. One cancelled
 * before its turn saves and opens nothing; a world that comes too late goes to [discard].
 */
internal inline fun <T : Any> switchWorld(
    noinline saveFirst: (() -> Boolean)?,
    load: WorldLoadDesk.Ticket? = null,
    discard: (T) -> Unit = {},
    open: () -> T?,
    swap: (T) -> Unit,
): WorldSwitchOutcome {
    if (saveFirst != null) {
        if (load?.reach(WorldLoadPhase.SAVING_FIRST) == false) return WorldSwitchOutcome.CANCELLED
        if (!saveFirst()) return WorldSwitchOutcome.SAVE_FAILED
    }
    if (load?.reach(WorldLoadPhase.OPENING) == false) return WorldSwitchOutcome.CANCELLED
    val opened = open()
        // What the player cancelled needs no word that it failed.
        ?: return if (load?.isWanted == false) WorldSwitchOutcome.CANCELLED else WorldSwitchOutcome.OPEN_FAILED
    if (load?.take() == false) {
        discard(opened)
        return WorldSwitchOutcome.CANCELLED
    }
    swap(opened)
    return WorldSwitchOutcome.SWITCHED
}
