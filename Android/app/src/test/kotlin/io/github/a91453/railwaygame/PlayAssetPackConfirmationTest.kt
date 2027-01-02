package io.github.a91453.railwaygame

import android.app.Activity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityOptionsCompat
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
import java.lang.reflect.Proxy
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2250: Play's `WAITING_FOR_WIFI` and `REQUIRES_USER_CONFIRMATION`
 * from a fake [AssetPackManager] through the real adapter, both coordinators
 * and the hub: said, asked with Play's own dialog, and gone on with, given up
 * or tried again; and a downloaded map removed by `removePack` alone.
 */
class PlayAssetPackConfirmationTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val scope = CoroutineScope(SupervisorJob())
    private val sceneRoot: File by lazy { RegionalM3daPackLocator.packRoot(temp.root) }
    private val basemapRoot: File by lazy { RegionalBasemapPackLocator.packRoot(temp.root) }
    private val play = FakeAssetPackManager()
    private val delivery = AndroidPlayAssetPackDeliverySource(play.manager).apply { confirmationLauncher = NoLauncher }

    @After
    fun tearDown() {
        scope.cancel()
    }

    // MARK: Fakes

    /** Over already, and told on the calling thread: Play's own tells on Android's main thread. */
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

    private class State(
        private val name: String,
        private val status: Int,
        private val bytes: Long,
        private val total: Long,
        private val error: Int = AssetPackErrorCode.NO_ERROR,
    ) : AssetPackState() {
        override fun name() = name
        override fun status() = status
        override fun errorCode() = error
        override fun bytesDownloaded() = bytes
        override fun totalBytesToDownload() = total
        override fun transferProgressPercentage() = 0
        override fun updateAvailability() = 0
        override fun availableVersionTag() = ""
        override fun installedVersionTag() = ""
    }

    private class Location(private val assets: File) : AssetPackLocation() {
        override fun assetsPath(): String = assets.path
        override fun path(): String = assets.parent!!
        override fun packStorageMethod() = 0
    }

    private class States(private val states: Map<String, AssetPackState>) : AssetPackStates() {
        override fun packStates() = states
        override fun totalBytes() = 0L
    }

    private object NoLauncher : ActivityResultLauncher<IntentSenderRequest>() {
        override val contract: ActivityResultContract<IntentSenderRequest, *> = ActivityResultContracts.StartIntentSenderForResult()
        override fun launch(input: IntentSenderRequest, options: ActivityOptionsCompat?) = Unit
        override fun unregister() = Unit
    }

    /** What the game asks of Play, and what Play says of its packs. */
    private class FakeAssetPackManager {
        val fetched = CopyOnWriteArrayList<String>()
        val cancelled = CopyOnWriteArrayList<String>()
        val removed = CopyOnWriteArrayList<String>()
        val dialogs = CopyOnWriteArrayList<Any?>()
        val installed = ConcurrentHashMap<String, File>()

        /** What a fetch is answered with. */
        @Volatile var onFetch = AssetPackStatus.PENDING

        /** Whether the dialog opens. */
        @Volatile var isDialogShown = true
        @Volatile var removalError: Exception? = null

        private lateinit var listener: AssetPackStateUpdateListener

        fun tell(pack: PlayRegionalAssetPack, status: Int, bytes: Long = 0L, total: Long = 0L) =
            listener.onStateUpdate(State(pack.packName, status, bytes, total))

        fun fail(pack: PlayRegionalAssetPack, error: Int) =
            listener.onStateUpdate(State(pack.packName, AssetPackStatus.FAILED, 0L, 0L, error))

        fun install(pack: PlayRegionalAssetPack, assets: File) {
            installed[pack.packName] = assets
            tell(pack, AssetPackStatus.COMPLETED)
        }

        private fun states(names: List<String>, status: Int) = States(names.associateWith { State(it, status, 0L, 0L) })

        val manager: AssetPackManager = Proxy.newProxyInstance(
            AssetPackManager::class.java.classLoader,
            arrayOf(AssetPackManager::class.java),
        ) { _, method, args ->
            @Suppress("UNCHECKED_CAST")
            when (method.name) {
                "registerListener" -> null.also { listener = args[0] as AssetPackStateUpdateListener }
                "unregisterListener" -> null
                "getPackLocation" -> installed[args[0]]?.let(::Location)
                "fetch" -> (args[0] as List<String>).let { names ->
                    fetched += names
                    DoneTask(states(names, onFetch))
                }
                "cancel" -> (args[0] as List<String>).let { names ->
                    cancelled += names
                    states(names, AssetPackStatus.CANCELED)
                }
                "removePack" -> {
                    removed += args[0] as String
                    if (removalError == null) installed.remove(args[0])
                    DoneTask<Void>(null, removalError)
                }
                "showConfirmationDialog" -> isDialogShown.also { dialogs += args[0] }
                else -> error(method.name)
            }
        } as AssetPackManager
    }

    private object Space : StorageSpaceProbe {
        override fun availableBytes(): Long = 1L shl 32
        override fun totalBytes(): Long = 64L shl 30
    }

    // MARK: Helpers

    private fun scenes() =
        RegionalM3daPackCoordinator(packRoot = sceneRoot, scope = scope, space = Space, playAssetDelivery = delivery)

    private fun basemaps() =
        RegionalBasemapPackCoordinator(managedRoot = basemapRoot, scope = scope, space = Space, playAssetDelivery = delivery)

    private fun hub(beforeConfirmation: () -> Unit = {}) = MapPackDownloadHub(
        sceneRoot = sceneRoot,
        basemapRoot = basemapRoot,
        scope = scope,
        space = Space,
        playAssetDelivery = delivery,
        beforeConfirmation = beforeConfirmation,
    )

    private fun <T> StateFlow<T>.await(wanted: (T) -> Boolean): T = runBlocking { withTimeout(10_000) { first(wanted) } }

    private fun MapPackDownloadHub.await(region: LaunchStorageRegion, layer: MapPackLayer, wanted: (RegionDownloadUiState) -> Boolean) =
        states.await { wanted(it.getValue(region)[layer]) }.getValue(region)[layer]

    private fun MapPackDownloadHub.awaitRemoval(region: LaunchStorageRegion) =
        removals.await { it.getValue(region) != RegionRemovalUiState.Removing }.getValue(region)

    /** [condition] may do something: it is not asked again once it held. */
    private fun eventually(condition: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        while (!condition()) {
            assertTrue(System.nanoTime() < deadline)
            Thread.sleep(1)
        }
    }

    /** A region's pack as Play unpacks it: 2D map, hills and 3D pack. */
    private fun assetsOf(pack: PlayRegionalAssetPack): File {
        val dir = temp.newFolder(pack.packName)
        File(dir, "scene3d/${pack.m3daPack.fileName}").apply { parentFile!!.mkdirs() }.writeBytes(M3daTestPacks.valid())
        for (folder in pack.basemapFolders) {
            File(dir, "mappacks/${folder.directory}/basemap.pmtiles").apply { parentFile!!.mkdirs() }
                .writeBytes("PMTiles".toByteArray(Charsets.US_ASCII) + 3 + ByteArray(400))
        }
        return dir
    }

    private fun bytesUnder(dir: File) = dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }

    private val reasons = mapOf(
        AssetPackStatus.WAITING_FOR_WIFI to PackConfirmationReason.WAITING_FOR_WIFI,
        AssetPackStatus.REQUIRES_USER_CONFIRMATION to PackConfirmationReason.PLAY_PERMISSION,
    )
    private val hongKong = PlayRegionalAssetPack.HONG_KONG

    // MARK: The 3D packs' coordinator

    @Test
    fun scenes_waitForThePlayer_andGoOnOnceTheyAccept() {
        for ((status, reason) in reasons) {
            play.onFetch = status
            play.dialogs.clear()
            val coordinator = scenes()
            val state = coordinator.state(RegionalM3daPack.HONG_KONG)
            assertFalse("nothing waits yet", coordinator.requestConfirmation(RegionalM3daPack.HONG_KONG))
            assertTrue(coordinator.startInstall(RegionalM3daPack.HONG_KONG))
            assertEquals(RegionalPackState.AwaitingConfirmation(reason), state.await { it is RegionalPackState.AwaitingConfirmation })
            // Never by itself: the player asks for it.
            assertEquals(0, play.dialogs.size)

            assertTrue(coordinator.requestConfirmation(RegionalM3daPack.HONG_KONG))
            assertEquals(listOf<Any?>(NoLauncher), play.dialogs)
            delivery.confirmationClosed()
            coordinator.confirmationAnswered(accepted = true)
            assertEquals(RegionalPackState.AwaitingConfirmation(reason), state.value)
            play.tell(hongKong, AssetPackStatus.PENDING)
            state.await { it == RegionalPackState.CheckingSpace }
            play.tell(hongKong, AssetPackStatus.DOWNLOADING, 10L, 100L)
            state.await { it == RegionalPackState.Downloading(10L, 100L) }
            play.install(hongKong, assetsOf(hongKong))
            assertTrue(state.await { it is RegionalPackState.Installed || it is RegionalPackState.Failed } is RegionalPackState.Installed)

            play.installed.clear()
            File(temp.root, hongKong.packName).deleteRecursively()
        }
    }

    @Test
    fun scenes_refusedOrNotAsked_areOver_andMayBeTriedAgain() {
        for (status in reasons.keys) {
            play.onFetch = status
            val coordinator = scenes()
            val state = coordinator.state(RegionalM3daPack.HONG_KONG)
            // Refused, or the dialog closed.
            assertTrue(coordinator.startInstall(RegionalM3daPack.HONG_KONG))
            state.await { it is RegionalPackState.AwaitingConfirmation }
            assertTrue(coordinator.requestConfirmation(RegionalM3daPack.HONG_KONG))
            delivery.confirmationClosed()
            coordinator.confirmationAnswered(accepted = false)
            state.await { it == RegionalPackState.Cancelled }
            assertTrue(hongKong.packName in play.cancelled)

            // The dialog does not open.
            assertTrue(coordinator.startInstall(RegionalM3daPack.HONG_KONG))
            state.await { it is RegionalPackState.AwaitingConfirmation }
            play.isDialogShown = false
            assertFalse(coordinator.requestConfirmation(RegionalM3daPack.HONG_KONG))
            assertEquals(
                RegionalPackState.Failed(RegionalPackInstallProblem.CONFIRMATION_UNAVAILABLE),
                state.await { it is RegionalPackState.Failed || it == RegionalPackState.Cancelled },
            )
            play.isDialogShown = true

            // Cancelled without asking.
            assertTrue(coordinator.startInstall(RegionalM3daPack.HONG_KONG))
            state.await { it is RegionalPackState.AwaitingConfirmation }
            assertTrue(coordinator.cancel(RegionalM3daPack.HONG_KONG))
            state.await { it == RegionalPackState.Cancelled }
        }
    }

    // MARK: The base maps' coordinator

    @Test
    fun basemaps_waitForThePlayer_andGoOnOnceTheyAccept() {
        for ((status, reason) in reasons) {
            play.onFetch = status
            play.dialogs.clear()
            val coordinator = basemaps()
            val state = coordinator.state(RegionalBasemapMap.HONG_KONG)
            assertFalse("nothing waits yet", coordinator.requestConfirmation(RegionalBasemapMap.HONG_KONG))
            assertTrue(coordinator.startInstall(RegionalBasemapMap.HONG_KONG))
            assertEquals(
                RegionalBasemapDownloadState.AwaitingConfirmation(reason),
                state.await { it is RegionalBasemapDownloadState.AwaitingConfirmation },
            )
            assertEquals(0, play.dialogs.size)

            assertTrue(coordinator.requestConfirmation(RegionalBasemapMap.HONG_KONG))
            assertEquals(listOf<Any?>(NoLauncher), play.dialogs)
            delivery.confirmationClosed()
            coordinator.confirmationAnswered(accepted = true)
            assertEquals(RegionalBasemapDownloadState.AwaitingConfirmation(reason), state.value)
            play.tell(hongKong, AssetPackStatus.PENDING)
            state.await { it == RegionalBasemapDownloadState.CheckingSpace }
            play.tell(hongKong, AssetPackStatus.DOWNLOADING, 10L, 100L)
            assertEquals(10L, (state.await { it is RegionalBasemapDownloadState.Downloading } as RegionalBasemapDownloadState.Downloading).bytesDownloaded)
            play.install(hongKong, assetsOf(hongKong))
            val end = state.await { it is RegionalBasemapDownloadState.Installed || it is RegionalBasemapDownloadState.Failed }
            assertTrue(end is RegionalBasemapDownloadState.Installed)

            play.installed.clear()
            File(temp.root, hongKong.packName).deleteRecursively()
        }
    }

    @Test
    fun basemaps_refusedOrNotAsked_areOver_andMayBeTriedAgain() {
        for (status in reasons.keys) {
            play.onFetch = status
            val coordinator = basemaps()
            val state = coordinator.state(RegionalBasemapMap.HONG_KONG)
            assertTrue(coordinator.startInstall(RegionalBasemapMap.HONG_KONG))
            state.await { it is RegionalBasemapDownloadState.AwaitingConfirmation }
            assertTrue(coordinator.requestConfirmation(RegionalBasemapMap.HONG_KONG))
            delivery.confirmationClosed()
            coordinator.confirmationAnswered(accepted = false)
            state.await { it == RegionalBasemapDownloadState.Cancelled }
            assertTrue(hongKong.packName in play.cancelled)

            assertTrue(coordinator.startInstall(RegionalBasemapMap.HONG_KONG))
            state.await { it is RegionalBasemapDownloadState.AwaitingConfirmation }
            play.isDialogShown = false
            assertFalse(coordinator.requestConfirmation(RegionalBasemapMap.HONG_KONG))
            assertEquals(
                RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.CONFIRMATION_UNAVAILABLE),
                state.await { it is RegionalBasemapDownloadState.Failed || it == RegionalBasemapDownloadState.Cancelled },
            )
            play.isDialogShown = true

            assertTrue(coordinator.startInstall(RegionalBasemapMap.HONG_KONG))
            state.await { it is RegionalBasemapDownloadState.AwaitingConfirmation }
            assertTrue(coordinator.cancel(RegionalBasemapMap.HONG_KONG))
            state.await { it == RegionalBasemapDownloadState.Cancelled }
        }
    }

    // MARK: The adapter

    @Test
    fun theDialog_needsAScreen_andOpensOnce() {
        delivery.confirmationLauncher = null
        assertFalse(delivery.showConfirmation())
        delivery.confirmationLauncher = NoLauncher
        assertTrue(delivery.showConfirmation())
        // A second tap while it is open.
        assertTrue(delivery.showConfirmation())
        assertEquals(1, play.dialogs.size)
        delivery.confirmationClosed()
        assertTrue(delivery.showConfirmation())
        assertEquals(2, play.dialogs.size)
        delivery.confirmationClosed()
        // One that did not open does not count as open.
        play.isDialogShown = false
        assertFalse(delivery.showConfirmation())
        play.isDialogShown = true
        assertTrue(delivery.showConfirmation())
        delivery.close()
        assertFalse(delivery.showConfirmation())
        assertFalse(UnavailablePlayAssetPackDeliverySource.showConfirmation())
    }

    /** Decision 2609: a pack on its way is joined, and its progress stays; one that waits for the player's word is asked for again. */
    @Test
    fun aFetchOfAPackOnItsWay_asksNothing_andWashesNothingAway() {
        assertTrue(delivery.fetch(hongKong))
        val onItsWay = listOf(
            AssetPackStatus.PENDING to PlayAssetPackStatus.Pending,
            AssetPackStatus.DOWNLOADING to PlayAssetPackStatus.Downloading(65L, 100L),
            AssetPackStatus.TRANSFERRING to PlayAssetPackStatus.Transferring,
            AssetPackStatus.WAITING_FOR_WIFI to PlayAssetPackStatus.WaitingForWifi,
        )
        for ((status, expected) in onItsWay) {
            play.tell(hongKong, status, 65L, 100L)
            assertTrue(delivery.fetch(hongKong))
            assertEquals(expected, delivery.status(hongKong).value)
        }
        assertEquals(1, play.fetched.size)
        for (status in listOf(AssetPackStatus.REQUIRES_USER_CONFIRMATION, AssetPackStatus.CANCELED, AssetPackStatus.NOT_INSTALLED)) {
            play.tell(hongKong, status)
            assertTrue(delivery.fetch(hongKong))
            assertEquals(PlayAssetPackStatus.Pending, delivery.status(hongKong).value)
        }
        play.fail(hongKong, AssetPackErrorCode.NETWORK_ERROR)
        assertTrue(delivery.fetch(hongKong))
        assertEquals(5, play.fetched.size)
    }

    @Test
    fun hub_secondLayerAt65Percent_keepsTheProgress() {
        val hub = hub()
        val region = LaunchStorageRegion.HONG_KONG
        assertTrue(hub.start(region, MapPackLayer.BASEMAP))
        eventually { play.fetched.size == 1 }
        play.tell(hongKong, AssetPackStatus.DOWNLOADING, 65L, 100L)
        val at65 = RegionDownloadUiState.Downloading(65L, 100L)
        hub.await(region, MapPackLayer.BASEMAP) { it == at65 }
        assertTrue(hub.start(region, MapPackLayer.SCENE))
        hub.await(region, MapPackLayer.SCENE) { it == at65 }
        assertEquals(at65, hub.state(region, MapPackLayer.BASEMAP))
        assertEquals(1, play.fetched.size)

        assertTrue(hub.cancel(region, MapPackLayer.SCENE))
        play.install(hongKong, assetsOf(hongKong))
        hub.await(region, MapPackLayer.BASEMAP) { it == RegionDownloadUiState.Installed }
        assertEquals(emptyList<String>(), play.cancelled)
    }

    // MARK: The hub, as the storage tab has it

    @Test
    fun hub_saysItWaits_withoutAProgressBar_andBothLayersGoOnTogether() {
        play.onFetch = AssetPackStatus.WAITING_FOR_WIFI
        var saves = 0
        val hub = hub { saves += 1 }
        val region = LaunchStorageRegion.HONG_KONG
        assertFalse(hub.confirm(region, MapPackLayer.BASEMAP))
        assertEquals(0, saves)
        for (layer in MapPackLayer.entries) assertTrue(hub.start(region, layer))
        val waiting = RegionDownloadUiState.AwaitingConfirmation(PackConfirmationReason.WAITING_FOR_WIFI)
        for (layer in MapPackLayer.entries) hub.await(region, layer) { it == waiting }
        assertNull(waiting.progress)
        assertTrue(waiting.isUnderWay && !waiting.isWriting && !waiting.isRetryable)
        // A cleanup need not wait for a player who may never answer.
        assertFalse(hub.isWriting)
        runBlocking { withTimeout(5_000) { hub.awaitWritten() } }

        assertTrue(hub.confirm(region, MapPackLayer.SCENE))
        assertEquals(1, saves)
        delivery.confirmationClosed()
        hub.confirmationAnswered(accepted = true)
        play.tell(hongKong, AssetPackStatus.PENDING)
        for (layer in MapPackLayer.entries) hub.await(region, layer) { it == RegionDownloadUiState.CheckingSpace }
        play.tell(hongKong, AssetPackStatus.DOWNLOADING, 10L, 100L)
        for (layer in MapPackLayer.entries) hub.await(region, layer) { it == RegionDownloadUiState.Downloading(10L, 100L) }
        // The connection to Wi-Fi is lost on the way.
        play.tell(hongKong, AssetPackStatus.WAITING_FOR_WIFI)
        for (layer in MapPackLayer.entries) hub.await(region, layer) { it == waiting }
        play.install(hongKong, assetsOf(hongKong))
        for (layer in MapPackLayer.entries) hub.await(region, layer) { it == RegionDownloadUiState.Installed }
    }

    @Test
    fun hub_refused_givesUpAllThatWaits_andTriesAgain() {
        play.onFetch = AssetPackStatus.REQUIRES_USER_CONFIRMATION
        val hub = hub()
        val asked = listOf(LaunchStorageRegion.HONG_KONG to MapPackLayer.BASEMAP, LaunchStorageRegion.ROVANIEMI to MapPackLayer.SCENE)
        for ((region, layer) in asked) assertTrue(hub.start(region, layer))
        for ((region, layer) in asked) hub.await(region, layer) { it is RegionDownloadUiState.AwaitingConfirmation }
        // One that is coming already is not Play's question.
        play.onFetch = AssetPackStatus.PENDING
        assertTrue(hub.start(LaunchStorageRegion.KANSAI, MapPackLayer.SCENE))
        eventually { PlayRegionalAssetPack.KANSAI.packName in play.fetched }
        play.tell(PlayRegionalAssetPack.KANSAI, AssetPackStatus.DOWNLOADING, 1L, 2L)
        hub.await(LaunchStorageRegion.KANSAI, MapPackLayer.SCENE) { it is RegionDownloadUiState.Downloading }

        assertTrue(hub.confirm(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP))
        delivery.confirmationClosed()
        hub.confirmationAnswered(accepted = false)
        for ((region, layer) in asked) assertTrue(hub.await(region, layer) { !it.isUnderWay }.isRetryable)
        assertTrue(hub.state(LaunchStorageRegion.KANSAI, MapPackLayer.SCENE) is RegionDownloadUiState.Downloading)

        play.onFetch = AssetPackStatus.REQUIRES_USER_CONFIRMATION
        eventually { hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) }
        hub.await(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) { it is RegionDownloadUiState.AwaitingConfirmation }
        play.isDialogShown = false
        assertFalse(hub.confirm(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP))
        val end = hub.await(LaunchStorageRegion.HONG_KONG, MapPackLayer.BASEMAP) { !it.isUnderWay }
        assertEquals(RegionDownloadUiState.Failed(PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE), end)
        assertTrue(end.isRetryable)
    }

    // MARK: Decision 2278: Play says there was nothing to confirm

    @Test
    fun confirmationNotRequired_isTheCodePlayDocuments() {
        assertEquals(AssetPackErrorCode.CONFIRMATION_NOT_REQUIRED, PLAY_CONFIRMATION_NOT_REQUIRED)
    }

    @Test
    fun confirmationNotRequired_isNoError_andNeitherLayerIsLeftWaiting() {
        val region = LaunchStorageRegion.HONG_KONG
        val ends = mapOf(
            AssetPackErrorCode.CONFIRMATION_NOT_REQUIRED to RegionDownloadUiState.Cancelled,
            // Any other code is an error as before, and says so.
            AssetPackErrorCode.NETWORK_ERROR to RegionDownloadUiState.Failed(PackDownloadErrorKind.CONNECTION_LOST),
        )
        for (status in reasons.keys) {
            for ((code, expected) in ends) {
                play.onFetch = status
                val hub = hub()
                for (layer in MapPackLayer.entries) assertTrue(hub.start(region, layer))
                // Once both wait, Play has answered both fetches: nothing older comes after what it says next.
                for (layer in MapPackLayer.entries) hub.await(region, layer) { it is RegionDownloadUiState.AwaitingConfirmation }
                play.fail(hongKong, code)
                for (layer in MapPackLayer.entries) {
                    val end = hub.await(region, layer) { !it.isUnderWay }
                    assertEquals(expected, end)
                    assertTrue(end.isRetryable)
                }
            }
        }
    }

    // MARK: Removing a map

    @Test
    fun remove_goesThroughPlay_tellsWhatIsFreed_andOffersTheMapAgain() {
        val region = LaunchStorageRegion.KANSAI
        val pack = PlayRegionalAssetPack.KANSAI
        val hub = hub()
        assertEquals(emptySet<LaunchStorageRegion>(), hub.removableRegions())
        assertTrue(hub.start(region, MapPackLayer.BASEMAP))
        eventually { pack.packName in play.fetched }
        val kansai = assetsOf(pack)
        play.install(pack, kansai)
        hub.await(region, MapPackLayer.BASEMAP) { it == RegionDownloadUiState.Installed }
        play.install(hongKong, assetsOf(hongKong))
        assertEquals(setOf(LaunchStorageRegion.HONG_KONG, region), hub.removableRegions())
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(region))
        eventually { hub.storageRefreshToken.value == 1 && hub.basemapReloadToken.value == 1 }

        // The last run is over a moment after its state says so.
        val bytes = bytesUnder(kansai)
        eventually { hub.remove(region) }
        assertEquals(RegionRemovalUiState.Removed(bytes), hub.awaitRemoval(region))
        assertEquals(listOf(pack.packName), play.removed)
        // Play deletes its files; the game touches none of them.
        assertEquals(bytes, bytesUnder(kansai))
        eventually { hub.storageRefreshToken.value == 2 && hub.basemapReloadToken.value == 2 && hub.scene3DReloadToken.value == 2 }
        assertEquals(PlayAssetPackStatus.NotInstalled, delivery.status(pack).value)
        assertEquals(setOf(LaunchStorageRegion.HONG_KONG), hub.removableRegions())
        assertEquals(RegionDownloads(), hub.states.value.getValue(region))
        assertEquals(MapPackLayer.entries.toSet(), hub.offeredLayers().getValue(region))
        assertEquals(
            setOf("taiwan", "hongKong"),
            LaunchRegions.availableIds(basemapRoot, sceneRoot, hub.externalBasemapRoots(), hub.externalM3daRoots()),
        )

        // Downloaded anew, how the removal went is old.
        assertTrue(hub.start(region, MapPackLayer.SCENE))
        assertEquals(RegionRemovalUiState.Idle, hub.removals.value.getValue(region))
    }

    @Test
    fun remove_thatPlayDoesNotDo_isSaid_andTheMapStays() {
        val pack = PlayRegionalAssetPack.ROVANIEMI
        play.install(pack, assetsOf(pack))
        val hub = hub()
        play.removalError = IllegalStateException("no")
        assertTrue(hub.remove(pack.launchRegion))
        assertEquals(RegionRemovalUiState.Failed, hub.awaitRemoval(pack.launchRegion))
        assertEquals(setOf(pack.launchRegion), hub.removableRegions())
        assertTrue(delivery.status(pack).value is PlayAssetPackStatus.Completed)
        // And again, once Play can.
        play.removalError = null
        assertTrue(hub.remove(pack.launchRegion))
        assertTrue(hub.awaitRemoval(pack.launchRegion) is RegionRemovalUiState.Removed)
        assertEquals(listOf(pack.packName, pack.packName), play.removed)
    }

    @Test
    fun remove_isNotForABuiltInMap_norOneBeingDownloaded_butForAPackWithNothingUsable() {
        val hub = hub()
        assertFalse(hub.remove(LaunchStorageRegion.TAIWAN))
        assertTrue(hub.start(LaunchStorageRegion.HONG_KONG, MapPackLayer.SCENE))
        assertFalse(hub.remove(LaunchStorageRegion.HONG_KONG))
        assertEquals(emptyList<String>(), play.removed)

        // Play says it is there, and nothing in it can be read: only removing it helps.
        play.install(PlayRegionalAssetPack.KYUSHU, temp.newFolder("empty"))
        assertEquals(setOf(LaunchStorageRegion.FUKUOKA), hub.removableRegions())
        assertTrue(hub.remove(LaunchStorageRegion.FUKUOKA))
        assertEquals(RegionRemovalUiState.Removed(0L), hub.awaitRemoval(LaunchStorageRegion.FUKUOKA))
        assertEquals(listOf("pack_kyushu"), play.removed)
    }

    @Test
    fun aFoldersOldName_isItsRegionsPack() {
        for (pack in PlayRegionalAssetPack.entries) {
            val names = pack.basemapFolders.map { it.padPackName } + pack.m3daPack.padPackName + pack.packName
            for (name in names) assertEquals(name, pack, PlayRegionalAssetPack.ofStoredName(name))
        }
        for (name in listOf("scene3d_taipei", "mappack_taiwan", "")) assertNull(name, PlayRegionalAssetPack.ofStoredName(name))
    }
}
