package io.github.a91453.railwaygame

import java.io.File
import java.util.EnumMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2232: Google Play Asset Delivery (PAD) regional pack mapping,
 * on-demand download flow via [FakePlayAssetPackDeliverySource], direct
 * `assetsPath()` reads for `.m3da`, `_anchors.json` and `.pmtiles`,
 * offline / non-Play safe degradation, and Play 100-pack quota guard.
 */
class PlayAssetPackDeliveryTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val scope = CoroutineScope(SupervisorJob())
    private val sceneRoot: File by lazy { RegionalM3daPackLocator.packRoot(tempDir.root) }
    private val basemapRoot: File by lazy { RegionalBasemapPackLocator.packRoot(tempDir.root) }

    @After
    fun tearDown() {
        scope.cancel()
    }

    /** Controllable pure-Kotlin Fake PAD source for JVM unit tests (no Play Store or network). */
    private class FakePlayAssetPackDeliverySource(
        override val isAvailable: Boolean = true,
        private val onFetch: (FakePlayAssetPackDeliverySource, PlayRegionalAssetPack) -> Boolean = { fake, pack ->
            fake.setStatus(pack, PlayAssetPackStatus.Pending)
            true
        },
    ) : PlayAssetPackDeliverySource {
        val fetchedPacks = CopyOnWriteArrayList<PlayRegionalAssetPack>()
        val canceledPacks = CopyOnWriteArrayList<PlayRegionalAssetPack>()
        val removedPacks = CopyOnWriteArrayList<PlayRegionalAssetPack>()
        val closed = AtomicBoolean(false)

        private val installedPaths = EnumMap<PlayRegionalAssetPack, File>(PlayRegionalAssetPack::class.java)
        private val states = EnumMap<PlayRegionalAssetPack, MutableStateFlow<PlayAssetPackStatus>>(PlayRegionalAssetPack::class.java).apply {
            for (pack in PlayRegionalAssetPack.entries) {
                put(pack, MutableStateFlow(PlayAssetPackStatus.NotInstalled))
            }
        }

        fun setInstalled(pack: PlayRegionalAssetPack, assetsDir: File) {
            installedPaths[pack] = assetsDir
            states.getValue(pack).value = PlayAssetPackStatus.Completed(assetsDir)
        }

        fun setStatus(pack: PlayRegionalAssetPack, status: PlayAssetPackStatus) {
            if (status is PlayAssetPackStatus.Completed) {
                installedPaths[pack] = status.assetsPath
            }
            states.getValue(pack).value = status
        }

        override fun packAssetsPath(pack: PlayRegionalAssetPack): File? = installedPaths[pack]

        override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> =
            states.getValue(pack).asStateFlow()

        override fun fetch(pack: PlayRegionalAssetPack): Boolean {
            // Told of last: a test that waits for it sets the next status, which `Pending` must not come after.
            return (isAvailable && onFetch(this, pack)).also { fetchedPacks += pack }
        }

        override fun cancel(pack: PlayRegionalAssetPack): Boolean {
            canceledPacks += pack
            states.getValue(pack).value = PlayAssetPackStatus.Canceled
            return true
        }

        override suspend fun remove(pack: PlayRegionalAssetPack): Boolean {
            removedPacks += pack
            installedPaths.remove(pack)
            states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
            return true
        }

        override fun close() {
            closed.set(true)
        }
    }

    private class FakeSpace(@Volatile var available: Long = 1L shl 32) : StorageSpaceProbe {
        override fun availableBytes(): Long = available
        override fun totalBytes(): Long = 64L shl 30
    }

    private fun writePmtiles(file: File, size: Int = 256): File {
        file.parentFile!!.mkdirs()
        val bytes = ByteArray(size)
        "PMTiles".toByteArray(Charsets.US_ASCII).copyInto(bytes)
        bytes[7] = 3
        file.writeBytes(bytes)
        return file
    }

    private fun stageRegionalPackDir(
        pack: PlayRegionalAssetPack,
        landmarkName: String = "landmark-${pack.m3daPack.regionKey}",
        includeAllParts: Boolean = true,
    ): File {
        val dir = tempDir.newFolder("pad_${pack.packName}")
        val sceneDir = File(dir, "scene3d").apply { mkdirs() }
        val packBytes = M3daTestPacks.encode(
            listOf(
                M3daTestPacks.Mesh(landmarkName, 12, 18),
                M3daTestPacks.Mesh("set-mtrUrbanLine-head", 6, 6),
                M3daTestPacks.Mesh("set-mtrUrbanLine-car", 6, 6),
            ),
        )
        File(sceneDir, pack.m3daPack.fileName).writeBytes(packBytes)
        File(sceneDir, anchorsFileName(pack.m3daPack.regionKey)).writeText(
            """[{"name":"$landmarkName","latitude":22.3,"longitude":114.17,"baseHeight":0}]""",
        )
        val main = pack.basemapMap.main!!
        writePmtiles(File(dir, "mappacks/${main.directory}/basemap.pmtiles"), size = 1024)
        writePmtiles(File(dir, "mappacks/${main.directory}/terrain.pmtiles"), size = 512)
        if (includeAllParts) {
            for ((idx, part) in pack.basemapMap.parts.withIndex()) {
                writePmtiles(File(dir, "mappacks/${part.directory}/basemap.pmtiles"), size = 300 + idx)
            }
        }
        return dir
    }

    private fun eventually(condition: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!condition() && System.nanoTime() < deadline) Thread.sleep(1)
        assertTrue(condition())
    }

    // MARK: 1. Mapping completeness & Play quota guard

    @Test
    fun allFourOverseasRegions_mapCleanlyToOnDemandPadPacks_withinPlayQuota() {
        assertEquals(4, PlayRegionalAssetPack.entries.size)
        assertTrue(PlayRegionalAssetPack.entries.size <= PlayRegionalAssetPack.PLAY_ASSET_PACK_QUOTA)
        assertEquals(100, PlayRegionalAssetPack.PLAY_ASSET_PACK_QUOTA)
        assertEquals(
            listOf(":pack_hongkong", ":pack_kyushu", ":pack_kansai", ":pack_rovaniemi"),
            PlayRegionalAssetPack.GRADLE_MODULE_PATHS,
        )

        assertEquals(PlayRegionalAssetPack.HONG_KONG, PlayRegionalAssetPack.ofRegionId("hongKong"))
        assertEquals(PlayRegionalAssetPack.KYUSHU, PlayRegionalAssetPack.ofRegionId("kyushu"))
        assertEquals(PlayRegionalAssetPack.KYUSHU, PlayRegionalAssetPack.ofRegionId("fukuoka"))
        assertEquals(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.ofRegionId("kansai"))
        assertEquals(PlayRegionalAssetPack.KANSAI, PlayRegionalAssetPack.ofRegionId("jp-kansai"))
        assertEquals(PlayRegionalAssetPack.ROVANIEMI, PlayRegionalAssetPack.ofRegionId("rovaniemi"))

        // Taiwan comes with the game (decision 2287: its landmarks in an install-time pack); unknown/unreleased regions are never mapped.
        for (nonPad in listOf("taiwan", null, "", "tokyo", "nagoya", "sandbox")) {
            assertNull("$nonPad", PlayRegionalAssetPack.ofRegionId(nonPad))
        }
        assertNull(PlayRegionalAssetPack.ofLaunchRegion(LaunchStorageRegion.TAIWAN))
        for (pack in LaunchStorageRegion.TAIWAN.scenePacks) assertNull("$pack", PlayRegionalAssetPack.ofM3daPack(pack))
        assertNull(PlayRegionalAssetPack.ofBasemapMap(RegionalBasemapMap.TAIWAN))

        // Every pack name is valid for Google Play (lowercase letters, digits, underscores, unique).
        val packNames = PlayRegionalAssetPack.entries.map { it.packName }
        assertEquals(packNames.size, packNames.toSet().size)
        for (pack in PlayRegionalAssetPack.entries) {
            assertTrue(pack.packName, pack.packName.matches(Regex("[a-z][a-z0-9_]+")))
            assertEquals(pack, PlayRegionalAssetPack.ofPackName(pack.packName))
            assertEquals(pack, PlayRegionalAssetPack.ofLaunchRegion(pack.launchRegion))
            assertEquals(pack, PlayRegionalAssetPack.ofM3daPack(pack.m3daPack))
            assertEquals(pack, PlayRegionalAssetPack.ofBasemapMap(pack.basemapMap))
            assertTrue(pack.basemapFolders.isNotEmpty())
            for (folder in pack.basemapFolders) {
                assertEquals(pack, PlayRegionalAssetPack.ofBasemapFolder(folder))
            }
        }
        assertEquals(1, PlayRegionalAssetPack.HONG_KONG.basemapFolders.size)
        assertEquals(8, PlayRegionalAssetPack.KYUSHU.basemapFolders.size)
        assertEquals(6, PlayRegionalAssetPack.KANSAI.basemapFolders.size)
        assertEquals(1, PlayRegionalAssetPack.ROVANIEMI.basemapFolders.size)
    }

    // MARK: 2. Fake PAD Hong Kong end-to-end download -> availableIds + progress + direct reads

    @Test
    fun fakePadDownloadOfHongKong_streamsProgress_reloadsTokens_andUnlocksAvailableIds() {
        val hkDir = stageRegionalPackDir(PlayRegionalAssetPack.HONG_KONG, landmarkName = "hk-clock-tower")
        val fakePad = FakePlayAssetPackDeliverySource()
        val hub = MapPackDownloadHub(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            scope = scope,
            sceneManifestUrl = null,
            basemapManifestUrl = null,
            space = FakeSpace(),
            playAssetDelivery = fakePad,
        )

        // PAD active with ZERO HTTP manifest URLs.
        assertTrue(hub.isDownloadEnabled)
        assertEquals(setOf("taiwan"), LaunchRegions.availableIds(basemapRoot, sceneRoot, hub.externalBasemapRoots(), hub.externalM3daRoots()))
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(LaunchStorageRegion.TAIWAN))
        assertEquals(setOf(MapPackLayer.BASEMAP, MapPackLayer.SCENE), hub.offeredLayers().getValue(LaunchStorageRegion.HONG_KONG))
        assertFalse(hub.start(LaunchStorageRegion.TAIWAN, MapPackLayer.BASEMAP))
        assertFalse(hub.start(LaunchStorageRegion.TAIWAN, MapPackLayer.SCENE))

        val seen = CopyOnWriteArrayList<RegionDownloadUiState>()
        scope.launch(Dispatchers.Unconfined) {
            hub.states.collect { all ->
                val state = all.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.BASEMAP]
                if (seen.lastOrNull() != state) seen += state
            }
        }

        // Start on-demand download of Hong Kong via PAD.
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP))
        eventually { PlayRegionalAssetPack.HONG_KONG in fakePad.fetchedPacks }

        fakePad.setStatus(PlayRegionalAssetPack.HONG_KONG, PlayAssetPackStatus.Downloading(512L, 2_048L))
        eventually {
            hub.state(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) ==
                RegionDownloadUiState.Downloading(512L, 2_048L, activePartIndex = 0, totalParts = 1)
        }
        fakePad.setStatus(PlayRegionalAssetPack.HONG_KONG, PlayAssetPackStatus.Downloading(1_536L, 2_048L))
        eventually {
            hub.state(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) ==
                RegionDownloadUiState.Downloading(1_536L, 2_048L, activePartIndex = 0, totalParts = 1)
        }
        fakePad.setStatus(PlayRegionalAssetPack.HONG_KONG, PlayAssetPackStatus.Transferring)
        eventually {
            hub.state(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) ==
                RegionDownloadUiState.Verifying(activePartIndex = 0, totalParts = 1)
        }
        fakePad.setInstalled(PlayRegionalAssetPack.HONG_KONG, hkDir)

        val end = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.BASEMAP].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.BASEMAP]
            }
        }
        assertEquals(RegionDownloadUiState.Installed, end)
        eventually {
            hub.basemapReloadToken.value == 1 &&
                hub.scene3DReloadToken.value == 1 &&
                hub.storageRefreshToken.value == 1
        }

        // Progress stayed monotonic throughout.
        assertTrue(seen.mapNotNull { it.progress }.zipWithNext().all { (a, b) -> a <= b })

        // Hong Kong is now immediately available for New Game from PAD assetsPath() alone (nothing copied into filesDir).
        assertFalse(sceneRoot.exists())
        assertFalse(basemapRoot.exists())
        val available = LaunchRegions.availableIds(
            basemapPackRoot = basemapRoot,
            m3daPackRoot = sceneRoot,
            externalBasemapRoots = hub.externalBasemapRoots(),
            externalM3daRoots = hub.externalM3daRoots(),
        )
        assertEquals(setOf("taiwan", "hongKong"), available)
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(LaunchStorageRegion.HONG_KONG))

        // Locators, landmarks, and storage advisor all read directly from PAD assetsPath().
        val resolvedM3da = RegionalM3daPackLocator.resolveReadablePackFile(
            RegionalM3daPack.HONG_KONG,
            sceneRoot,
            hub.externalM3daRoots(),
        )
        assertEquals(File(hkDir, "scene3d/hongKong_pack.m3da"), resolvedM3da)
        assertEquals(
            File(hkDir, "scene3d/hongKong_anchors.json"),
            RegionalM3daPackLocator.resolveExternalAnchorsFile(RegionalM3daPack.HONG_KONG, hkDir),
        )
        val hkWorld = WorldRegionInfo("hongKong", false, true, 0, 0, 223_000_000, 1_141_700_000, 0, 0)
        val landmarks = loadRegionalLandmarks(hkWorld, sceneRoot, memoryDegraded = false, externalRootFor = fakePad::externalRootFor)
        assertNotNull(landmarks)
        assertEquals(listOf("hk-clock-tower"), landmarks!!.anchors.map { it.name })

        val resolved2d = RegionalBasemapPackLocator.resolve("hongKong", basemapRoot, hub.externalBasemapRoots())
        assertFalse(resolved2d.isBundledTaiwan)
        assertTrue(resolved2d.basemapUrl.endsWith("/mappacks/hongkong/basemap.pmtiles"))
        assertNotNull(resolved2d.terrainUrl)

        val storage = MapPackStorageAdvisor.inspectCombined(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            probe = FakeSpace(),
            sceneExternalRoots = hub.externalM3daRoots(),
            basemapExternalRoots = hub.externalBasemapRoots(),
        )
        val hkRow = storage.rows.single { it.region == LaunchStorageRegion.HONG_KONG }
        assertEquals(RegionalPackStatus.INSTALLED, hkRow.basemapStatus)
        assertEquals(RegionalPackStatus.INSTALLED, hkRow.sceneStatus)
        assertTrue(hkRow.isExternallyManaged)
        assertTrue(hkRow.totalBytes > 0L)
    }

    // MARK: 3. Multi-prefecture PAD pack resolves main + all parts in order

    @Test
    fun unifiedRegionalPadPack_forKansaiAndKyushu_resolvesAllPrefecturePartsAnd3DAssets() {
        val kansaiDir = stageRegionalPackDir(PlayRegionalAssetPack.KANSAI, landmarkName = "osaka-castle")
        val kyushuDir = stageRegionalPackDir(PlayRegionalAssetPack.KYUSHU, landmarkName = "kumamoto-castle")
        val fakePad = FakePlayAssetPackDeliverySource().apply {
            setInstalled(PlayRegionalAssetPack.KANSAI, kansaiDir)
            setInstalled(PlayRegionalAssetPack.KYUSHU, kyushuDir)
        }

        // Direct lookup via unified pack name key (`pack_kansai`) and via externalBasemapRoots().
        for (roots in listOf(mapOf("pack_kansai" to kansaiDir), fakePad.externalBasemapRoots())) {
            val kansai = RegionalBasemapPackLocator.resolve("jp-kansai", managedRoot = null, externalRoots = roots)
            assertFalse(kansai.isBundledTaiwan)
            assertEquals(5, kansai.partUrls.size)
            assertTrue(kansai.partUrls[0].endsWith("/mappacks/kansai-hyogo/basemap.pmtiles"))
            assertTrue(kansai.partUrls[1].endsWith("/mappacks/kansai-kyoto/basemap.pmtiles"))
            assertTrue(kansai.partUrls[4].endsWith("/mappacks/kansai-wakayama/basemap.pmtiles"))
            assertEquals(6, RegionalBasemapPackLocator.basemapFiles("jp-kansai", null, roots).size)
        }

        val kyushu = RegionalBasemapPackLocator.resolve("fukuoka", managedRoot = null, externalRoots = fakePad.externalBasemapRoots())
        assertFalse(kyushu.isBundledTaiwan)
        assertEquals(7, kyushu.partUrls.size)
        assertEquals(8, RegionalBasemapPackLocator.basemapFiles("fukuoka", null, fakePad.externalBasemapRoots()).size)

        val available = LaunchRegions.availableIds(
            basemapPackRoot = null,
            m3daPackRoot = null,
            externalBasemapRoots = fakePad.externalBasemapRoots(),
            externalM3daRoots = fakePad.externalM3daRoots(),
        )
        assertEquals(setOf("taiwan", "fukuoka", "jp-kansai"), available)
    }

    // MARK: 4. Coordinators directly support PAD (installed read, progress, cancel, corrupt pack)

    @Test
    fun coordinators_readInstalledPadDirectly_streamProgress_andForwardCancel() {
        val rovaDir = stageRegionalPackDir(PlayRegionalAssetPack.ROVANIEMI, landmarkName = "santa-village")
        val fakePad = FakePlayAssetPackDeliverySource()
        val m3daCoordinator = RegionalM3daPackCoordinator(
            manifestUrl = "",
            packRoot = sceneRoot,
            scope = scope,
            space = FakeSpace(),
            playAssetDelivery = fakePad,
        )
        val basemapCoordinator = RegionalBasemapPackCoordinator(
            manifestUrl = "",
            managedRoot = basemapRoot,
            scope = scope,
            space = FakeSpace(),
            playAssetDelivery = fakePad,
        )

        // Cancel forwards to Play Asset Delivery.
        assertTrue(m3daCoordinator.startInstall(RegionalM3daPack.ROVANIEMI))
        eventually { PlayRegionalAssetPack.ROVANIEMI in fakePad.fetchedPacks }
        fakePad.setStatus(PlayRegionalAssetPack.ROVANIEMI, PlayAssetPackStatus.Downloading(100L, 1000L))
        eventually { m3daCoordinator.state(RegionalM3daPack.ROVANIEMI).value is RegionalPackState.Downloading }
        assertTrue(m3daCoordinator.cancel(RegionalM3daPack.ROVANIEMI))
        assertEquals(
            RegionalPackState.Cancelled,
            runBlocking { withTimeout(10_000) { m3daCoordinator.state(RegionalM3daPack.ROVANIEMI).first { it == RegionalPackState.Cancelled } } },
        )
        assertTrue(PlayRegionalAssetPack.ROVANIEMI in fakePad.canceledPacks)

        // Already-installed PAD pack resolves directly without invoking fetch again.
        fakePad.fetchedPacks.clear()
        fakePad.setInstalled(PlayRegionalAssetPack.ROVANIEMI, rovaDir)
        assertEquals(File(rovaDir, "scene3d/rovaniemi_pack.m3da"), m3daCoordinator.resolveInstalledPack(RegionalM3daPack.ROVANIEMI))
        assertTrue(m3daCoordinator.startInstall(RegionalM3daPack.ROVANIEMI))
        val m3daEnd = runBlocking {
            withTimeout(10_000) { m3daCoordinator.state(RegionalM3daPack.ROVANIEMI).first { it is RegionalPackState.Installed } }
        }
        assertTrue(m3daEnd is RegionalPackState.Installed)
        assertTrue(basemapCoordinator.startInstall(RegionalBasemapMap.ROVANIEMI))
        val basemapEnd = runBlocking {
            withTimeout(10_000) { basemapCoordinator.state(RegionalBasemapMap.ROVANIEMI).first { it is RegionalBasemapDownloadState.Installed } }
        }
        assertTrue(basemapEnd is RegionalBasemapDownloadState.Installed)
        assertEquals(emptyList<PlayRegionalAssetPack>(), fakePad.fetchedPacks)
    }

    @Test
    fun completedPadPackWithCorruptOrMissingFiles_failsSafelyWithoutCrash() {
        val emptyDir = tempDir.newFolder("pad_empty")
        val fakePad = FakePlayAssetPackDeliverySource(
            onFetch = { fake, pack ->
                fake.setStatus(pack, PlayAssetPackStatus.Completed(emptyDir))
                true
            },
        )
        val m3daCoordinator = RegionalM3daPackCoordinator(
            manifestUrl = "",
            packRoot = sceneRoot,
            scope = scope,
            space = FakeSpace(),
            playAssetDelivery = fakePad,
        )
        assertTrue(m3daCoordinator.startInstall(RegionalM3daPack.HONG_KONG))
        val m3daFailed = runBlocking {
            withTimeout(10_000) { m3daCoordinator.state(RegionalM3daPack.HONG_KONG).first { it is RegionalPackState.Failed } }
        } as RegionalPackState.Failed
        assertEquals(RegionalPackInstallProblem.BAD_PACK, m3daFailed.problem)

        val basemapCoordinator = RegionalBasemapPackCoordinator(
            manifestUrl = "",
            managedRoot = basemapRoot,
            scope = scope,
            space = FakeSpace(),
            playAssetDelivery = fakePad,
        )
        assertTrue(basemapCoordinator.startInstall(RegionalBasemapMap.HONG_KONG))
        val basemapFailed = runBlocking {
            withTimeout(10_000) { basemapCoordinator.state(RegionalBasemapMap.HONG_KONG).first { it is RegionalBasemapDownloadState.Failed } }
        } as RegionalBasemapDownloadState.Failed
        assertEquals(RegionalBasemapInstallProblem.BAD_ARCHIVE, basemapFailed.problem)
    }

    // MARK: 5. Offline, non-Play, and error-code safe degradation

    @Test
    fun offlineAndNonPlayEnvironments_degradeSafely_andAllowRetry() {
        // 1) Completely unavailable PAD (e.g. Compose preview or device without Play Core).
        val unavailableHub = MapPackDownloadHub(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            scope = scope,
            sceneManifestUrl = null,
            basemapManifestUrl = null,
            playAssetDelivery = UnavailablePlayAssetPackDeliverySource,
        )
        assertFalse(unavailableHub.isDownloadEnabled)
        assertTrue(unavailableHub.offeredLayers().values.all { it.isEmpty() })
        assertFalse(unavailableHub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP))
        assertFalse(unavailableHub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        assertEquals(emptyMap<RegionalM3daPack, File>(), unavailableHub.externalM3daRoots())
        assertEquals(emptyMap<String, File>(), unavailableHub.externalBasemapRoots())

        // 2) Offline network error -> CONNECTION_LOST (retryable), then retry succeeds.
        val hkDir = stageRegionalPackDir(PlayRegionalAssetPack.HONG_KONG)
        val space = FakeSpace(available = 1L shl 32)
        var failMode: PlayAssetPackStatus? = PlayAssetPackStatus.Failed(PlayAssetPackError.NETWORK_UNAVAILABLE, errorCode = -6)
        val fakePad = FakePlayAssetPackDeliverySource(
            onFetch = { fake, pack ->
                val next = failMode ?: PlayAssetPackStatus.Completed(hkDir)
                fake.setStatus(pack, next)
                true
            },
        )
        val hub = MapPackDownloadHub(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            scope = scope,
            sceneManifestUrl = null,
            basemapManifestUrl = null,
            space = space,
            playAssetDelivery = fakePad,
        )

        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        val offlineState = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE]
            }
        }
        assertEquals(RegionDownloadUiState.Failed(PackDownloadErrorKind.CONNECTION_LOST), offlineState)
        assertTrue(offlineState.isRetryable)

        // 3) Sideloaded / Play Store unavailable -> NOT_OFFERED (non-retryable, no crash).
        failMode = PlayAssetPackStatus.Failed(PlayAssetPackError.PLAY_STORE_UNAVAILABLE, errorCode = -15)
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        val sideloadState = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE]
            }
        }
        assertEquals(RegionDownloadUiState.Failed(PackDownloadErrorKind.NOT_OFFERED), sideloadState)
        assertFalse(sideloadState.isRetryable)

        // 4) Insufficient storage with known pack size -> INSUFFICIENT_SPACE with required & available bytes.
        failMode = PlayAssetPackStatus.Failed(PlayAssetPackError.INSUFFICIENT_STORAGE, errorCode = -10, totalBytes = 120L shl 20)
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        val spaceState = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE]
            }
        }
        assertEquals(
            RegionDownloadUiState.Failed(PackDownloadErrorKind.INSUFFICIENT_SPACE, requiredBytes = 120L shl 20, availableBytes = 1L shl 32),
            spaceState,
        )

        // 5) Without a known pack size -> INSUFFICIENT_SPACE too, by the region's estimate (decision 2609; WRITE_FAILED before).
        failMode = PlayAssetPackStatus.Failed(PlayAssetPackError.INSUFFICIENT_STORAGE, errorCode = -10, totalBytes = null)
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        val unknownSpaceState = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE]
            }
        }
        assertEquals(
            RegionDownloadUiState.Failed(
                PackDownloadErrorKind.INSUFFICIENT_SPACE,
                requiredBytes = estimatedRegionBytes(PlayRegionalAssetPack.HONG_KONG),
                availableBytes = 1L shl 32,
            ),
            unknownSpaceState,
        )

        // 6) Retry once back online -> Installed.
        failMode = null
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        val recovered = runBlocking {
            withTimeout(10_000) {
                hub.states.first { !it.getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE].isUnderWay }
                    .getValue(LaunchStorageRegion.HONG_KONG)[MapPackLayer.SCENE]
            }
        }
        assertEquals(RegionDownloadUiState.Installed, recovered)
    }

    @Test
    fun errorCodeMapping_andThrowingDeliverySource_neverCrash() {
        assertEquals(PlayAssetPackError.PLAY_STORE_UNAVAILABLE, mapPlayAssetPackErrorCode(-1))
        assertEquals(PlayAssetPackError.PACK_UNAVAILABLE, mapPlayAssetPackErrorCode(-2))
        assertEquals(PlayAssetPackError.INVALID_REQUEST, mapPlayAssetPackErrorCode(-3))
        assertEquals(PlayAssetPackError.PACK_UNAVAILABLE, mapPlayAssetPackErrorCode(-4))
        assertEquals(PlayAssetPackError.API_NOT_AVAILABLE, mapPlayAssetPackErrorCode(-5))
        assertEquals(PlayAssetPackError.NETWORK_UNAVAILABLE, mapPlayAssetPackErrorCode(-6))
        assertEquals(PlayAssetPackError.ACCESS_DENIED, mapPlayAssetPackErrorCode(-7))
        assertEquals(PlayAssetPackError.INSUFFICIENT_STORAGE, mapPlayAssetPackErrorCode(-10))
        assertEquals(PlayAssetPackError.APP_NOT_OWNED, mapPlayAssetPackErrorCode(-13))
        assertEquals(PlayAssetPackError.PLAY_STORE_UNAVAILABLE, mapPlayAssetPackErrorCode(-15))
        assertEquals(PlayAssetPackError.INTERNAL_ERROR, mapPlayAssetPackErrorCode(-100))

        // Decision 2278: "no confirmation required" is no error; every other code still is, and so is none at all.
        assertEquals(PlayAssetPackStatus.Canceled, failedPlayStatus(PlayAssetPackError.INTERNAL_ERROR, errorCode = -14, totalBytes = 5L))
        for (code in listOf(-100, -15, -13, -10, -7, -6, -5, -4, -3, -2, -1, 0, null)) {
            assertEquals(
                PlayAssetPackStatus.Failed(PlayAssetPackError.INTERNAL_ERROR, errorCode = code, totalBytes = 5L),
                failedPlayStatus(PlayAssetPackError.INTERNAL_ERROR, errorCode = code, totalBytes = 5L),
            )
        }

        val throwing = object : PlayAssetPackDeliverySource {
            override fun packAssetsPath(pack: PlayRegionalAssetPack): File = error("boom")
            override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> = error("boom")
            override fun fetch(pack: PlayRegionalAssetPack): Boolean = error("boom")
            override fun cancel(pack: PlayRegionalAssetPack): Boolean = error("boom")
        }
        assertEquals(emptyMap<RegionalM3daPack, File>(), throwing.externalM3daRoots())
        assertEquals(emptyMap<String, File>(), throwing.externalBasemapRoots())
        assertNull(throwing.externalRootFor(RegionalM3daPack.HONG_KONG))
        assertEquals(
            setOf("taiwan"),
            LaunchRegions.availableIds(null, null, throwing.externalBasemapRoots(), throwing.externalM3daRoots()),
        )
    }
}
