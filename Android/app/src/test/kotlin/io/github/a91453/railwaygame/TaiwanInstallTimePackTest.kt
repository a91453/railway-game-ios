package io.github.a91453.railwaygame

import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2287: Taiwan's 3D landmarks come with the game in an install-time
 * asset pack, which has no folder: they are read among the game's own assets,
 * drawn in both halves of Taiwan, and never handed to Play to be removed.
 */
class TaiwanInstallTimePackTest {
    @get:Rule
    val temp = TemporaryFolder()

    /** The assets of a copy of the game, by path; what was asked for is kept. */
    private class FakeAssets(val files: MutableMap<String, ByteArray> = HashMap()) : InstalledSceneAssets {
        val asked = CopyOnWriteArrayList<String>()

        override fun open(path: String): ByteBuffer? {
            asked += path
            return files[path]?.let { ByteBuffer.wrap(it) }
        }
    }

    private val north = listOf("tw-station-hsr-taoyuan", "tw-station-a18-taoyuan-hsr", "grandHotel")
    private val south = listOf("tw-station-hsr-taichung", "tw-station-hsr-zuoying", "tw-landmark-changhua-roundhouse")

    private fun anchors(names: List<String>, latitude: Double, longitude: Double) =
        names.joinToString(",", "[", "]") { """{"baseHeight":0,"latitude":$latitude,"longitude":$longitude,"name":"$it"}""" }.toByteArray()

    private fun pack(names: List<String>, vararg trains: String) =
        M3daTestPacks.encode((names + trains).map { M3daTestPacks.Mesh(it, 4, 6) })

    private fun installed() = FakeAssets(
        hashMapOf(
            "scene3d/taipeiNorth_pack.m3da" to pack(north, "set-emu900Far-head"),
            "scene3d/taipeiNorth_anchors.json" to anchors(north, 25.013, 121.215),
            "scene3d/taiwanSouth_pack.m3da" to pack(south, "set-kaohsiungFar-head", "set-kaohsiungFar-car"),
            "scene3d/taiwanSouth_anchors.json" to anchors(south, 22.687, 120.307),
        ),
    )

    private fun taiwan(latitudeE7: Long, longitudeE7: Long) =
        WorldRegionInfo("taiwan", true, true, 17_415_075, 26_505_660, latitudeE7, longitudeE7, 0, 0)

    private val taipei = taiwan(250_478_000, 1_215_170_000)
    private val kaohsiung = taiwan(226_394_462, 1_203_025_654)

    private fun root() = RegionalM3daPackLocator.packRoot(temp.root).apply { mkdirs() }

    @Test
    fun oneInstallTimePack_holdsBothHalvesOfTaiwan_andIsNoOnDemandPack() {
        val pack = PlayInstallTimeAssetPack.entries.single()
        assertEquals("pack_taiwan_3d", pack.packName)
        assertEquals(listOf(RegionalM3daPack.TAIPEI_NORTH, RegionalM3daPack.TAIWAN_SOUTH), pack.m3daPacks)
        assertEquals(
            listOf("scene3d/taipeiNorth_pack.m3da", "scene3d/taiwanSouth_pack.m3da"),
            pack.m3daPacks.map { it.installTimeAssetPath },
        )
        // Every 3D pack comes one way and one way only: in the APK, with it, or on demand.
        for (each in RegionalM3daPack.entries) {
            val ways = listOf(each.isBundledInApk, each.installTimeAssetPath != null, PlayRegionalAssetPack.ofM3daPack(each) != null)
            assertEquals("$each", 1, ways.count { it })
        }
        assertNull(PlayRegionalAssetPack.ofPackName(pack.packName))
    }

    @Test
    fun bothHalvesOfTaiwan_areReadAmongTheGamesAssets_withNoDownload() {
        val assets = installed()
        for ((region, names) in listOf(taipei to north, kaohsiung to south)) {
            // Neither a folder of downloads nor Play answers anything.
            val pack = loadRegionalLandmarks(region, null, memoryDegraded = false, installed = assets)!!
            assertEquals(names, pack.anchors.map { it.name })
            assertEquals(names.toSet(), pack.loadMeshes(names.toSet()).keys)
            assertTrue(pack.meshTriangles.keys.containsAll(names))
        }
        // Southern Taiwan's own trains too; northern Taiwan keeps the bundled ones.
        val trains = RegionalM3daRuntimeResolver.loadTrainMeshes(RegionalM3daRuntimeResolver.sourceFor(kaohsiung, null, assets))!!
        assertEquals(RegionalM3daPack.TAIWAN_SOUTH, trains.pack)
        assertEquals("set-kaohsiungFar-head", trains.byVariant.getValue(TrainModelVariant.COMMUTER).first.name)
        assertTrue(RegionalM3daRuntimeResolver.sourceFor(taipei, null, assets) is RegionalPackSource.Bundled)
        // The opening festival's photo counts the landmarks the map draws.
        assertTrue(openingLandmarksOf(taipei, null, assets).size > openingLandmarksOf(taipei, null).size)
    }

    @Test
    fun theLandmarksStandOnTheLandOfTheirStation() {
        val pack = loadRegionalLandmarks(kaohsiung, null, memoryDegraded = false, installed = installed())!!
        val frame = SceneGeoFrame.of(kaohsiung, emptyList())!!
        val spots = selectRegionalLandmarksForRender(
            pack.anchors, pack.meshTriangles, frame, frame.sceneX(120.307), frame.sceneZ(22.687), guard = null,
        )
        assertEquals(south.toSet(), spots.mapTo(HashSet()) { it.anchor.name })
    }

    @Test
    fun whatCameWithTheGame_isReadBeforeAnOldFile_andAnOldFileWhenItIsNotWhole() {
        val assets = installed()
        val file = File(root(), "taiwanSouth_pack.m3da").apply { writeBytes(pack(listOf("old"))) }
        val source = RegionalM3daRuntimeResolver.sourceFor(kaohsiung, root(), assets)
        assertEquals(RegionalPackSource.InstalledWithGame(RegionalM3daPack.TAIWAN_SOUTH, "scene3d/taiwanSouth_pack.m3da", assets), source)

        val onDisk = RegionalPackSource.OnDisk(RegionalM3daPack.TAIWAN_SOUTH, file)
        for (broken in listOf(ByteArray(3), pack(south).copyOf(60), M3daTestPacks.encode(emptyList()))) {
            assets.files["scene3d/taiwanSouth_pack.m3da"] = broken
            assertEquals(onDisk, RegionalM3daRuntimeResolver.sourceFor(kaohsiung, root(), assets))
        }
        // A copy of the game without the pack, as a developer's own build is.
        assertEquals(onDisk, RegionalM3daRuntimeResolver.sourceFor(kaohsiung, root(), FakeAssets()))
        assertTrue(file.delete())
        assertEquals(
            RegionalPackSource.Unavailable(RegionalM3daPack.TAIWAN_SOUTH),
            RegionalM3daRuntimeResolver.sourceFor(kaohsiung, root(), FakeAssets()),
        )
        assertNull(loadRegionalLandmarks(taipei, root(), memoryDegraded = false, installed = FakeAssets()))
    }

    @Test
    fun withoutItsAnchors_orWithAFileTooLongToBeThem_noLandmarkIsListed() {
        val assets = installed()
        assets.files["scene3d/taiwanSouth_anchors.json"] = ByteArray(MAX_ANCHORS_FILE_BYTES.toInt() + 1) { ' '.code.toByte() }
        assertNull(loadRegionalLandmarks(kaohsiung, null, memoryDegraded = false, installed = assets))
        assets.files.remove("scene3d/taiwanSouth_anchors.json")
        assertNull(loadRegionalLandmarks(kaohsiung, null, memoryDegraded = false, installed = assets))
    }

    @Test
    fun anotherMapsPack_isNeverLookedForAmongTheAssets() {
        val assets = installed()
        for (pack in PlayRegionalAssetPack.entries.map { it.m3daPack }) {
            assertEquals(RegionalPackSource.Unavailable(pack), RegionalM3daRuntimeResolver.sourceFor(pack, root(), assets))
        }
        assertEquals(emptyList<String>(), assets.asked.toList())
        // Nor northern Taiwan's while memory is short.
        assertNull(loadRegionalLandmarks(taipei, root(), memoryDegraded = true, installed = assets))
        assertEquals(emptyList<String>(), assets.asked.toList())
    }

    @Test
    fun theStorageTab_countsThemAsBuiltIn_andNoCleanupHandsThemToPlay() {
        val sizes = mapOf(
            Scene3DAsset.TAIPEI_PACK_PATH to 1_000L,
            "scene3d/taipeiNorth_pack.m3da" to 20_000L,
            "scene3d/taiwanSouth_pack.m3da" to 300_000L,
        )
        val inspected = RegionalM3daPackLocator.inspect(root()) { sizes[it] }.associateBy { it.pack }
        for (pack in LaunchStorageRegion.TAIWAN.scenePacks) assertEquals("$pack", RegionalPackStatus.BUNDLED, inspected.getValue(pack).status)
        assertEquals(321_000L, LaunchStorageRegion.TAIWAN.scenePacks.sumOf { inspected.getValue(it).bytes })

        // Even with a folder given for them, which Play never does, they are not named for removal.
        val folder = temp.newFolder("pad")
        for (pack in PlayInstallTimeAssetPack.TAIWAN_3D.m3daPacks) File(folder, pack.fileName).writeBytes(pack(south))
        val everything = MapPackStorageAdvisor.planCombinedCleanup(
            root(),
            RegionalBasemapPackLocator.packRoot(temp.root),
            sceneExternalRoots = PlayInstallTimeAssetPack.TAIWAN_3D.m3daPacks.associateWith { folder },
            removeRegions = LaunchStorageRegion.entries.toSet(),
        )
        assertEquals(emptyList<String>(), everything.padPacksToRemove)
        assertEquals(emptyList<File>(), everything.localFilesToDelete)
        for (name in listOf("pack_taiwan_3d", "scene3d_taipei_north", "scene3d_taiwan_south")) {
            assertTrue(name, PlayInstallTimeAssetPack.holds(name))
            assertNull(name, PlayRegionalAssetPack.ofStoredName(name))
        }
        for (pack in PlayRegionalAssetPack.entries) {
            assertFalse(PlayInstallTimeAssetPack.holds(pack.packName) || PlayInstallTimeAssetPack.holds(pack.m3daPack.padPackName))
        }
    }

    /** What only a device can run, held by its source. */
    @Test
    fun theMapAndTheFestival_readTheGamesOwnAssets_whichAreMappedWhereTheyLie() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("val installedScenes = remember(context) { AndroidInstalledSceneAssets(context.applicationContext.assets) }"))
        assertTrue(map.contains("RegionalM3daRuntimeResolver.sourceFor(pack, regionalPackRoot, installedScenes, latestRegionalExternalRootFor)"))
        assertTrue(StringsAndWiringTestSources.source("OpeningFestival.kt").contains("openingLandmarksOf(region, regionalPackRoot, AndroidInstalledSceneAssets(assets))"))
        val reader = StringsAndWiringTestSources.source("InstalledSceneAssets.kt")
        assertTrue(reader.contains("map(FileChannel.MapMode.READ_ONLY, asset.startOffset, asset.length)"))
        // Only a stored asset has a place to be mapped at.
        assertTrue(StringsAndWiringTestSources.repositoryFile("Android/app/build.gradle.kts").readText().contains("noCompress += \"m3da\""))
        // Play Core is asked about the on-demand packs alone.
        assertFalse(StringsAndWiringTestSources.source("AndroidPlayAssetPackDeliverySource.kt").contains("PlayInstallTimeAssetPack"))
        assertNotNull(PlayInstallTimeAssetPack.ofM3daPack(RegionalM3daPack.TAIWAN_SOUTH))
    }
}
