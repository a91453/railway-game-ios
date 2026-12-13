package io.github.a91453.railwaygame

import android.content.Context
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.channels.FileChannel
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.util.Properties
import java.util.zip.CRC32

/** A slot's files as [SaveSlotRepository.readSlot] read them back. */
class SaveSlotPayload(
    val save: ByteArray,
    /** The paused lines' file beside the save, `null` for none. */
    val suspendedLines: ByteArray?,
    /** The slot was saved with a paused lines' file that is missing now, or is not the one written. */
    val suspendedLinesDamaged: Boolean,
)

/**
 * Persists real `SavedGame` JSON files inside Android `filesDir/saves/` alongside
 * compact `.meta` sidecars for instant slot enumeration without parsing full world JSONs.
 *
 * Decision 1283: beside a save may lie its paused lines' file (`.suspended.json`,
 * from [GameCoreNative.suspendedExport]), what each paused line ran before its
 * pause. GameCore names the save it belongs to inside it, so a file left from an
 * earlier save of the slot is refused when read back, never applied to the wrong save.
 *
 * Decision 1419: a slot's files are one set, written in two steps. First every
 * file is written beside its place under a temporary name and flushed to the
 * disk, the `.meta` last: it holds the length and checksum of the other two,
 * so it is the set's seal. Then the files take their places, the seal last. A
 * write cut short at any point leaves either the old set or the new one: the
 * next repository opened on the folder ([recoverInterruptedWrites]) finishes
 * a sealed set and throws away an unsealed one. A save whose bytes no longer
 * match its seal is not read at all.
 *
 * The autosave keeps the one before it too: before a new autosave takes its
 * place, the current one moves to [AUTOSAVE_PREVIOUS_ID], unless its own seal
 * says it is damaged (a damaged autosave never replaces a sound earlier one).
 */
class SaveSlotRepository(
    filesRootDir: File,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    constructor(context: Context) : this(context.applicationContext.filesDir)

    private val savesDir: File = File(filesRootDir, "saves").apply {
        mkdirs()
    }

    /**
     * Tests only: called after each step of a write with its name, so a test can
     * stop the write there (by throwing) as a killed process would.
     */
    internal var afterStep: ((String) -> Unit)? = null

    init {
        recoverInterruptedWrites()
    }

    @Synchronized
    fun listSlots(): List<SaveSlotSummary> {
        val files = savesDir.listFiles { file ->
            file.isFile && file.name.endsWith(SAVE_EXT)
        } ?: return emptyList()

        val summaries = files.map { saveFile ->
            val id = saveFile.name.removeSuffix(SAVE_EXT)
            // Fall back to file metadata when the sidecar is missing or unreadable.
            val props = readProperties(File(savesDir, "$id$META_EXT")) ?: Properties()
            val isAuto = props.getProperty("isAutosave")?.toBooleanStrictOrNull()
                ?: (id == AUTOSAVE_ID || id == AUTOSAVE_PREVIOUS_ID)
            val name = props.getProperty("name")?.takeIf { it.isNotBlank() } ?: id
            val savedAt = props.getProperty("savedAt")?.toLongOrNull() ?: saveFile.lastModified()
            val day = props.getProperty("dayNumber")?.toIntOrNull() ?: 1
            val balance = props.getProperty("balanceCents")?.toLongOrNull() ?: 0L
            val lines = props.getProperty("lineCount")?.toIntOrNull() ?: 0
            val stations = props.getProperty("stationCount")?.toIntOrNull() ?: 0
            val trains = props.getProperty("trainCount")?.toIntOrNull() ?: 0

            SaveSlotSummary(
                id = id,
                name = name,
                isAutosave = isAuto,
                savedAtEpochMillis = savedAt,
                dayNumber = day,
                balanceCents = balance,
                lineCount = lines,
                stationCount = stations,
                trainCount = trains,
                fileSizeBytes = saveFile.length(),
                isPreviousAutosave = id == AUTOSAVE_PREVIOUS_ID,
                writeOrder = props.getProperty("writeOrder")?.toLongOrNull() ?: 0L,
            )
        }
        return sortSaveSlots(summaries)
    }

    /**
     * The slots a cold start tries, the one written last first ([coldStartOrder]):
     * the autosave made when the app last left the screen, unless a save by hand
     * came after it; then the autosave before it, then the older saves.
     */
    fun coldStartCandidates(): List<SaveSlotSummary> = coldStartOrder(listSlots())

    @Synchronized
    fun saveSlot(
        name: String,
        isAutosave: Boolean,
        bytes: ByteArray,
        dayNumber: Int,
        balanceCents: Long,
        lineCount: Int,
        stationCount: Int,
        trainCount: Int,
        suspendedLines: ByteArray? = null,
    ): SaveSlotSummary {
        savesDir.mkdirs()
        recoverInterruptedWrites()
        val existing = listSlots()
        val now = clock()
        val id = if (isAutosave) AUTOSAVE_ID else freshSlotId(now)
        val files = SlotFiles(id)
        val sidecar = suspendedLines?.takeIf(::hasSuspendedLines)
        // One more than every save on the disk: the order they were written in,
        // which a clock set back or forward cannot change.
        val writeOrder = (existing.maxOfOrNull { it.writeOrder } ?: 0L) + 1L

        val props = Properties().apply {
            setProperty("name", name)
            setProperty("isAutosave", isAutosave.toString())
            setProperty("savedAt", now.toString())
            setProperty("dayNumber", dayNumber.toString())
            setProperty("balanceCents", balanceCents.toString())
            setProperty("lineCount", lineCount.toString())
            setProperty("stationCount", stationCount.toString())
            setProperty("trainCount", trainCount.toString())
            setProperty("writeOrder", writeOrder.toString())
            setProperty(SEAL_SAVE_BYTES, bytes.size.toString())
            setProperty(SEAL_SAVE_CRC, crc32(bytes).toString())
            if (sidecar != null) {
                setProperty(SEAL_SUSPENDED_BYTES, sidecar.size.toString())
                setProperty(SEAL_SUSPENDED_CRC, crc32(sidecar).toString())
            }
        }
        val sealBytes = ByteArrayOutputStream().use { out ->
            props.store(out, "AlongTheLine Android save metadata")
            out.toByteArray()
        }

        // Step one: the whole set beside its place, the seal last.
        try {
            writeDurably(files.staged(files.save), bytes)
            step("stage-save")
            if (sidecar != null) writeDurably(files.staged(files.suspended), sidecar)
            step("stage-suspended")
            writeDurably(files.staged(files.meta), sealBytes)
        } catch (failure: IOException) {
            // The disk is full or refuses the write: what was there stays as it was.
            files.discardStaged()
            throw failure
        }
        step("stage-seal")

        // Step two: the set takes its place.
        if (!finishStagedWrite(files)) throw IOException("The save was not written whole.")
        syncDirectory()

        return SaveSlotSummary(
            id = id,
            name = name,
            isAutosave = isAutosave,
            savedAtEpochMillis = now,
            dayNumber = dayNumber,
            balanceCents = balanceCents,
            lineCount = lineCount,
            stationCount = stationCount,
            trainCount = trainCount,
            fileSizeBytes = files.save.length(),
            writeOrder = writeOrder,
        )
    }

    /**
     * Slot [id]'s save and its paused lines' file, or `null` when there is no
     * such save, it cannot be read, or its bytes are not the ones its seal names.
     * A save from before the seal (decision 1419) is read as it is.
     */
    @Synchronized
    fun readSlot(id: String): SaveSlotPayload? {
        val files = sanitizeId(id)?.let(::SlotFiles) ?: return null
        if (!files.save.isFile) return null
        val save = runCatching { files.save.readBytes() }.getOrNull()?.takeIf { it.isNotEmpty() } ?: return null
        val seal = readProperties(files.meta)?.let(::sealOf)
        if (seal != null && !seal.namesSave(save)) return null
        val sidecar = if (files.suspended.isFile) runCatching { files.suspended.readBytes() }.getOrNull() else null
        return when {
            // Before the seal: GameCore itself refuses a file of another save.
            seal == null -> SaveSlotPayload(save, sidecar, suspendedLinesDamaged = false)
            // Saved with no paused line: a file lying there is not this save's.
            !seal.hasSuspended -> SaveSlotPayload(save, null, suspendedLinesDamaged = false)
            sidecar != null && seal.namesSuspended(sidecar) -> SaveSlotPayload(save, sidecar, suspendedLinesDamaged = false)
            else -> SaveSlotPayload(save, null, suspendedLinesDamaged = true)
        }
    }

    fun readSlotBytes(id: String): ByteArray? = readSlot(id)?.save

    /**
     * The paused lines' file saved beside slot [id], or `null` for none. Hand it to
     * [GameCoreNative.suspendedImport] with the world read from the same slot.
     */
    fun readSuspendedLines(id: String): ByteArray? = readSlot(id)?.suspendedLines

    @Synchronized
    fun deleteSlot(id: String): Boolean {
        val files = sanitizeId(id)?.let(::SlotFiles) ?: return false
        // The seal first: a delete cut short leaves no sealed set without its save.
        if (files.meta.exists()) files.meta.delete()
        val deletedSave = !files.save.exists() || files.save.delete()
        if (files.suspended.exists()) files.suspended.delete()
        files.discardStaged()
        return deletedSave
    }

    // MARK: Two-step writes

    private inner class SlotFiles(val id: String) {
        val save = File(savesDir, "$id$SAVE_EXT")
        val suspended = File(savesDir, "$id$SUSPENDED_EXT")
        val meta = File(savesDir, "$id$META_EXT")

        fun staged(file: File) = File(savesDir, "${file.name}$STAGED_EXT")

        fun discardStaged() {
            for (file in listOf(save, suspended, meta)) staged(file).delete()
        }
    }

    /** What a `.meta` says of the files it was written with. */
    private class Seal(
        val saveBytes: Long,
        val saveCrc: Long,
        /** -1 for a save with no paused lines' file. */
        val suspendedBytes: Long,
        val suspendedCrc: Long,
    ) {
        val hasSuspended: Boolean get() = suspendedBytes >= 0L
        fun namesSave(bytes: ByteArray) = bytes.size.toLong() == saveBytes && crc32(bytes) == saveCrc
        fun namesSuspended(bytes: ByteArray) = bytes.size.toLong() == suspendedBytes && crc32(bytes) == suspendedCrc
        fun namesSave(file: File) = file.isFile && file.length() == saveBytes && crcOf(file) == saveCrc
        fun namesSuspended(file: File) = file.isFile && file.length() == suspendedBytes && crcOf(file) == suspendedCrc
    }

    /** `null` for a `.meta` written before decision 1419. */
    private fun sealOf(props: Properties): Seal? {
        val saveBytes = props.getProperty(SEAL_SAVE_BYTES)?.toLongOrNull() ?: return null
        val saveCrc = props.getProperty(SEAL_SAVE_CRC)?.toLongOrNull() ?: return null
        val suspendedBytes = props.getProperty(SEAL_SUSPENDED_BYTES)?.toLongOrNull()
        val suspendedCrc = props.getProperty(SEAL_SUSPENDED_CRC)?.toLongOrNull()
        return if (suspendedBytes != null && suspendedCrc != null) {
            Seal(saveBytes, saveCrc, suspendedBytes, suspendedCrc)
        } else {
            Seal(saveBytes, saveCrc, -1L, 0L)
        }
    }

    /**
     * The seal of [files]' staged set when every file it names is whole, either
     * still staged or already in its place; `null` for a set cut short.
     */
    private fun stagedSeal(files: SlotFiles): Seal? {
        val seal = readProperties(files.staged(files.meta))?.let(::sealOf) ?: return null
        val stagedSave = files.staged(files.save)
        val saveWhole = if (stagedSave.exists()) seal.namesSave(stagedSave) else seal.namesSave(files.save)
        if (!saveWhole) return null
        if (seal.hasSuspended) {
            val stagedSuspended = files.staged(files.suspended)
            val whole = if (stagedSuspended.exists()) seal.namesSuspended(stagedSuspended) else seal.namesSuspended(files.suspended)
            if (!whole) return null
        }
        return seal
    }

    /**
     * Puts [files]' staged set in its place, or throws it away when it is not
     * whole. Every step can be done again after a write cut short, so the same
     * code finishes a write and recovers one. `false` when nothing was sealed.
     */
    private fun finishStagedWrite(files: SlotFiles): Boolean {
        val seal = stagedSeal(files)
        if (seal == null) {
            files.discardStaged()
            return false
        }
        val stagedSave = files.staged(files.save)
        // Only while the new save still waits: once it took the place, what lies
        // there is the new autosave, not the one to keep.
        if (files.id == AUTOSAVE_ID && stagedSave.exists()) keepPreviousAutosave()
        if (stagedSave.exists()) move(stagedSave, files.save)
        step("commit-save")
        val stagedSuspended = files.staged(files.suspended)
        if (seal.hasSuspended) {
            if (stagedSuspended.exists()) move(stagedSuspended, files.suspended)
        } else {
            stagedSuspended.delete()
            files.suspended.delete()
        }
        step("commit-suspended")
        move(files.staged(files.meta), files.meta)
        step("commit-seal")
        return true
    }

    /**
     * Moves the current autosave to [AUTOSAVE_PREVIOUS_ID]: its seal off the
     * earlier one first, then the save, its paused lines' file, and its seal
     * last. Left alone when its own seal says it is damaged.
     */
    private fun keepPreviousAutosave() {
        val current = SlotFiles(AUTOSAVE_ID)
        val previous = SlotFiles(AUTOSAVE_PREVIOUS_ID)
        val seal = readProperties(current.meta)?.let(::sealOf)
        // Whether the current autosave's other files belong beside previous' save now.
        val carry: Boolean
        if (current.save.isFile) {
            if (seal != null && !seal.namesSave(current.save)) return
            previous.meta.delete()
            step("keep-unseal")
            move(current.save, previous.save)
            step("keep-save")
            carry = true
        } else {
            // A move cut short earlier: the save went, its seal still waits here.
            carry = seal != null && seal.namesSave(previous.save)
        }
        if (carry) {
            if (current.suspended.isFile) {
                move(current.suspended, previous.suspended)
            } else if (seal == null || !seal.hasSuspended || !seal.namesSuspended(previous.suspended)) {
                // None to carry, and what lies beside previous' save is not the one
                // this seal names (it went over before a move cut short): an older one.
                previous.suspended.delete()
            }
            step("keep-suspended")
            if (current.meta.isFile) move(current.meta, previous.meta)
            step("keep-seal")
        } else {
            current.meta.delete()
            current.suspended.delete()
        }
    }

    /**
     * Finishes or throws away what a write cut short left behind (a killed
     * process, a full disk): run when the repository opens and before each write.
     */
    @Synchronized
    internal fun recoverInterruptedWrites() {
        val staged = savesDir.listFiles { file -> file.isFile && file.name.endsWith(STAGED_EXT) } ?: return
        if (staged.isEmpty()) return
        val ids = staged.mapNotNull { file ->
            val name = file.name.removeSuffix(STAGED_EXT)
            SLOT_EXTS.firstOrNull { name.endsWith(it) }?.let { name.removeSuffix(it) }
        }.toSet()
        for (id in ids) {
            val files = sanitizeId(id)?.let(::SlotFiles) ?: continue
            runCatching { finishStagedWrite(files) }.onFailure { files.discardStaged() }
        }
        // Anything else left with the temporary name belongs to no slot.
        savesDir.listFiles { file -> file.isFile && file.name.endsWith(STAGED_EXT) }?.forEach { it.delete() }
        syncDirectory()
    }

    private fun step(name: String) {
        afterStep?.invoke(name)
    }

    /** A manual slot's id from the time, moved on while a slot of that id exists. */
    private fun freshSlotId(now: Long): String {
        var stamp = now
        while (File(savesDir, "slot_$stamp$SAVE_EXT").exists()) stamp += 1L
        return "slot_$stamp"
    }

    /** Writes [bytes] to [target] and has the system put them on the disk before it answers. */
    private fun writeDurably(target: File, bytes: ByteArray) {
        FileOutputStream(target).use { out ->
            out.write(bytes)
            out.flush()
            out.fd.sync()
        }
        if (target.length() != bytes.size.toLong()) throw IOException("Short write of ${target.name}")
    }

    /** Puts [from] in [to]'s place in one step where the file system can, replacing it. */
    private fun move(from: File, to: File) {
        try {
            Files.move(from.toPath(), to.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (_: AtomicMoveNotSupportedException) {
            Files.move(from.toPath(), to.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    /** Has the folder's own entries (the new names) put on the disk, where the system allows it. */
    private fun syncDirectory() {
        try {
            FileChannel.open(savesDir.toPath(), StandardOpenOption.READ).use { it.force(true) }
        } catch (_: IOException) {
            // Not every file system opens a folder: the files themselves are on the disk.
        } catch (_: UnsupportedOperationException) {
        }
    }

    private fun readProperties(file: File): Properties? {
        if (!file.isFile) return null
        return runCatching {
            Properties().apply { FileInputStream(file).use { load(it) } }
        }.getOrNull()
    }

    private fun hasSuspendedLines(bytes: ByteArray): Boolean {
        if (bytes.isEmpty()) return false
        val text = bytes.toString(Charsets.UTF_8)
        return !EMPTY_LINES_REGEX.containsMatchIn(text)
    }

    private fun sanitizeId(id: String): String? {
        if (id.isBlank() || id.contains('/') || id.contains('\\') || id.contains("..")) return null
        return id
    }

    companion object {
        const val AUTOSAVE_ID = "autosave"
        /** The autosave before the current one (decision 1419). */
        const val AUTOSAVE_PREVIOUS_ID = "autosave_prev"
        private const val SAVE_EXT = ".railway.json"
        private const val META_EXT = ".meta"
        private const val SUSPENDED_EXT = ".suspended.json"
        private const val STAGED_EXT = ".tmp"
        private val SLOT_EXTS = listOf(SAVE_EXT, SUSPENDED_EXT, META_EXT)
        private const val SEAL_SAVE_BYTES = "saveBytes"
        private const val SEAL_SAVE_CRC = "saveCrc32"
        private const val SEAL_SUSPENDED_BYTES = "suspendedBytes"
        private const val SEAL_SUSPENDED_CRC = "suspendedCrc32"
        private val EMPTY_LINES_REGEX = Regex("\"lines\"\\s*:\\s*\\[\\s*\\]")

        private fun crc32(bytes: ByteArray): Long = CRC32().apply { update(bytes) }.value

        private fun crcOf(file: File): Long? = runCatching { crc32(file.readBytes()) }.getOrNull()
    }
}
