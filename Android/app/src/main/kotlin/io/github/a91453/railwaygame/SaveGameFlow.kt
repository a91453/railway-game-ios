package io.github.a91453.railwaygame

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
) {
    /** What to tell the player about it, `null` when it opened as expected. */
    val notice: SessionNotice?
        get() = when {
            unreadable.isNotEmpty() && slot == null -> SessionNotice.SAVES_UNREADABLE
            unreadable.isNotEmpty() -> SessionNotice.EARLIER_SAVE_OPENED
            suspended.isIncomplete -> SessionNotice.PAUSED_LINES_NOT_RESTORED
            else -> null
        }
}

/**
 * Opens the game where the player left it: the first of [repo]'s
 * [SaveSlotRepository.coldStartCandidates] that opens, and the bundled game
 * ([demo]) when there is no save or none opens. Throws what [SaveBridge.load]
 * throws when the bundled game itself cannot be read.
 */
internal fun openColdStart(repo: SaveSlotRepository?, bridge: SaveBridge, demo: () -> ByteArray): ColdStart {
    val unreadable = ArrayList<SaveSlotSummary>()
    if (repo != null) {
        for (slot in repo.coldStartCandidates()) {
            val opened = openSlot(repo, slot, bridge)
            if (opened != null) return ColdStart(opened.world, slot, opened.suspended, unreadable)
            unreadable += slot
        }
    }
    val world = bridge.load(demo())
    if (world == 0L) throw IllegalArgumentException("The bundled game has no world.")
    return ColdStart(world, null, SuspendedRestore.NONE, unreadable)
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
        )
    }.getOrNull()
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

    val pending: Boolean get() = changes.get() != saved.get()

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
