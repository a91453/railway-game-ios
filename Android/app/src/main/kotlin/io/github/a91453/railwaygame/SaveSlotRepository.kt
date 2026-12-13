package io.github.a91453.railwaygame

import android.content.Context
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.Properties

/**
 * Persists real `SavedGame` JSON files inside Android `filesDir/saves/` alongside
 * compact `.meta` sidecars for instant slot enumeration without parsing full world JSONs.
 *
 * Decision 1283: beside a save may lie its paused lines' file (`.suspended.json`,
 * from [GameCoreNative.suspendedExport]), what each paused line ran before its
 * pause. GameCore names the save it belongs to inside it, so a file left from an
 * earlier save of the slot (or cut off by a crash between the two writes) is
 * refused when read back, never applied to the wrong save.
 */
class SaveSlotRepository(filesRootDir: File) {
    constructor(context: Context) : this(context.applicationContext.filesDir)

    private val savesDir: File = File(filesRootDir, "saves").apply {
        mkdirs()
    }

    fun listSlots(): List<SaveSlotSummary> {
        val files = savesDir.listFiles { file ->
            file.isFile && file.name.endsWith(SAVE_EXT)
        } ?: return emptyList()

        val summaries = files.mapNotNull { saveFile ->
            val id = saveFile.name.removeSuffix(SAVE_EXT)
            val metaFile = File(savesDir, "$id$META_EXT")
            val props = Properties()
            if (metaFile.isFile) {
                try {
                    FileInputStream(metaFile).use { props.load(it) }
                } catch (_: Exception) {
                    // Fall back to file metadata when sidecar is missing or unreadable.
                }
            }
            val isAuto = props.getProperty("isAutosave")?.toBooleanStrictOrNull() ?: (id == AUTOSAVE_ID)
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
            )
        }
        return sortSaveSlots(summaries)
    }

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
        val now = System.currentTimeMillis()
        val id = if (isAutosave) AUTOSAVE_ID else "slot_$now"
        val saveFile = File(savesDir, "$id$SAVE_EXT")
        writeAtomically(saveFile, bytes)
        val suspendedFile = File(savesDir, "$id$SUSPENDED_EXT")
        if (hasSuspendedLines(suspendedLines)) {
            writeAtomically(suspendedFile, suspendedLines!!)
        } else if (suspendedFile.exists()) {
            suspendedFile.delete()
        }

        val props = Properties().apply {
            setProperty("name", name)
            setProperty("isAutosave", isAutosave.toString())
            setProperty("savedAt", now.toString())
            setProperty("dayNumber", dayNumber.toString())
            setProperty("balanceCents", balanceCents.toString())
            setProperty("lineCount", lineCount.toString())
            setProperty("stationCount", stationCount.toString())
            setProperty("trainCount", trainCount.toString())
        }
        val metaFile = File(savesDir, "$id$META_EXT")
        val tmpMeta = File(savesDir, "$id$META_EXT.tmp")
        FileOutputStream(tmpMeta).use { props.store(it, "AlongTheLine Android save metadata") }
        if (!tmpMeta.renameTo(metaFile)) {
            tmpMeta.copyTo(metaFile, overwrite = true)
            tmpMeta.delete()
        }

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
            fileSizeBytes = saveFile.length(),
        )
    }

    fun readSlotBytes(id: String): ByteArray? {
        val safeId = sanitizeId(id) ?: return null
        val saveFile = File(savesDir, "$safeId$SAVE_EXT")
        if (!saveFile.isFile) return null
        return runCatching { saveFile.readBytes() }.getOrNull()
    }

    /**
     * The paused lines' file saved beside slot [id], or `null` for none. Hand it to
     * [GameCoreNative.suspendedImport] with the world read from the same slot.
     */
    fun readSuspendedLines(id: String): ByteArray? {
        val safeId = sanitizeId(id) ?: return null
        val file = File(savesDir, "$safeId$SUSPENDED_EXT")
        if (!file.isFile) return null
        return runCatching { file.readBytes() }.getOrNull()
    }

    fun deleteSlot(id: String): Boolean {
        val safeId = sanitizeId(id) ?: return false
        val saveFile = File(savesDir, "$safeId$SAVE_EXT")
        val metaFile = File(savesDir, "$safeId$META_EXT")
        val suspendedFile = File(savesDir, "$safeId$SUSPENDED_EXT")
        val deletedSave = !saveFile.exists() || saveFile.delete()
        if (metaFile.exists()) metaFile.delete()
        if (suspendedFile.exists()) suspendedFile.delete()
        return deletedSave
    }

    /** Writes [bytes] to a temporary file beside [target], then puts it in [target]'s place. */
    private fun writeAtomically(target: File, bytes: ByteArray) {
        val tmp = File(target.parentFile, "${target.name}.tmp")
        FileOutputStream(tmp).use { it.write(bytes) }
        if (!tmp.renameTo(target)) {
            tmp.copyTo(target, overwrite = true)
            tmp.delete()
        }
    }

    /**
     * Whether [bytes] hold a paused line: not missing, not empty and not `"lines": []`.
     * Decision 1400 (REVIEW-L51 P3-10): kept for files an older build wrote, though
     * the native export no longer hands over an empty list (decision 1296).
     */
    private fun hasSuspendedLines(bytes: ByteArray?): Boolean =
        bytes != null && bytes.isNotEmpty() && !EMPTY_LINES_REGEX.containsMatchIn(bytes.toString(Charsets.UTF_8))

    private fun sanitizeId(id: String): String? {
        if (id.isBlank() || id.contains('/') || id.contains('\\') || id.contains("..")) return null
        return id
    }

    companion object {
        const val AUTOSAVE_ID = "autosave"
        private const val SAVE_EXT = ".railway.json"
        private const val META_EXT = ".meta"
        private const val SUSPENDED_EXT = ".suspended.json"
        /** `"lines": []`, with any whitespace between its parts. */
        private val EMPTY_LINES_REGEX = Regex("""\"lines\"\s*:\s*\[\s*\]""")
    }
}
