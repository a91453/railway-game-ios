package io.github.a91453.railwaygame

import java.io.File
import java.io.FileInputStream
import java.util.Properties
import java.util.zip.CRC32

/** Decision 1717: how the saves stand, worst first. */
enum class SaveHealthGrade { HEALTHY, ATTENTION, RECOVERY_NEEDED }

enum class SaveHealthIssueKind {
    /** A save that is empty, cannot be read, or is not the one its seal names (decision 1419). */
    DAMAGED_SAVE,
    /** A sound save whose paused lines' file is missing or not the one written (decision 1283). */
    DAMAGED_PAUSED_LINES,
    /** A temporary file of a write cut short that nothing finished or threw away. */
    INTERRUPTED_WRITE,
    /** An earlier start died while it read or ran a save (decision 1421's mark). */
    FAILED_LAUNCH,
}

data class SaveHealthIssue(val kind: SaveHealthIssueKind, val count: Int)

data class SaveHealthReport(
    val grade: SaveHealthGrade,
    val totalSlots: Int,
    /** Every file in the saves' folder. */
    val totalBytes: Long,
    val damagedCount: Int,
    val orphanTempCount: Int,
    /** A sound earlier autosave ([SaveSlotRepository.AUTOSAVE_PREVIOUS_ID]) is kept. */
    val hasAutosaveBackup: Boolean,
    val issues: List<SaveHealthIssue>,
) {
    fun count(kind: SaveHealthIssueKind): Int = issues.firstOrNull { it.kind == kind }?.count ?: 0
}

/**
 * Decision 1717 (Android counterpart of iOS decision 1636): a read-only look
 * at the saves' folder. It checks each slot against its seal the way
 * [SaveSlotRepository.readSlot] does, counts temporary files a write left,
 * and reads decision 1421's cold start mark; it never writes, moves or
 * removes a file, and never changes what the repository reads. Ask through
 * [SaveSlotRepository.inspectHealth]: a save being written meanwhile looks damaged (decision 2609).
 */
object SaveHealthAdvisor {
    /** A temporary file younger than this may be a write still going on. */
    const val STALE_TEMP_MILLIS = 60_000L

    fun inspect(
        savesDir: File,
        slots: List<SaveSlotSummary>,
        nowMillis: Long = System.currentTimeMillis(),
    ): SaveHealthReport {
        val files = savesDir.listFiles()?.filter { it.isFile }.orEmpty()
        val totalBytes = files.sumOf { it.length() }
        val orphanTemps = files.count { file ->
            file.name.endsWith(SaveSlotRepository.STAGED_EXT) && nowMillis - file.lastModified() >= STALE_TEMP_MILLIS
        }

        var damaged = 0
        var damagedPausedLines = 0
        val damagedIds = HashSet<String>()
        for (slot in slots) {
            when (slotCondition(savesDir, slot.id)) {
                SlotCondition.SOUND -> Unit
                SlotCondition.DAMAGED -> {
                    damaged += 1
                    damagedIds += slot.id
                }
                SlotCondition.PAUSED_LINES_DAMAGED -> damagedPausedLines += 1
            }
        }
        val hasBackup = slots.any { it.id == SaveSlotRepository.AUTOSAVE_PREVIOUS_ID && it.id !in damagedIds }
        val failedLaunch = failedLaunchDetected(savesDir)

        val issues = buildList {
            if (failedLaunch) add(SaveHealthIssue(SaveHealthIssueKind.FAILED_LAUNCH, 1))
            if (damaged > 0) add(SaveHealthIssue(SaveHealthIssueKind.DAMAGED_SAVE, damaged))
            if (damagedPausedLines > 0) add(SaveHealthIssue(SaveHealthIssueKind.DAMAGED_PAUSED_LINES, damagedPausedLines))
            if (orphanTemps > 0) add(SaveHealthIssue(SaveHealthIssueKind.INTERRUPTED_WRITE, orphanTemps))
        }
        val autosaveDamaged = SaveSlotRepository.AUTOSAVE_ID in damagedIds
        val grade = when {
            failedLaunch -> SaveHealthGrade.RECOVERY_NEEDED
            slots.isNotEmpty() && damaged == slots.size -> SaveHealthGrade.RECOVERY_NEEDED
            autosaveDamaged && !hasBackup -> SaveHealthGrade.RECOVERY_NEEDED
            issues.isNotEmpty() -> SaveHealthGrade.ATTENTION
            else -> SaveHealthGrade.HEALTHY
        }
        return SaveHealthReport(
            grade = grade,
            totalSlots = slots.size,
            totalBytes = totalBytes,
            damagedCount = damaged,
            orphanTempCount = orphanTemps,
            hasAutosaveBackup = hasBackup,
            issues = issues,
        )
    }

    internal enum class SlotCondition { SOUND, DAMAGED, PAUSED_LINES_DAMAGED }

    /** Slot [id] against its seal; a save from before the seal is sound when it is not empty. */
    internal fun slotCondition(savesDir: File, id: String): SlotCondition {
        if (id.isBlank() || id.contains('/') || id.contains('\\') || id.contains("..")) return SlotCondition.DAMAGED
        val save = File(savesDir, "$id${SaveSlotRepository.SAVE_EXT}")
        if (!save.isFile || save.length() !in 1L..SaveSlotRepository.MAX_SAVE_BYTES) return SlotCondition.DAMAGED
        val seal = readProperties(File(savesDir, "$id${SaveSlotRepository.META_EXT}"))
        val saveBytes = seal?.getProperty(SaveSlotRepository.SEAL_SAVE_BYTES)?.toLongOrNull()
        val saveCrc = seal?.getProperty(SaveSlotRepository.SEAL_SAVE_CRC)?.toLongOrNull()
        if (saveBytes == null || saveCrc == null) {
            return if (canRead(save)) SlotCondition.SOUND else SlotCondition.DAMAGED
        }
        if (!matches(save, saveBytes, saveCrc)) return SlotCondition.DAMAGED
        val suspendedBytes = seal.getProperty(SaveSlotRepository.SEAL_SUSPENDED_BYTES)?.toLongOrNull()
        val suspendedCrc = seal.getProperty(SaveSlotRepository.SEAL_SUSPENDED_CRC)?.toLongOrNull()
        if (suspendedBytes == null || suspendedCrc == null) return SlotCondition.SOUND
        val suspended = File(savesDir, "$id${SaveSlotRepository.SUSPENDED_EXT}")
        return if (matches(suspended, suspendedBytes, suspendedCrc)) SlotCondition.SOUND else SlotCondition.PAUSED_LINES_DAMAGED
    }

    /**
     * Whether decision 1421's mark says an earlier start did not reach a
     * steady game: it counts more than one start in a row, or names saves
     * passed by. This start's own mark (one start, no suspect) is no failure.
     */
    internal fun failedLaunchDetected(savesDir: File): Boolean {
        val props = readProperties(File(savesDir, SaveSlotRepository.LAUNCH_MARK_NAME)) ?: return false
        val attempts = props.getProperty("attempts")?.toIntOrNull() ?: 1
        val suspects = props.getProperty("suspects")?.toIntOrNull() ?: 0
        return attempts > 1 || suspects > 0
    }

    private fun matches(file: File, bytes: Long, crc: Long): Boolean =
        file.isFile && file.length() == bytes && crcOf(file) == crc

    private fun canRead(file: File): Boolean = runCatching { FileInputStream(file).use { it.read() >= 0 } }.getOrDefault(false)

    /** Read in pieces, so a large save is never held whole. */
    private fun crcOf(file: File): Long? = runCatching {
        val crc = CRC32()
        val buffer = ByteArray(64 * 1024)
        FileInputStream(file).use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                crc.update(buffer, 0, read)
            }
        }
        crc.value
    }.getOrNull()

    private fun readProperties(file: File): Properties? {
        if (!file.isFile) return null
        return runCatching { Properties().apply { FileInputStream(file).use { load(it) } } }.getOrNull()
    }
}
