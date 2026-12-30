package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 1745: the five launch maps' 2D base maps and 3D packs in one storage report. */
class CombinedMapPackStorageTest {
    @get:Rule
    val temp = TemporaryFolder()

    private class FakeProbe(private val available: Long, private val total: Long = 64L shl 30) : StorageSpaceProbe {
        override fun availableBytes() = available
        override fun totalBytes() = total
    }

    private val gib = 1L shl 30
    private val mib = 1L shl 20

    private fun filesDir(): File = temp.root
    private fun sceneRoot(): File = RegionalM3daPackLocator.packRoot(filesDir()).apply { mkdirs() }
    private fun basemapRoot(): File = RegionalBasemapPackLocator.packRoot(filesDir()).apply { mkdirs() }

    private fun pmtiles(file: File, size: Int = 127, version: Int = 3, magic: String = "PMTiles"): File {
        file.parentFile?.mkdirs()
        val bytes = ByteArray(size)
        val head = magic.toByteArray(Charsets.US_ASCII)
        head.copyInto(bytes, 0, 0, minOf(head.size, size))
        if (size > head.size) bytes[head.size] = version.toByte()
        file.writeBytes(bytes)
        return file
    }

    private fun write(file: File, bytes: ByteArray): File = file.apply {
        parentFile?.mkdirs()
        writeBytes(bytes)
    }

    private fun bundled(path: String): Long? = when (path) {
        "scene3d/taipei_pack.m3da" -> 3_000L
        RegionalBasemapStorage.BUNDLED_BASEMAP_ASSET -> 50_000L
        RegionalBasemapStorage.BUNDLED_TERRAIN_ASSET -> 7_000L
        else -> null
    }

    @Test
    fun theFiveLaunchMaps_only_inOrder_withTheirPacks() {
        assertEquals(
            listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi"),
            LaunchStorageRegion.entries.map { it.regionId },
        )
        assertEquals(RegionalM3daPack.entries.toSet(), LaunchStorageRegion.entries.flatMap { it.scenePacks }.toSet())
        assertEquals(RegionalBasemapMap.entries.toSet(), LaunchStorageRegion.entries.map { it.basemap }.toSet())
        for (region in LaunchStorageRegion.entries) {
            assertEquals(region.basemap, RegionalBasemapMap.of(region.regionId))
            assertEquals(region, LaunchStorageRegion.of(region.regionId))
        }
        val names = LaunchStorageRegion.entries.map { it.regionId } +
            RegionalM3daPack.entries.map { it.padPackName } +
            RegionalBasemapMap.entries.flatMap { listOfNotNull(it.main) + it.parts }.map { it.padPackName }
        // Every pack name belongs to one of the five launch maps.
        val launchKeys = listOf("taiwan", "taipei", "hong", "fukuoka", "kyushu", "kansai", "rovaniemi")
        for (name in names) assertTrue(name, launchKeys.any { name.lowercase().contains(it) })
        assertEquals("scene3d_hong_kong", RegionalM3daPack.HONG_KONG.padPackName)
        assertEquals("scene3d_taipei_north", RegionalM3daPack.TAIPEI_NORTH.padPackName)
        assertEquals("scene3d_taiwan_south", RegionalM3daPack.TAIWAN_SOUTH.padPackName)
        for (pack in RegionalM3daPack.entries) assertTrue(pack.padPackName.matches(Regex("[a-z0-9_]+")))
    }

    /** Decision 1983: northern Taiwan's download is Taiwan's, counted and removed apart from the bundled pack. */
    @Test
    fun northernTaiwansDownload_isInTaiwansRow_andOnlyItIsRemoved() {
        val scene = sceneRoot()
        val file = write(File(scene, "taipeiNorth_pack.m3da"), M3daTestPacks.valid())
        val report = MapPackStorageAdvisor.inspectCombined(scene, basemapRoot(), FakeProbe(2 * gib), bundledAssetSize = ::bundled)
        val taiwan = report.rows.single { it.region == LaunchStorageRegion.TAIWAN }
        assertEquals(RegionalPackStatus.BUNDLED, taiwan.sceneStatus)
        assertEquals(3_000L + file.length(), taiwan.sceneBytes)
        val plan = MapPackStorageAdvisor.planCombinedCleanup(scene, basemapRoot(), removeRegions = setOf(LaunchStorageRegion.TAIWAN))
        assertEquals(listOf(file.canonicalFile), plan.localFilesToDelete.map { it.canonicalFile })
        assertEquals(emptyList<String>(), plan.padPacksToRemove)
    }

    @Test
    fun basemap_statusesAndExactBytes_forEveryMap() {
        val root = basemapRoot()
        // Hong Kong: whole basemap and terrain.
        pmtiles(File(root, "hongkong/basemap.pmtiles"), size = 1_000)
        pmtiles(File(root, "hongkong/terrain.pmtiles"), size = 400)
        // Kyushu: main plus two prefecture parts, one part unfinished, one corrupt.
        pmtiles(File(root, "fukuoka/basemap.pmtiles"), size = 2_000)
        pmtiles(File(root, "fukuoka-kumamoto/basemap.pmtiles"), size = 300)
        pmtiles(File(root, "fukuoka-saga/basemap.pmtiles"), size = 200)
        write(File(root, "fukuoka-oita/basemap.pmtiles.part"), ByteArray(55))
        pmtiles(File(root, "fukuoka-nagasaki/basemap.pmtiles"), size = 90, magic = "PMTilez")
        // Kansai: only a prefecture part, the main still downloading.
        pmtiles(File(root, "kansai-kyoto/basemap.pmtiles"), size = 500)
        write(File(root, "kansai/basemap.pmtiles.part"), ByteArray(77))
        // Rovaniemi: a truncated base map.
        pmtiles(File(root, "rovaniemi/basemap.pmtiles"), size = 100)

        val byMap = RegionalBasemapStorage.inspect(root, bundledAssetSize = ::bundled).associateBy { it.map }
        assertEquals(RegionalBasemapMap.entries.toList(), RegionalBasemapStorage.inspect(root).map { it.map })

        byMap.getValue(RegionalBasemapMap.TAIWAN).let {
            assertEquals(RegionalPackStatus.BUNDLED, it.status)
            assertEquals(57_000L, it.bytes)
            assertEquals(0L, it.remnantBytes)
            assertFalse(it.isExternallyManaged)
        }
        byMap.getValue(RegionalBasemapMap.HONG_KONG).let {
            assertEquals(RegionalPackStatus.INSTALLED, it.status)
            assertEquals(1_400L, it.bytes)
            assertEquals(0L, it.remnantBytes)
            assertEquals(2, it.localInstalledFiles.size)
        }
        byMap.getValue(RegionalBasemapMap.KYUSHU).let {
            assertEquals(RegionalPackStatus.INSTALLED, it.status)
            assertEquals(2_000L + 300L + 200L, it.bytes)
            assertEquals(55L + 90L, it.remnantBytes)
            assertEquals(listOf("fukuoka-nagasaki/basemap.pmtiles", "fukuoka-oita/basemap.pmtiles.part"), it.remnantFiles.map { f -> requireNotNull(f.parentFile).name + "/" + f.name })
            assertEquals(8, it.folders.size)
        }
        byMap.getValue(RegionalBasemapMap.KANSAI).let {
            assertEquals(RegionalPackStatus.PARTIAL, it.status)
            assertEquals(500L, it.bytes)
            assertEquals(77L, it.remnantBytes)
            assertEquals(6, it.folders.size)
        }
        byMap.getValue(RegionalBasemapMap.ROVANIEMI).let {
            assertEquals(RegionalPackStatus.DAMAGED, it.status)
            assertEquals(0L, it.bytes)
            assertEquals(100L, it.remnantBytes)
        }
        // A map with nothing on the disk.
        val empty = RegionalBasemapStorage.inspect(RegionalBasemapMap.HONG_KONG, temp.newFolder())
        assertEquals(RegionalPackStatus.NOT_INSTALLED, empty.status)
        assertEquals(0L, empty.bytes)
        // No root at all never throws.
        assertEquals(RegionalPackStatus.NOT_INSTALLED, RegionalBasemapStorage.inspect(RegionalBasemapMap.KANSAI, null).status)
        assertEquals(
            RegionalPackStatus.NOT_INSTALLED,
            RegionalBasemapStorage.inspect(RegionalBasemapMap.KANSAI, File(temp.root, "missing")).status,
        )
    }

    @Test
    fun basemap_inspection_changesNoFile() {
        val root = basemapRoot()
        val part = write(File(root, "kansai/basemap.pmtiles.part"), ByteArray(10))
        val bad = pmtiles(File(root, "hongkong/basemap.pmtiles"), version = 2)
        val before = root.walkTopDown().map { it.path to it.length() }.toList()
        RegionalBasemapStorage.inspect(root)
        MapPackStorageAdvisor.inspectCombined(sceneRoot(), root, FakeProbe(gib))
        MapPackStorageAdvisor.planCombinedCleanup(sceneRoot(), root, removeRegions = LaunchStorageRegion.entries.toSet())
        assertEquals(before, root.walkTopDown().map { it.path to it.length() }.toList())
        assertTrue(part.isFile && bad.isFile)
    }

    @Test
    fun externalPadRoot_countsAsInstalled_isNeverALocalRemnant_andGoesToPlay() {
        val root = basemapRoot()
        val padHk = temp.newFolder("pad-hk")
        pmtiles(File(padHk, "hongkong/basemap.pmtiles"), size = 4_000)
        pmtiles(File(padHk, "hongkong/terrain.pmtiles"), size = 600)
        // A damaged file in a Play root: never a local remnant, Play removes the pack.
        val padKyoto = temp.newFolder("pad-kyoto")
        val damagedExternal = pmtiles(File(padKyoto, "basemap.pmtiles"), size = 50)
        // A local copy shadowed by the external one is not counted twice.
        pmtiles(File(root, "hongkong/basemap.pmtiles"), size = 999)
        pmtiles(File(root, "kansai/basemap.pmtiles"), size = 1_000)
        val externals = mapOf("mappack_hongkong" to padHk, "mappack_kansai_kyoto" to padKyoto)

        val hk = RegionalBasemapStorage.inspect(RegionalBasemapMap.HONG_KONG, root, externals)
        assertEquals(RegionalPackStatus.INSTALLED, hk.status)
        assertEquals(4_600L, hk.bytes)
        assertTrue(hk.isExternallyManaged)
        assertEquals(listOf("mappack_hongkong"), hk.externalPackNames)
        assertEquals(emptyList<File>(), hk.localInstalledFiles)
        assertEquals(0L, hk.remnantBytes)

        val kansai = RegionalBasemapStorage.inspect(RegionalBasemapMap.KANSAI, root, externals)
        assertEquals(RegionalPackStatus.INSTALLED, kansai.status)
        assertEquals(0L, kansai.remnantBytes)
        assertEquals(listOf("mappack_kansai_kyoto"), kansai.damagedExternalPackNames)
        assertFalse(kansai.isExternallyManaged)

        val plan = MapPackStorageAdvisor.planCombinedCleanup(
            sceneRoot(), root, basemapExternalRoots = externals,
            removeRegions = setOf(LaunchStorageRegion.HONG_KONG, LaunchStorageRegion.KANSAI),
        )
        // Decision 2250: by the names Play knows, a region's one pack, and not a folder's.
        assertEquals(listOf("pack_kansai", "pack_hongkong"), plan.padPacksToRemove)
        assertEquals(listOf(File(root, "kansai/basemap.pmtiles").canonicalFile), plan.localFilesToDelete.map { it.canonicalFile })
        for (file in plan.localFilesToDelete) {
            assertFalse(file.canonicalPath.startsWith(padHk.canonicalPath))
            assertFalse(file.canonicalPath.startsWith(padKyoto.canonicalPath))
        }

        // The cleanup deletes nothing in a Play root.
        val result = MapPackStorageAdvisor.cleanupBasemapRemnants(root, externals)
        assertEquals(0, result.deletedCount)
        assertTrue(damagedExternal.isFile)
        assertTrue(File(padHk, "hongkong/basemap.pmtiles").isFile)
    }

    @Test
    fun externalScenePack_isInstalled_externallyManaged_andRemovedThroughPlay() {
        val padScene = temp.newFolder("pad-scene")
        write(File(padScene, "rovaniemi_pack.m3da"), M3daTestPacks.valid())
        val report = MapPackStorageAdvisor.inspectCombined(
            sceneRoot(), basemapRoot(), FakeProbe(2 * gib),
            sceneExternalRoots = mapOf(RegionalM3daPack.ROVANIEMI to padScene),
        )
        val row = report.rows.single { it.region == LaunchStorageRegion.ROVANIEMI }
        assertEquals(RegionalPackStatus.INSTALLED, row.sceneStatus)
        assertEquals(M3daTestPacks.valid().size.toLong(), row.sceneBytes)
        assertTrue(row.isExternallyManaged)
        assertEquals(listOf("pack_rovaniemi"), row.externalPackNames)
        val plan = MapPackStorageAdvisor.planCombinedCleanup(
            sceneRoot(), basemapRoot(),
            sceneExternalRoots = mapOf(RegionalM3daPack.ROVANIEMI to padScene),
            removeRegions = setOf(LaunchStorageRegion.ROVANIEMI),
        )
        assertEquals(listOf("pack_rovaniemi"), plan.padPacksToRemove)
        assertEquals(emptyList<File>(), plan.localFilesToDelete)
    }

    @Test
    fun combined_sums2DAnd3D_perMapAndInTotal_withTheRemnantCleanupPlan() {
        val scene = sceneRoot()
        val basemap = basemapRoot()
        val valid = M3daTestPacks.valid()
        write(File(scene, "kansai_pack.m3da"), valid)
        write(File(scene, "kyushu_pack.m3da"), valid.copyOf(40))
        write(File(scene, "hongKong_pack.m3da.part"), ByteArray(300))
        pmtiles(File(basemap, "kansai/basemap.pmtiles"), size = 1_000)
        pmtiles(File(basemap, "kansai/terrain.pmtiles"), size = 200)
        pmtiles(File(basemap, "kansai-nara/basemap.pmtiles"), size = 150)
        pmtiles(File(basemap, "fukuoka/basemap.pmtiles"), size = 800)
        write(File(basemap, "hongkong/basemap.pmtiles.part"), ByteArray(60))
        write(File(basemap, "stray.pmtiles.part"), ByteArray(5))
        write(File(basemap, "notes.txt"), ByteArray(99))

        val report = MapPackStorageAdvisor.inspectCombined(
            scene, basemap, FakeProbe(500 * mib, 32 * gib), bundledAssetSize = ::bundled,
        )
        assertEquals(LaunchStorageRegion.entries.toList(), report.rows.map { it.region })
        assertEquals(500 * mib, report.freeBytes)
        assertEquals(32 * gib, report.totalDeviceBytes)
        assertEquals(StorageSpaceTier.LOW, report.tier)
        val rows = report.rows.associateBy { it.region }

        rows.getValue(LaunchStorageRegion.TAIWAN).let {
            assertEquals(RegionalPackStatus.BUNDLED, it.basemapStatus)
            assertEquals(RegionalPackStatus.BUNDLED, it.sceneStatus)
            assertEquals(57_000L, it.basemapBytes)
            assertEquals(3_000L, it.sceneBytes)
            assertEquals(60_000L, it.totalBytes)
            assertFalse(it.isExternallyManaged)
        }
        rows.getValue(LaunchStorageRegion.KANSAI).let {
            assertEquals(RegionalPackStatus.INSTALLED, it.basemapStatus)
            assertEquals(RegionalPackStatus.INSTALLED, it.sceneStatus)
            assertEquals(1_350L, it.basemapBytes)
            assertEquals(valid.size.toLong(), it.sceneBytes)
            assertEquals(1_350L + valid.size, it.totalBytes)
        }
        rows.getValue(LaunchStorageRegion.FUKUOKA).let {
            assertEquals(RegionalPackStatus.INSTALLED, it.basemapStatus)
            assertEquals(RegionalPackStatus.DAMAGED, it.sceneStatus)
            assertEquals(800L, it.totalBytes)
            assertEquals(40L, it.remnantBytes)
        }
        rows.getValue(LaunchStorageRegion.HONG_KONG).let {
            assertEquals(RegionalPackStatus.PARTIAL, it.basemapStatus)
            assertEquals(RegionalPackStatus.PARTIAL, it.sceneStatus)
            assertEquals(0L, it.totalBytes)
            assertEquals(360L, it.remnantBytes)
        }
        rows.getValue(LaunchStorageRegion.ROVANIEMI).let {
            assertEquals(RegionalPackStatus.NOT_INSTALLED, it.basemapStatus)
            assertEquals(RegionalPackStatus.NOT_INSTALLED, it.sceneStatus)
            assertEquals(0L, it.totalBytes)
        }
        assertEquals(60_000L + 1_350L + valid.size + 800L, report.totalInstalledBytes)
        assertEquals(40L + 300L + 60L + 5L, report.totalRemnantBytes)
        assertEquals(report.totalRemnantBytes, report.cleanup.localBytes)
        assertEquals(
            setOf("kyushu_pack.m3da", "hongKong_pack.m3da.part", "basemap.pmtiles.part", "stray.pmtiles.part"),
            report.cleanup.localFilesToDelete.map { it.name }.toSet(),
        )
        assertEquals(emptyList<String>(), report.cleanup.padPacksToRemove)

        // Removing maps lists their own whole files; Taiwan's built-in maps never.
        val removal = MapPackStorageAdvisor.planCombinedCleanup(
            scene, basemap, removeRegions = setOf(LaunchStorageRegion.TAIWAN, LaunchStorageRegion.KANSAI),
        )
        val names = removal.localFilesToDelete.map { requireNotNull(it.parentFile).name + "/" + it.name }
        assertTrue(names.containsAll(listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles", "kansai-nara/basemap.pmtiles", "scene3d/kansai_pack.m3da")))
        assertFalse(names.any { it.contains("taipei") || it.contains("taiwan") })
        assertEquals(emptyList<String>(), removal.padPacksToRemove)

        // The two cleanups free exactly the remnants and keep every whole file and every other file.
        val freed = MapPackStorageAdvisor.cleanupRemnants(scene).freedBytes +
            MapPackStorageAdvisor.cleanupBasemapRemnants(basemap).freedBytes
        assertEquals(report.totalRemnantBytes, freed)
        assertTrue(File(basemap, "notes.txt").isFile)
        assertTrue(File(basemap, "kansai/basemap.pmtiles").isFile)
        assertTrue(File(scene, "kansai_pack.m3da").isFile)
        val after = MapPackStorageAdvisor.inspectCombined(scene, basemap, FakeProbe(500 * mib), bundledAssetSize = ::bundled)
        assertEquals(0L, after.totalRemnantBytes)
        assertEquals(report.totalInstalledBytes, after.totalInstalledBytes)
    }

    @Test
    fun pressureTiers_followThe1GiBAnd250MiBThresholds() {
        fun tier(free: Long) = MapPackStorageAdvisor.inspectCombined(sceneRoot(), basemapRoot(), FakeProbe(free)).tier
        assertEquals(StorageSpaceTier.COMFORTABLE, tier(gib))
        assertEquals(StorageSpaceTier.LOW, tier(gib - 1))
        assertEquals(StorageSpaceTier.LOW, tier(250 * mib))
        assertEquals(StorageSpaceTier.CRITICAL, tier(250 * mib - 1))
        assertEquals(null, tier(-1L))
        val throwing = object : StorageSpaceProbe {
            override fun availableBytes(): Long = throw IllegalStateException()
            override fun totalBytes(): Long = throw IllegalStateException()
        }
        assertEquals(null, MapPackStorageAdvisor.inspectCombined(sceneRoot(), basemapRoot(), throwing).tier)
    }

    @Test
    fun basemapCleanup_refusesASavesFolder_andSkipsLinks() {
        val saves = File(temp.root, "${SaveSlotRepository.SAVES_FOLDER}/mappacks").apply { mkdirs() }
        write(File(saves, "hongkong/basemap.pmtiles.part"), ByteArray(10))
        assertTrue(MapPackStorageAdvisor.cleanupBasemapRemnants(saves).refused)
        assertTrue(File(saves, "hongkong/basemap.pmtiles.part").isFile)

        val root = basemapRoot()
        val outside = write(File(temp.root, "outside.pmtiles.part"), ByteArray(10))
        java.nio.file.Files.createSymbolicLink(File(root, "link.pmtiles.part").toPath(), outside.toPath())
        assertEquals(emptyList<File>(), RegionalBasemapStorage.strayRemnantFiles(root))
        MapPackStorageAdvisor.cleanupBasemapRemnants(root)
        assertTrue(outside.isFile)
    }

    @Test
    fun combinedStatus_ranksBuiltInThenInstalledThenDamagedThenPartial() {
        assertEquals(RegionalPackStatus.BUNDLED, combinedStatus(listOf(RegionalPackStatus.NOT_INSTALLED, RegionalPackStatus.BUNDLED)))
        assertEquals(RegionalPackStatus.INSTALLED, combinedStatus(listOf(RegionalPackStatus.PARTIAL, RegionalPackStatus.INSTALLED)))
        assertEquals(RegionalPackStatus.DAMAGED, combinedStatus(listOf(RegionalPackStatus.PARTIAL, RegionalPackStatus.DAMAGED)))
        assertEquals(RegionalPackStatus.PARTIAL, combinedStatus(listOf(RegionalPackStatus.PARTIAL)))
        assertEquals(RegionalPackStatus.NOT_INSTALLED, combinedStatus(emptyList()))
    }
}
