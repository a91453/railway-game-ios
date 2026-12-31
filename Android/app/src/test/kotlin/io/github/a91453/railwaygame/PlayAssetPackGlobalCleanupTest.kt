package io.github.a91453.railwaygame

import android.app.Activity
import com.google.android.gms.tasks.OnCompleteListener
import com.google.android.gms.tasks.OnFailureListener
import com.google.android.gms.tasks.OnSuccessListener
import com.google.android.gms.tasks.Task
import com.google.android.play.core.assetpacks.AssetPackLocation
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.AssetPackStates
import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import java.io.File
import java.io.IOException
import java.lang.reflect.Proxy
import java.util.EnumMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2510 (G-15): global storage cleanup synchronizing damaged/pending
 * Play Asset Delivery packs (`padPacksToRemove` -> `removePack`) with active-region
 * and in-flight-download guards, name normalization, partial failure resilience,
 * cancellation rollback, and offline safety.
 */
class PlayAssetPackGlobalCleanupTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val scope = CoroutineScope(SupervisorJob())
    private val sceneRoot: File by lazy { RegionalM3daPackLocator.packRoot(temp.root) }
    private val basemapRoot: File by lazy { RegionalBasemapPackLocator.packRoot(temp.root) }

    @After
    fun tearDown() {
        scope.cancel()
    }

    private object Space : StorageSpaceProbe {
        override fun availableBytes(): Long = 1L shl 32
        override fun totalBytes(): Long = 64L shl 30
    }

    /** Controllable pure-Kotlin PAD delivery source for cleanup guard & fault injection tests. */
    private class ScriptedPadDeliverySource(
        override val isAvailable: Boolean = true,
    ) : PlayAssetPackDeliverySource {
        val fetchedPacks = CopyOnWriteArrayList<PlayRegionalAssetPack>()
        val removedOrder = CopyOnWriteArrayList<PlayRegionalAssetPack>()
        val installedPaths = EnumMap<PlayRegionalAssetPack, File>(PlayRegionalAssetPack::class.java)
        val states = EnumMap<PlayRegionalAssetPack, MutableStateFlow<PlayAssetPackStatus>>(PlayRegionalAssetPack::class.java).apply {
            for (pack in PlayRegionalAssetPack.entries) {
                put(pack, MutableStateFlow(PlayAssetPackStatus.NotInstalled))
            }
        }
        var onRemove: suspend (PlayRegionalAssetPack) -> Boolean = { pack ->
            installedPaths.remove(pack)
            states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
            true
        }

        fun setInstalled(pack: PlayRegionalAssetPack, dir: File) {
            installedPaths[pack] = dir
            states.getValue(pack).value = PlayAssetPackStatus.Completed(dir)
        }

        fun setStatus(pack: PlayRegionalAssetPack, status: PlayAssetPackStatus) {
            states.getValue(pack).value = status
        }

        override fun packAssetsPath(pack: PlayRegionalAssetPack): File? = installedPaths[pack]

        override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> =
            states.getValue(pack).asStateFlow()

        override fun fetch(pack: PlayRegionalAssetPack): Boolean {
            states.getValue(pack).value = PlayAssetPackStatus.Pending
            return isAvailable.also { fetchedPacks += pack }
        }

        override fun cancel(pack: PlayRegionalAssetPack): Boolean {
            states.getValue(pack).value = PlayAssetPackStatus.Canceled
            return true
        }

        override suspend fun remove(pack: PlayRegionalAssetPack): Boolean {
            removedOrder += pack
            return onRemove(pack)
        }
    }

    // MARK: Asset staging helpers

    private fun healthyPackDir(pack: PlayRegionalAssetPack, label: String = pack.packName): File {
        val dir = temp.newFolder("healthy_$label")
        File(dir, "scene3d/${pack.m3daPack.fileName}").apply { parentFile!!.mkdirs() }.writeBytes(M3daTestPacks.valid())
        for (folder in pack.basemapFolders) {
            File(dir, "mappacks/${folder.directory}/basemap.pmtiles").apply { parentFile!!.mkdirs() }
                .writeBytes("PMTiles".toByteArray(Charsets.US_ASCII) + 3 + ByteArray(400))
        }
        return dir
    }

    private fun damaged2DPackDir(pack: PlayRegionalAssetPack, label: String = pack.packName): File {
        val dir = temp.newFolder("bad2d_$label")
        File(dir, "scene3d/${pack.m3daPack.fileName}").apply { parentFile!!.mkdirs() }.writeBytes(M3daTestPacks.valid())
        val main = pack.basemapMap.main!!
        // Truncated/corrupt PMTiles header (< 127 bytes).
        File(dir, "mappacks/${main.directory}/basemap.pmtiles").apply { parentFile!!.mkdirs() }
            .writeBytes("PMTilez".toByteArray(Charsets.US_ASCII) + ByteArray(40))
        return dir
    }

    private fun damaged3DPackDir(pack: PlayRegionalAssetPack, label: String = pack.packName): File {
        val dir = temp.newFolder("bad3d_$label")
        // Truncated/corrupt M3DA file.
        File(dir, "scene3d/${pack.m3daPack.fileName}").apply { parentFile!!.mkdirs() }
            .writeBytes(M3daTestPacks.valid().copyOf(24))
        for (folder in pack.basemapFolders) {
            File(dir, "mappacks/${folder.directory}/basemap.pmtiles").apply { parentFile!!.mkdirs() }
                .writeBytes("PMTiles".toByteArray(Charsets.US_ASCII) + 3 + ByteArray(400))
        }
        return dir
    }

    private fun bytesUnder(dir: File): Long =
        dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }

    private fun hub(delivery: PlayAssetPackDeliverySource?): MapPackDownloadHub = MapPackDownloadHub(
        sceneRoot = sceneRoot,
        basemapRoot = basemapRoot,
        scope = scope,
        space = Space,
        playAssetDelivery = delivery,
    )

    private fun MapPackDownloadHub.tokens(): Triple<Int, Int, Int> =
        Triple(scene3DReloadToken.value, basemapReloadToken.value, storageRefreshToken.value)

    private fun eventually(condition: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!condition()) {
            assertTrue(System.nanoTime() < deadline)
            Thread.sleep(1)
        }
    }

    // MARK: 1. Empty list & unknown/install-time-only list

    @Test
    fun emptyAndNonRemovableLists_areNoOp_andBumpNoTokens() = runBlocking {
        val delivery = ScriptedPadDeliverySource()
        val hkDir = healthyPackDir(PlayRegionalAssetPack.HONG_KONG)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        val hub = hub(delivery)

        assertEquals(emptyList<String>(), hub.damagedPadPacksToRemove())
        val fromDisk = hub.cleanupPadPacks()
        assertEquals(PadCleanupResult(), fromDisk)

        val explicitEmpty = hub.cleanupPadPacks(emptyList())
        assertEquals(PadCleanupResult(), explicitEmpty)

        val ignoredOnly = hub.cleanupPadPacks(
            listOf(
                "",
                "   ",
                "scene3d_taipei",
                "mappack_taiwan",
                "pack_taiwan_3d",
                "scene3d_taipei_north",
                "scene3d_taiwan_south",
                "unknown_pack",
            ),
        )
        assertEquals(PadCleanupResult(), ignoredOnly)
        assertEquals(emptyList<PlayRegionalAssetPack>(), delivery.removedOrder)
        assertEquals(Triple(0, 0, 0), hub.tokens())
        // Healthy installed pack stays untouched.
        assertEquals(hkDir, delivery.packAssetsPath(PlayRegionalAssetPack.HONG_KONG))
    }

    // MARK: 2. Duplicate & legacy pack name normalization

    @Test
    fun duplicateAndLegacyPackNames_areNormalizedAndRemovedOnce() = runBlocking {
        val delivery = ScriptedPadDeliverySource()
        val kansaiDir = damaged2DPackDir(PlayRegionalAssetPack.KANSAI)
        val hkDir = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG)
        delivery.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        val hub = hub(delivery)

        val result = hub.cleanupPadPacks(
            padPacksToRemove = listOf(
                "  pack_kansai  ",
                "mappack_kansai_kyoto",
                "mappack_kansai_nara",
                "scene3d_kansai",
                "pack_kansai",
                "pack_taiwan_3d",
                "scene3d_taipei_north",
                "mappack_hongkong",
                "scene3d_hong_kong",
                "pack_hongkong",
                "",
                "not_a_pack",
            ),
        )

        assertEquals(listOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.HONG_KONG), delivery.removedOrder)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.HONG_KONG), result.removedPacks)
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.failedPacks)
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.skippedPacks)
        assertEquals(bytesUnder(kansaiDir) + bytesUnder(hkDir), result.freedBytes)
        assertEquals(Triple(1, 1, 1), hub.tokens())
        assertEquals(RegionDownloads(), hub.states.value.getValue(LaunchStorageRegion.KANSAI))
        assertEquals(RegionRemovalUiState.Idle, hub.removals.value.getValue(LaunchStorageRegion.KANSAI))
    }

    // MARK: 3. Damaged 2D and damaged 3D PAD packs detected; healthy packs kept

    @Test
    fun damaged2DAnd3DPadPacks_arePlannedAndCleaned_whileHealthyPacksStay() = runBlocking {
        val delivery = ScriptedPadDeliverySource()
        val hkHealthy = healthyPackDir(PlayRegionalAssetPack.HONG_KONG)
        val kansaiBad2d = damaged2DPackDir(PlayRegionalAssetPack.KANSAI)
        val rovaBad3d = damaged3DPackDir(PlayRegionalAssetPack.ROVANIEMI)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkHealthy)
        delivery.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiBad2d)
        delivery.setInstalled(PlayRegionalAssetPack.ROVANIEMI, rovaBad3d)
        val hub = hub(delivery)

        val plan = MapPackStorageAdvisor.planCombinedCleanup(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            sceneExternalRoots = hub.externalM3daRoots(),
            basemapExternalRoots = hub.externalBasemapRoots(),
        )
        assertEquals(setOf("pack_kansai", "pack_rovaniemi"), plan.padPacksToRemove.toSet())
        assertEquals(bytesUnder(kansaiBad2d), plan.padBytesByPack["pack_kansai"])
        assertEquals(bytesUnder(rovaBad3d), plan.padBytesByPack["pack_rovaniemi"])
        assertEquals(bytesUnder(kansaiBad2d) + bytesUnder(rovaBad3d), plan.padBytes)

        val result = hub.cleanupPadPacks()
        assertEquals(setOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.ROVANIEMI), result.removedPacks.toSet())
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.failedPacks)
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.skippedPacks)
        assertEquals(bytesUnder(kansaiBad2d) + bytesUnder(rovaBad3d), result.freedBytes)
        assertFalse(PlayRegionalAssetPack.HONG_KONG in delivery.removedOrder)
        assertEquals(Triple(1, 1, 1), hub.tokens())
        assertEquals(
            setOf("taiwan", "hongKong"),
            LaunchRegions.availableIds(basemapRoot, sceneRoot, hub.externalBasemapRoots(), hub.externalM3daRoots()),
        )
    }

    // MARK: 4. Active playing region protection (including GameCore aliases)

    @Test
    fun activeRegion_includingAliases_isProtectedInBothGlobalAndSingleRemove() = runBlocking {
        assertEquals(LaunchStorageRegion.FUKUOKA, LaunchStorageRegion.of("fukuoka"))
        assertEquals(LaunchStorageRegion.FUKUOKA, LaunchStorageRegion.of("kyushu"))
        assertEquals(LaunchStorageRegion.KANSAI, LaunchStorageRegion.of("jp-kansai"))
        assertEquals(LaunchStorageRegion.KANSAI, LaunchStorageRegion.of("kansai"))
        assertEquals(LaunchStorageRegion.HONG_KONG, LaunchStorageRegion.of("hongKong"))
        assertEquals(LaunchStorageRegion.ROVANIEMI, LaunchStorageRegion.of("rovaniemi"))
        assertEquals(LaunchStorageRegion.TAIWAN, LaunchStorageRegion.of("taiwan"))

        val delivery = ScriptedPadDeliverySource()
        val kyushuDir = damaged2DPackDir(PlayRegionalAssetPack.KYUSHU)
        val kansaiDir = damaged3DPackDir(PlayRegionalAssetPack.KANSAI)
        val hkDir = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG)
        delivery.setInstalled(PlayRegionalAssetPack.KYUSHU, kyushuDir)
        delivery.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        val hub = hub(delivery)

        // Single-region remove also refuses active region via both canonical id and alias.
        assertFalse(hub.remove(LaunchStorageRegion.FUKUOKA, activeRegionId = "kyushu"))
        assertFalse(hub.remove(LaunchStorageRegion.KANSAI, activeRegionId = "kansai"))
        assertEquals(emptyList<PlayRegionalAssetPack>(), delivery.removedOrder)

        // Global cleanup with alias "kyushu" skips KYUSHU and cleans KANSAI + HONG_KONG.
        val result = hub.cleanupPadPacks(activeRegionId = "kyushu")
        assertEquals(listOf(PlayRegionalAssetPack.KYUSHU), result.skippedPacks)
        assertEquals(setOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.HONG_KONG), result.removedPacks.toSet())
        assertEquals(bytesUnder(kansaiDir) + bytesUnder(hkDir), result.freedBytes)
        assertEquals(kyushuDir, delivery.packAssetsPath(PlayRegionalAssetPack.KYUSHU))
        assertEquals(Triple(1, 1, 1), hub.tokens())

        // Global cleanup when ONLY the playing region is damaged skips it and bumps no tokens.
        val skippedOnly = hub.cleanupPadPacks(activeRegionId = "fukuoka")
        assertEquals(listOf(PlayRegionalAssetPack.KYUSHU), skippedOnly.skippedPacks)
        assertEquals(0, skippedOnly.removedCount)
        assertEquals(0, skippedOnly.failedCount)
        assertEquals(0L, skippedOnly.freedBytes)
        assertEquals(Triple(1, 1, 1), hub.tokens())
    }

    // MARK: 5. Downloading, awaiting confirmation, transferring, and already-removing protection

    @Test
    fun downloadingAndAwaitingConfirmationRegions_areProtected_whileOthersClean() = runBlocking {
        val delivery = ScriptedPadDeliverySource()
        val hkDir = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG)
        val rovaDir = damaged2DPackDir(PlayRegionalAssetPack.ROVANIEMI)
        val kyushuDir = damaged2DPackDir(PlayRegionalAssetPack.KYUSHU)
        val kansaiDir = damaged2DPackDir(PlayRegionalAssetPack.KANSAI)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        delivery.setInstalled(PlayRegionalAssetPack.ROVANIEMI, rovaDir)
        delivery.setInstalled(PlayRegionalAssetPack.KYUSHU, kyushuDir)
        delivery.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
        val hub = hub(delivery)

        // HONG_KONG is actively downloading via hub.
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP))
        eventually { PlayRegionalAssetPack.HONG_KONG in delivery.fetchedPacks }
        delivery.setStatus(PlayRegionalAssetPack.HONG_KONG, PlayAssetPackStatus.Downloading(50L, 100L))
        eventually { hub.state(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) is RegionDownloadUiState.Downloading }

        // ROVANIEMI is waiting for Wi-Fi confirmation (not writing, but still under way!).
        assertTrue(hub.start(LaunchStorageRegion.ROVANIEMI, MapPackLayer.BASEMAP))
        eventually { PlayRegionalAssetPack.ROVANIEMI in delivery.fetchedPacks }
        delivery.setStatus(PlayRegionalAssetPack.ROVANIEMI, PlayAssetPackStatus.WaitingForWifi)
        eventually { hub.state(LaunchStorageRegion.ROVANIEMI, MapPackLayer.BASEMAP) is RegionDownloadUiState.AwaitingConfirmation }

        // KYUSHU is transferring directly in Play delivery source.
        delivery.setStatus(PlayRegionalAssetPack.KYUSHU, PlayAssetPackStatus.Transferring)

        // KANSAI is idle and damaged -> ONLY KANSAI may be cleaned.
        val result = hub.cleanupPadPacks(
            padPacksToRemove = listOf("pack_hongkong", "pack_rovaniemi", "pack_kyushu", "pack_kansai"),
        )
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), result.removedPacks)
        assertEquals(
            listOf(PlayRegionalAssetPack.HONG_KONG, PlayRegionalAssetPack.ROVANIEMI, PlayRegionalAssetPack.KYUSHU),
            result.skippedPacks,
        )
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.failedPacks)
        assertEquals(bytesUnder(kansaiDir), result.freedBytes)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), delivery.removedOrder)
        assertTrue(hub.state(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP).isUnderWay)
        assertTrue(hub.state(LaunchStorageRegion.ROVANIEMI, MapPackLayer.BASEMAP) is RegionDownloadUiState.AwaitingConfirmation)
    }

    // MARK: 6. Partial failure and thrown exceptions do not abort remaining packs and roll back state

    @Test
    fun partialFailureAndThrownException_continueRemainingPacks_andRollBackState() = runBlocking {
        val delivery = ScriptedPadDeliverySource()
        val hkDir = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG)
        val kansaiDir = damaged2DPackDir(PlayRegionalAssetPack.KANSAI)
        val kyushuDir = damaged2DPackDir(PlayRegionalAssetPack.KYUSHU)
        val rovaDir = damaged3DPackDir(PlayRegionalAssetPack.ROVANIEMI)
        delivery.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        delivery.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
        delivery.setInstalled(PlayRegionalAssetPack.KYUSHU, kyushuDir)
        delivery.setInstalled(PlayRegionalAssetPack.ROVANIEMI, rovaDir)

        delivery.onRemove = { pack ->
            when (pack) {
                PlayRegionalAssetPack.KANSAI -> false
                PlayRegionalAssetPack.KYUSHU -> throw IllegalStateException("Play Core unavailable")
                else -> {
                    delivery.installedPaths.remove(pack)
                    delivery.states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
                    true
                }
            }
        }
        val hub = hub(delivery)

        val result = hub.cleanupPadPacks(
            padPacksToRemove = listOf("pack_hongkong", "pack_kansai", "pack_kyushu", "pack_rovaniemi"),
        )

        // All four attempted in order despite KANSAI returning false and KYUSHU throwing.
        assertEquals(
            listOf(
                PlayRegionalAssetPack.HONG_KONG,
                PlayRegionalAssetPack.KANSAI,
                PlayRegionalAssetPack.KYUSHU,
                PlayRegionalAssetPack.ROVANIEMI,
            ),
            delivery.removedOrder,
        )
        assertEquals(listOf(PlayRegionalAssetPack.HONG_KONG, PlayRegionalAssetPack.ROVANIEMI), result.removedPacks)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.KYUSHU), result.failedPacks)
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.skippedPacks)
        // Only bytes of succeeded removals are counted.
        assertEquals(bytesUnder(hkDir) + bytesUnder(rovaDir), result.freedBytes)
        // Failed regions rolled back to Idle (never stuck in Removing) and can still be retried.
        assertEquals(RegionRemovalUiState.Idle, hub.removals.value.getValue(LaunchStorageRegion.KANSAI))
        assertEquals(RegionRemovalUiState.Idle, hub.removals.value.getValue(LaunchStorageRegion.FUKUOKA))
        assertEquals(Triple(1, 1, 1), hub.tokens())
    }

    // MARK: 7. Single-pack CancellationException vs outer coroutine cancellation rollback

    @Test
    fun singlePackCancellation_continuesLoop_andOuterCancellation_rollsBackAndRefreshesPartialProgress() = runBlocking {
        // Case A: a single removePack throws CancellationException while caller coroutine is still active.
        val deliveryA = ScriptedPadDeliverySource()
        val kansaiDir = damaged2DPackDir(PlayRegionalAssetPack.KANSAI, "cancel_a_kansai")
        val hkDir = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG, "cancel_a_hk")
        deliveryA.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
        deliveryA.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)
        deliveryA.onRemove = { pack ->
            if (pack == PlayRegionalAssetPack.KANSAI) {
                throw CancellationException("single pack task cancelled")
            }
            deliveryA.installedPaths.remove(pack)
            deliveryA.states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
            true
        }
        val hubA = hub(deliveryA)
        val resultA = hubA.cleanupPadPacks(listOf("pack_kansai", "pack_hongkong"))
        assertEquals(listOf(PlayRegionalAssetPack.HONG_KONG), resultA.removedPacks)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), resultA.failedPacks)
        assertEquals(bytesUnder(hkDir), resultA.freedBytes)
        assertEquals(RegionRemovalUiState.Idle, hubA.removals.value.getValue(LaunchStorageRegion.KANSAI))

        // Case B: outer coroutine is cancelled while second pack is suspended in remove().
        val deliveryB = ScriptedPadDeliverySource()
        val hkDirB = damaged2DPackDir(PlayRegionalAssetPack.HONG_KONG, "cancel_b_hk")
        val kansaiDirB = damaged2DPackDir(PlayRegionalAssetPack.KANSAI, "cancel_b_kansai")
        deliveryB.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDirB)
        deliveryB.setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDirB)
        val enteredSecond = CountDownLatch(1)
        deliveryB.onRemove = { pack ->
            if (pack == PlayRegionalAssetPack.KANSAI) {
                enteredSecond.countDown()
                suspendCancellableCoroutine<Boolean> { /* wait until cancelled */ }
            } else {
                deliveryB.installedPaths.remove(pack)
                deliveryB.states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
                true
            }
        }
        val hubB = hub(deliveryB)
        val job = launch(Dispatchers.IO) {
            hubB.cleanupPadPacks(listOf("pack_hongkong", "pack_kansai"))
        }
        assertTrue(enteredSecond.await(10, TimeUnit.SECONDS))
        // KANSAI is locked as Removing while in flight.
        assertEquals(RegionRemovalUiState.Removing, hubB.removals.value.getValue(LaunchStorageRegion.KANSAI))
        job.cancel()
        job.join()
        // Rolled back cleanly, and tokens were bumped for already-removed HONG_KONG.
        assertEquals(RegionRemovalUiState.Idle, hubB.removals.value.getValue(LaunchStorageRegion.KANSAI))
        assertEquals(Triple(1, 1, 1), hubB.tokens())
    }

    // MARK: 8. Offline & unavailable PAD never crash and never delete healthy packs

    @Test
    fun offlineAndUnavailablePad_neverCrash_andKeepHealthyPacksIntact() = runBlocking {
        // Unavailable delivery source.
        val unavailableHub = hub(UnavailablePlayAssetPackDeliverySource)
        assertEquals(emptyList<String>(), unavailableHub.damagedPadPacksToRemove())
        assertEquals(PadCleanupResult(), unavailableHub.cleanupPadPacks())
        // Explicit list when unavailable: respects active region as skipped, reports others as failed without crash.
        val explicitUnavailable = unavailableHub.cleanupPadPacks(
            padPacksToRemove = listOf("pack_hongkong", "pack_kansai"),
            activeRegionId = "hongKong",
        )
        assertEquals(listOf(PlayRegionalAssetPack.HONG_KONG), explicitUnavailable.skippedPacks)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), explicitUnavailable.failedPacks)
        assertEquals(0L, explicitUnavailable.freedBytes)

        // Offline real AndroidPlayAssetPackDeliverySource where Play removePack fails with IOException.
        val play = FakePlayManager()
        val hkHealthy = healthyPackDir(PlayRegionalAssetPack.HONG_KONG, "offline_hk")
        val kansaiDamaged = damaged2DPackDir(PlayRegionalAssetPack.KANSAI, "offline_kansai")
        play.installed[PlayRegionalAssetPack.HONG_KONG.packName] = hkHealthy
        play.installed[PlayRegionalAssetPack.KANSAI.packName] = kansaiDamaged
        play.removeErrors[PlayRegionalAssetPack.KANSAI.packName] = IOException("offline")

        val adapter = AndroidPlayAssetPackDeliverySource(play.manager)
        val offlineHub = hub(adapter)
        val result = offlineHub.cleanupPadPacks()

        // Only damaged KANSAI was attempted; healthy HONG_KONG was never passed to removePack.
        assertEquals(listOf("pack_kansai"), play.removed)
        assertEquals(emptyList<PlayRegionalAssetPack>(), result.removedPacks)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), result.failedPacks)
        assertEquals(0L, result.freedBytes)
        // Neither directory's files were deleted directly by game code.
        assertTrue(bytesUnder(hkHealthy) > 0L)
        assertTrue(bytesUnder(kansaiDamaged) > 0L)
        assertEquals(
            setOf("taiwan", "hongKong"),
            LaunchRegions.availableIds(basemapRoot, sceneRoot, offlineHub.externalBasemapRoots(), offlineHub.externalM3daRoots()),
        )
        adapter.close()
    }

    // MARK: 9. Real adapter end-to-end cleanup + late callback safety after cancellation

    @Test
    fun realAdapter_globalCleanup_removesDamagedPacks_andRefreshes2D3DAndNewGame() = runBlocking {
        val play = FakePlayManager()
        val hkHealthy = healthyPackDir(PlayRegionalAssetPack.HONG_KONG, "e2e_hk")
        val kansaiBad = damaged2DPackDir(PlayRegionalAssetPack.KANSAI, "e2e_kansai")
        val rovaBad = damaged3DPackDir(PlayRegionalAssetPack.ROVANIEMI, "e2e_rova")
        play.installed[PlayRegionalAssetPack.HONG_KONG.packName] = hkHealthy
        play.installed[PlayRegionalAssetPack.KANSAI.packName] = kansaiBad
        play.installed[PlayRegionalAssetPack.ROVANIEMI.packName] = rovaBad

        val adapter = AndroidPlayAssetPackDeliverySource(play.manager)
        val hub = hub(adapter)

        val result = hub.cleanupPadPacks()
        assertEquals(setOf("pack_kansai", "pack_rovaniemi"), play.removed.toSet())
        assertEquals(setOf(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.ROVANIEMI), result.removedPacks.toSet())
        assertEquals(bytesUnder(kansaiBad) + bytesUnder(rovaBad), result.freedBytes)
        assertEquals(PlayAssetPackStatus.NotInstalled, adapter.status(PlayRegionalAssetPack.KANSAI).value)
        assertEquals(PlayAssetPackStatus.NotInstalled, adapter.status(PlayRegionalAssetPack.ROVANIEMI).value)
        assertTrue(adapter.status(PlayRegionalAssetPack.HONG_KONG).value is PlayAssetPackStatus.Completed)
        // 2D, 3D, and storage/New Game reload tokens all incremented.
        assertEquals(Triple(1, 1, 1), hub.tokens())
        // Removed regions are offered for download again; healthy Hong Kong stays available for New Game.
        assertEquals(MapPackLayer.entries.toSet(), hub.offeredLayers().getValue(LaunchStorageRegion.KANSAI))
        assertEquals(MapPackLayer.entries.toSet(), hub.offeredLayers().getValue(LaunchStorageRegion.ROVANIEMI))
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(LaunchStorageRegion.HONG_KONG))
        assertEquals(
            setOf("taiwan", "hongKong"),
            LaunchRegions.availableIds(basemapRoot, sceneRoot, hub.externalBasemapRoots(), hub.externalM3daRoots()),
        )

        // Late Task completion after coroutine cancellation must not throw IllegalStateException.
        val deferredTask = ManualTask<Void>()
        play.manualRemoveTasks[PlayRegionalAssetPack.HONG_KONG.packName] = deferredTask
        val job = async(Dispatchers.IO) { adapter.remove(PlayRegionalAssetPack.HONG_KONG) }
        eventually { deferredTask.hasListener }
        job.cancel()
        job.join()
        // Completing the task after cancellation must be a safe no-op.
        deferredTask.completeSuccess()

        adapter.close()
    }

    // MARK: Minimal fake Play Core Task & AssetPackManager

    private class DoneTask<T>(private val value: T?, private val error: Exception? = null) : Task<T>() {
        override fun isComplete() = true
        override fun isSuccessful() = error == null
        override fun isCanceled() = false
        override fun getException(): Exception? = error
        override fun getResult(): T = if (error == null) @Suppress("UNCHECKED_CAST") (value as T) else throw IllegalStateException(error)
        override fun <X : Throwable> getResult(type: Class<X>): T = result
        override fun addOnSuccessListener(listener: OnSuccessListener<in T>): Task<T> = apply { if (error == null) listener.onSuccess(result) }
        override fun addOnSuccessListener(executor: Executor, listener: OnSuccessListener<in T>) = addOnSuccessListener(listener)
        override fun addOnSuccessListener(activity: Activity, listener: OnSuccessListener<in T>) = addOnSuccessListener(listener)
        override fun addOnFailureListener(listener: OnFailureListener): Task<T> = apply { error?.let(listener::onFailure) }
        override fun addOnFailureListener(executor: Executor, listener: OnFailureListener) = addOnFailureListener(listener)
        override fun addOnFailureListener(activity: Activity, listener: OnFailureListener) = addOnFailureListener(listener)
        override fun addOnCompleteListener(listener: OnCompleteListener<T>): Task<T> = apply { listener.onComplete(this) }
        override fun addOnCompleteListener(executor: Executor, listener: OnCompleteListener<T>) = addOnCompleteListener(listener)
    }

    private class ManualTask<T> : Task<T>() {
        @Volatile var hasListener = false
        private var completeListener: OnCompleteListener<T>? = null
        @Volatile private var done = false

        fun completeSuccess() {
            done = true
            completeListener?.onComplete(this)
        }

        override fun isComplete() = done
        override fun isSuccessful() = done
        override fun isCanceled() = false
        override fun getException(): Exception? = null
        override fun getResult(): T = @Suppress("UNCHECKED_CAST") (null as T)
        override fun <X : Throwable> getResult(type: Class<X>): T = result
        override fun addOnSuccessListener(listener: OnSuccessListener<in T>): Task<T> = this
        override fun addOnSuccessListener(executor: Executor, listener: OnSuccessListener<in T>): Task<T> = this
        override fun addOnSuccessListener(activity: Activity, listener: OnSuccessListener<in T>): Task<T> = this
        override fun addOnFailureListener(listener: OnFailureListener): Task<T> = this
        override fun addOnFailureListener(executor: Executor, listener: OnFailureListener): Task<T> = this
        override fun addOnFailureListener(activity: Activity, listener: OnFailureListener): Task<T> = this
        override fun addOnCompleteListener(listener: OnCompleteListener<T>): Task<T> = apply {
            completeListener = listener
            hasListener = true
        }
        override fun addOnCompleteListener(executor: Executor, listener: OnCompleteListener<T>): Task<T> =
            addOnCompleteListener(listener)
    }

    private class Location(private val assets: File) : AssetPackLocation() {
        override fun assetsPath(): String = assets.path
        override fun path(): String = assets.parent!!
        override fun packStorageMethod() = 0
    }

    private class SimpleState(private val name: String, private val status: Int) : AssetPackState() {
        override fun name() = name
        override fun status() = status
        override fun errorCode() = AssetPackErrorCode.NO_ERROR
        override fun bytesDownloaded() = 0L
        override fun totalBytesToDownload() = 0L
        override fun transferProgressPercentage() = 0
        override fun updateAvailability() = 0
        override fun availableVersionTag() = ""
        override fun installedVersionTag() = ""
    }

    private class SimpleStates(private val map: Map<String, AssetPackState>) : AssetPackStates() {
        override fun packStates() = map
        override fun totalBytes() = 0L
    }

    private class FakePlayManager {
        val removed = CopyOnWriteArrayList<String>()
        val installed = ConcurrentHashMap<String, File>()
        val removeErrors = ConcurrentHashMap<String, Exception>()
        val manualRemoveTasks = ConcurrentHashMap<String, ManualTask<Void>>()
        private var listener: AssetPackStateUpdateListener? = null

        val manager: AssetPackManager = Proxy.newProxyInstance(
            AssetPackManager::class.java.classLoader,
            arrayOf(AssetPackManager::class.java),
        ) { _, method, args ->
            @Suppress("UNCHECKED_CAST")
            when (method.name) {
                "registerListener" -> null.also { listener = args[0] as AssetPackStateUpdateListener }
                "unregisterListener" -> null
                "getPackLocation" -> installed[args[0]]?.let(::Location)
                "getPackStates" -> SimpleStates(emptyMap())
                "fetch" -> DoneTask(SimpleStates((args[0] as List<String>).associateWith { SimpleState(it, AssetPackStatus.PENDING) }))
                "cancel" -> SimpleStates((args[0] as List<String>).associateWith { SimpleState(it, AssetPackStatus.CANCELED) })
                "removePack" -> {
                    val name = args[0] as String
                    removed += name
                    manualRemoveTasks[name]?.let { return@newProxyInstance it }
                    val error = removeErrors[name]
                    if (error == null) installed.remove(name)
                    DoneTask<Void>(null, error)
                }
                else -> error(method.name)
            }
        } as AssetPackManager
    }
}
