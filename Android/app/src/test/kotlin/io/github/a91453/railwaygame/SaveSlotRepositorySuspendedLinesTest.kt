package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 1400 (REVIEW-L51 P3-10): the paused lines' file is written beside a save
 * only when it names a line; missing, empty and `"lines": []` (with any whitespace
 * between its parts) write none and take away one left from an earlier save.
 */
class SaveSlotRepositorySuspendedLinesTest {
    @get:Rule
    val folder = TemporaryFolder()

    private fun save(repository: SaveSlotRepository, suspended: ByteArray?) {
        repository.saveSlot(
            name = "Auto", isAutosave = true, bytes = "{}".toByteArray(), dayNumber = 1, balanceCents = 0,
            lineCount = 0, stationCount = 0, trainCount = 0, suspendedLines = suspended,
        )
    }

    @Test
    fun onlyAListWithALineIsWritten() {
        val repository = SaveSlotRepository(folder.root)
        val id = SaveSlotRepository.AUTOSAVE_ID
        val paused = "{\"save\":\"a\",\"lines\":[{\"line\":1}]}".toByteArray()
        val none = listOf<ByteArray?>(null, ByteArray(0)) + listOf(
            "{\"save\":\"a\",\"lines\":[]}",
            "{\"lines\" :\n[ \t]}",
            "{\"lines\"\r\n:\r\n[\r\n]}",
        ).map { it.toByteArray() }
        for ((index, empty) in none.withIndex()) {
            save(repository, paused)
            assertArrayEquals(paused, repository.readSuspendedLines(id))
            save(repository, empty)
            assertNull("case $index", repository.readSuspendedLines(id))
        }
        // A file with no list at all is kept, as before.
        val other = "{\"save\":\"a\"}".toByteArray()
        save(repository, other)
        assertArrayEquals(other, repository.readSuspendedLines(id))
    }
}
