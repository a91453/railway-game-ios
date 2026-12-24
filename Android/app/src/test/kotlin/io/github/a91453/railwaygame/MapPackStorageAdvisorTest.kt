package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.file.Files

/** Decision 1717: the device's free space, the live regions' packs, and a cleanup that touches nothing else. */
class MapPackStorageAdvisorTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private class FakeProbe(private val available: Long, private val total: Long) : StorageSpaceProbe {
        override fun availableBytes() = available
        override fun totalBytes() = total
    }

    private val gib = 1L shl 30
    private val mib = 1L shl 20

    private fun filesDir(): File = tempDir.root

    private fun packRoot(): File = RegionalM3daPackLocator.packRoot(filesDir()).apply { mkdirs() }

    private fun write(dir: File, name: String, bytes: ByteArray): File =
        File(dir, name).apply {
            parentFile?.mkdirs()
            writeBytes(bytes)
        }

    @Test
    fun tiers_followTheThresholds() {
        assertEquals(1L shl 30, StorageSpaceTier.COMFORTABLE_MIN_BYTES)
        assertEquals(250L shl 20, StorageSpaceTier.LOW_MIN_BYTES)
        assertEquals(StorageSpaceTier.COMFORTABLE, StorageSpaceTier.of(64 * gib))
        assertEquals(StorageSpaceTier.COMFORTABLE, StorageSpaceTier.of(gib))
        assertEquals(StorageSpaceTier.LOW, StorageSpaceTier.of(gib - 1))
        assertEquals(StorageSpaceTier.LOW, StorageSpaceTier.of(250 * mib))
        assertEquals(StorageSpaceTier.CRITICAL, StorageSpaceTier.of(250 * mib - 1))
        assertEquals(StorageSpaceTier.CRITICAL, StorageSpaceTier.of(0L))
        assertNull(StorageSpaceTier.of(-1L))
    }

    @Test
    fun inspect_summarisesTheSixLiveRegions_andWhatACleanupWouldFree() {
        val root = packRoot()
        val valid = M3daTestPacks.valid()
        write(root, "kansai_pack.m3da", valid)
        write(root, "kyushu_pack.m3da", valid.copyOf(50))
        write(root, "hongKong_pack.m3da.part", ByteArray(700))
        write(root, "unlisted_pack.m3da.part", ByteArray(30))
        write(root, "notes.txt", ByteArray(99))

        val snapshot = MapPackStorageAdvisor.inspect(root, 3_456_732L, FakeProbe(300 * mib, 64 * gib))
        assertEquals(300 * mib, snapshot.availableBytes)
        assertEquals(64 * gib, snapshot.totalBytes)
        assertEquals(StorageSpaceTier.LOW, snapshot.tier)
        assertEquals(RegionalM3daPack.entries.toList(), snapshot.entries.map { it.pack })
        assertEquals(
            listOf(
                RegionalPackStatus.BUNDLED, RegionalPackStatus.NOT_INSTALLED, RegionalPackStatus.NOT_INSTALLED,
                RegionalPackStatus.INSTALLED,
                RegionalPackStatus.DAMAGED, RegionalPackStatus.PARTIAL, RegionalPackStatus.NOT_INSTALLED,
            ),
            snapshot.entries.map { it.status },
        )
        assertEquals(3_456_732L, snapshot.bundledBytes)
        assertEquals(valid.size.toLong(), snapshot.installedPackBytes)
        // The damaged pack, its region's part and the stray part; never a whole pack or another file.
        assertEquals(3, snapshot.remnantFileCount)
        assertEquals(50L + 700L + 30L, snapshot.reclaimableBytes)
        assertEquals(
            listOf("hongKong_pack.m3da.part", "kyushu_pack.m3da", "unlisted_pack.m3da.part"),
            MapPackStorageAdvisor.remnantFiles(root).map { it.name },
        )
    }

    @Test
    fun inspect_withNoFolder_andAnUnreadableDevice_isEmpty_notAFailure() {
        val snapshot = MapPackStorageAdvisor.inspect(
            File(filesDir(), "nowhere"),
            1_000L,
            FakeProbe(-1L, -1L),
            bundledAssetSize = { null },
        )
        assertNull(snapshot.tier)
        assertEquals(0L, snapshot.bundledBytes)
        assertEquals(0L, snapshot.installedPackBytes)
        assertEquals(0, snapshot.remnantFileCount)
        assertEquals(0L, snapshot.reclaimableBytes)
        assertTrue(snapshot.entries.all { it.status == RegionalPackStatus.NOT_INSTALLED })

        val throwing = object : StorageSpaceProbe {
            override fun availableBytes(): Long = error("no device")
            override fun totalBytes(): Long = error("no device")
        }
        val fromThrowing = MapPackStorageAdvisor.inspect(packRoot(), 1_000L, throwing)
        assertNull(fromThrowing.tier)
        assertEquals(-1L, fromThrowing.availableBytes)
        assertEquals(1_000L, fromThrowing.bundledBytes)
    }

    @Test
    fun cleanupRemnants_removesPartsAndDamagedPacks_only_andLeavesSavesUntouched() {
        val root = packRoot()
        val valid = M3daTestPacks.valid()
        val kansai = write(root, "kansai_pack.m3da", valid)
        val rovaniemi = write(root, "rovaniemi_pack.m3da", valid)
        write(root, "kyushu_pack.m3da", valid.copyOf(valid.size - 3))
        write(root, "taiwanSouth_pack.m3da", ByteArray(12))
        write(root, "hongKong_pack.m3da.part", ByteArray(900))
        write(root, "rovaniemi_pack.m3da.part", ByteArray(20))
        val notes = write(root, "notes.txt", ByteArray(11))
        val nested = write(File(root, "nested"), "inner_pack.m3da.part", ByteArray(5))

        // The saves beside the packs, in the same files folder.
        val saves = File(filesDir(), SaveSlotRepository.SAVES_FOLDER)
        val saveFiles = listOf(
            write(saves, "autosave.railway.json", "{\"world\":1}".toByteArray()),
            write(saves, "autosave.meta", "saveBytes=11".toByteArray()),
            write(saves, "slot_1.railway.json.tmp", ByteArray(40)),
            write(saves, "broken.m3da", ByteArray(3)),
            write(saves, "left.part", ByteArray(3)),
        )
        val savedBytes = saveFiles.associateWith { it.readBytes() }

        val before = MapPackStorageAdvisor.inspect(root, 1L, FakeProbe(2 * gib, 8 * gib))
        assertEquals(4, before.remnantFileCount)
        assertEquals((valid.size - 3).toLong() + 12L + 900L + 20L, before.reclaimableBytes)

        val result = MapPackStorageAdvisor.cleanupRemnants(root)
        assertFalse(result.refused)
        assertEquals(4, result.deletedCount)
        assertEquals(0, result.failedCount)
        assertEquals(before.reclaimableBytes, result.freedBytes)

        assertEquals(
            listOf("kansai_pack.m3da", "nested", "notes.txt", "rovaniemi_pack.m3da"),
            root.listFiles()!!.map { it.name }.sorted(),
        )
        assertArrayEquals(valid, kansai.readBytes())
        assertArrayEquals(valid, rovaniemi.readBytes())
        assertEquals(11L, notes.length())
        assertTrue("a sub-folder's file was removed", nested.isFile)
        for ((file, bytes) in savedBytes) {
            assertTrue("${file.name} was removed", file.isFile)
            assertArrayEquals("${file.name} changed", bytes, file.readBytes())
        }

        val after = MapPackStorageAdvisor.inspect(root, 1L, FakeProbe(2 * gib, 8 * gib))
        assertEquals(0, after.remnantFileCount)
        assertEquals(0L, after.reclaimableBytes)
        val status = after.entries.associate { it.pack to it.status }
        assertEquals(RegionalPackStatus.INSTALLED, status[RegionalM3daPack.KANSAI])
        assertEquals(RegionalPackStatus.INSTALLED, status[RegionalM3daPack.ROVANIEMI])
        assertEquals(RegionalPackStatus.NOT_INSTALLED, status[RegionalM3daPack.KYUSHU])
        assertEquals(RegionalPackStatus.NOT_INSTALLED, status[RegionalM3daPack.HONG_KONG])

        // Nothing left: a second cleanup removes nothing.
        assertEquals(CleanupResult(0, 0L, 0), MapPackStorageAdvisor.cleanupRemnants(root))
    }

    @Test
    fun cleanupRemnants_refusesTheSavesFolder_andAnythingInsideIt() {
        val saves = File(filesDir(), SaveSlotRepository.SAVES_FOLDER)
        val part = write(saves, "x.part", ByteArray(8))
        val damaged = write(saves, "y.m3da", ByteArray(8))
        val inner = write(File(saves, "deeper"), "z.part", ByteArray(8))

        for (dir in listOf(saves, File(saves, "deeper"), File(saves, "deeper/../deeper"))) {
            val result = MapPackStorageAdvisor.cleanupRemnants(dir)
            assertTrue("$dir was not refused", result.refused)
            assertEquals(0, result.deletedCount)
            assertTrue(MapPackStorageAdvisor.remnantFiles(dir).isEmpty())
        }
        assertTrue(part.isFile && damaged.isFile && inner.isFile)
    }

    @Test
    fun cleanupRemnants_neverFollowsALinkOutOfThePackFolder() {
        val root = packRoot()
        val outside = write(filesDir(), "outside.part", ByteArray(16))
        val link = File(root, "linked_pack.m3da.part")
        Files.createSymbolicLink(link.toPath(), outside.toPath())

        assertTrue(MapPackStorageAdvisor.remnantFiles(root).isEmpty())
        val result = MapPackStorageAdvisor.cleanupRemnants(root)
        assertEquals(0, result.deletedCount)
        assertTrue(outside.isFile)
        assertEquals(16L, outside.length())
        assertTrue(Files.isSymbolicLink(link.toPath()))
        // A folder that is not there.
        assertEquals(CleanupResult(0, 0L, 0), MapPackStorageAdvisor.cleanupRemnants(File(filesDir(), "nowhere")))
    }

    @Test
    fun sizes_areWrittenInDecimalUnits() {
        assertEquals("0 MB", formatStorageBytes(0L))
        assertEquals("0 MB", formatStorageBytes(-5L))
        assertEquals("<1 MB", formatStorageBytes(999_999L))
        assertEquals("1 MB", formatStorageBytes(1_000_000L))
        assertEquals("3 MB", formatStorageBytes(3_456_732L))
        assertEquals("35 MB", formatStorageBytes(35_333_112L))
        assertEquals("1.00 GB", formatStorageBytes(1_000_000_000L))
        assertEquals("64.00 GB", formatStorageBytes(64_000_000_000L))
    }
}
