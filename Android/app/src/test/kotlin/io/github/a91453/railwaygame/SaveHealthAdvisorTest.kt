package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 1717: a read-only look at the saves' folder, graded as iOS decision 1636 does. */
class SaveHealthAdvisorTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val now = 1_800_000_000_000L

    private fun repo() = SaveSlotRepository(tempDir.root, clock = { now })

    private fun savesDir() = File(tempDir.root, SaveSlotRepository.SAVES_FOLDER)

    private fun sidecar(tag: String) = "{\"format\":1,\"lines\":[{\"line\":1}],\"save\":\"$tag\"}".toByteArray()

    private fun autosave(repo: SaveSlotRepository, tag: String, withSidecar: Boolean = false) =
        repo.saveSlot(
            name = "Autosave", isAutosave = true, bytes = "world:$tag".toByteArray(),
            dayNumber = 1, balanceCents = 0L, lineCount = 1, stationCount = 2, trainCount = 3,
            suspendedLines = if (withSidecar) sidecar(tag) else null,
        )

    private fun manual(repo: SaveSlotRepository, tag: String, withSidecar: Boolean = false) =
        repo.saveSlot(
            name = "Slot $tag", isAutosave = false, bytes = "world:$tag".toByteArray(),
            dayNumber = 1, balanceCents = 0L, lineCount = 1, stationCount = 2, trainCount = 3,
            suspendedLines = if (withSidecar) sidecar(tag) else null,
        )

    private fun inspect(repo: SaveSlotRepository) = SaveHealthAdvisor.inspect(savesDir(), repo.listSlots(), now)

    private fun folderState(): Map<String, Pair<Long, String>> =
        savesDir().listFiles().orEmpty().associate { it.name to (it.lastModified() to it.readBytes().contentToString()) }

    @Test
    fun noSaves_isHealthy() {
        val repo = repo()
        val report = inspect(repo)
        assertEquals(SaveHealthGrade.HEALTHY, report.grade)
        assertEquals(0, report.totalSlots)
        assertEquals(0L, report.totalBytes)
        assertEquals(0, report.damagedCount)
        assertEquals(0, report.orphanTempCount)
        assertFalse(report.hasAutosaveBackup)
        assertTrue(report.issues.isEmpty())
        // A folder that is not there at all.
        val missing = SaveHealthAdvisor.inspect(File(tempDir.root, "nowhere"), emptyList(), now)
        assertEquals(SaveHealthGrade.HEALTHY, missing.grade)
    }

    @Test
    fun soundSaves_areHealthy_withTheirFootprint_andTheEarlierAutosaveKept() {
        val repo = repo()
        autosave(repo, "a", withSidecar = true)
        assertFalse(inspect(repo).hasAutosaveBackup)
        autosave(repo, "b", withSidecar = true)
        manual(repo, "m")

        val report = inspect(repo)
        assertEquals(SaveHealthGrade.HEALTHY, report.grade)
        assertEquals(3, report.totalSlots)
        assertEquals(savesDir().listFiles()!!.sumOf { it.length() }, report.totalBytes)
        assertTrue(report.totalBytes > 0L)
        assertTrue(report.hasAutosaveBackup)
        assertTrue(report.issues.isEmpty())
    }

    @Test
    fun aSaveNotTheOneItsSealNames_isDamaged() {
        val repo = repo()
        autosave(repo, "a")
        autosave(repo, "b")
        val slot = manual(repo, "m")
        File(savesDir(), "${slot.id}.railway.json").writeText("world:X") // Same length, other bytes.

        val report = inspect(repo)
        assertEquals(SaveHealthGrade.ATTENTION, report.grade)
        assertEquals(1, report.damagedCount)
        assertEquals(1, report.count(SaveHealthIssueKind.DAMAGED_SAVE))
        // The repository refuses the same save.
        assertEquals(null, repo.readSlot(slot.id))

        // Emptied.
        File(savesDir(), "${slot.id}.railway.json").writeBytes(ByteArray(0))
        assertEquals(1, inspect(repo).damagedCount)
    }

    @Test
    fun aMissingPausedLinesFile_isNamed_butTheSaveIsSound() {
        val repo = repo()
        val slot = manual(repo, "m", withSidecar = true)
        File(savesDir(), "${slot.id}.suspended.json").delete()

        val report = inspect(repo)
        assertEquals(SaveHealthGrade.ATTENTION, report.grade)
        assertEquals(0, report.damagedCount)
        assertEquals(1, report.count(SaveHealthIssueKind.DAMAGED_PAUSED_LINES))
        assertTrue(repo.readSlot(slot.id)!!.suspendedLinesDamaged)
    }

    @Test
    fun aSaveFromBeforeTheSeal_isSound() {
        val repo = repo()
        val slot = manual(repo, "m")
        File(savesDir(), "${slot.id}.meta").writeText("name=Old\nisAutosave=false\n")
        val report = inspect(repo)
        assertEquals(SaveHealthGrade.HEALTHY, report.grade)
        assertEquals(1, report.totalSlots)
    }

    @Test
    fun aStaleTemporaryFile_isAnInterruptedWrite_aFreshOneIsNot() {
        val repo = repo()
        manual(repo, "m")
        val stale = File(savesDir(), "slot_9.railway.json.tmp").apply { writeBytes(ByteArray(10)) }
        stale.setLastModified(now - SaveHealthAdvisor.STALE_TEMP_MILLIS - 1_000L)
        File(savesDir(), "slot_8.meta.tmp").apply {
            writeBytes(ByteArray(4))
            setLastModified(now - 1_000L)
        }

        val report = inspect(repo)
        assertEquals(1, report.orphanTempCount)
        assertEquals(1, report.count(SaveHealthIssueKind.INTERRUPTED_WRITE))
        assertEquals(SaveHealthGrade.ATTENTION, report.grade)
        assertEquals(savesDir().listFiles()!!.sumOf { it.length() }, report.totalBytes)
    }

    @Test
    fun aDamagedAutosave_needsRecovery_unlessASoundEarlierOneIsKept() {
        val repo = repo()
        autosave(repo, "a")
        manual(repo, "m")
        File(savesDir(), "autosave.railway.json").writeText("world:Z")
        val alone = inspect(repo)
        assertEquals(SaveHealthGrade.RECOVERY_NEEDED, alone.grade)
        assertFalse(alone.hasAutosaveBackup)

        val second = SaveSlotRepository(File(tempDir.root, "second"), clock = { now })
        autosave(second, "a")
        autosave(second, "b")
        manual(second, "m")
        val secondSaves = File(File(tempDir.root, "second"), SaveSlotRepository.SAVES_FOLDER)
        File(secondSaves, "autosave.railway.json").writeText("world:Z")
        val kept = SaveHealthAdvisor.inspect(secondSaves, second.listSlots(), now)
        assertEquals(SaveHealthGrade.ATTENTION, kept.grade)
        assertTrue(kept.hasAutosaveBackup)
        assertEquals(1, kept.damagedCount)
    }

    @Test
    fun everySaveDamaged_needsRecovery() {
        val repo = repo()
        val one = manual(repo, "1")
        val two = manual(repo, "2")
        for (slot in listOf(one, two)) File(savesDir(), "${slot.id}.railway.json").writeText("broken!")
        val report = inspect(repo)
        assertEquals(2, report.damagedCount)
        assertEquals(SaveHealthGrade.RECOVERY_NEEDED, report.grade)
    }

    @Test
    fun anEarlierStartThatDied_needsRecovery_thisStartsOwnMarkDoesNot() {
        val repo = repo()
        val slot = autosave(repo, "a")
        repo.beginColdStart()
        assertTrue(repo.markLoading(LaunchTarget.of(slot)))
        // This start's own mark while it reads: no failure.
        assertFalse(SaveHealthAdvisor.failedLaunchDetected(savesDir()))
        assertEquals(SaveHealthGrade.HEALTHY, inspect(repo).grade)

        // The app died there; the next start finds the mark.
        val next = repo()
        assertEquals(setOf(LaunchTarget.of(slot)), next.beginColdStart())
        assertTrue(next.markLoading(LaunchTarget.BUNDLED_GAME))
        assertTrue(SaveHealthAdvisor.failedLaunchDetected(savesDir()))
        val report = inspect(next)
        assertEquals(SaveHealthGrade.RECOVERY_NEEDED, report.grade)
        assertEquals(1, report.count(SaveHealthIssueKind.FAILED_LAUNCH))

        // Once the game runs steadily the mark goes.
        next.markLaunchStable()
        assertEquals(SaveHealthGrade.HEALTHY, inspect(next).grade)
    }

    @Test
    fun inspecting_changesNoFile() {
        val repo = repo()
        autosave(repo, "a", withSidecar = true)
        autosave(repo, "b", withSidecar = true)
        val slot = manual(repo, "m", withSidecar = true)
        File(savesDir(), "${slot.id}.suspended.json").writeText("other")
        File(savesDir(), "slot_9.railway.json.tmp").apply {
            writeBytes(ByteArray(3))
            setLastModified(now - 10 * SaveHealthAdvisor.STALE_TEMP_MILLIS)
        }
        repo.beginColdStart()
        repo.markLoading(LaunchTarget.of(slot))

        val before = folderState()
        repeat(3) { inspect(repo) }
        assertEquals(before, folderState())
    }
}
