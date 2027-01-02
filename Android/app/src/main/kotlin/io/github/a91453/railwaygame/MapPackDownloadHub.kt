package io.github.a91453.railwaygame

import androidx.annotation.StringRes
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLConnection
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.asContextElement
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch

// Decision 2007: the storage tab's one way to decision 1996's 3D packs and
// decision 2005's base maps. Nothing of Android but StatFs, by default, for the
// free space, and the texts' numbers.

/** What of a launch map is downloaded by itself. */
enum class MapPackLayer { BASEMAP, SCENE }

/** Why a download failed, as far as it matters to the player. */
enum class PackDownloadErrorKind(
    /** Whether asking again may help, once the player has done what the text says. */
    val isRetryable: Boolean = true,
) {
    INSUFFICIENT_SPACE,
    CONNECTION_LOST,
    /** The host's own mistake: an address or a list that leads nowhere. */
    LINK_BROKEN,
    CHECK_FAILED,
    SERVER_BUSY,
    WRITE_FAILED,
    /** Decision 2250: the store's own question could not be put to the player. */
    CONFIRMATION_UNAVAILABLE,
    NOT_OFFERED(isRetryable = false),
    BUILT_IN(isRetryable = false),
    ALREADY_RUNNING(isRetryable = false),
    CANCELLED,
}

/** The text of [this]; [PackDownloadErrorKind.INSUFFICIENT_SPACE]'s takes what is needed and what is free ([formatStorageBytes]). */
@get:StringRes
val PackDownloadErrorKind.messageRes: Int
    get() = when (this) {
        PackDownloadErrorKind.INSUFFICIENT_SPACE -> R.string.storage_download_error_space_fmt
        PackDownloadErrorKind.CONNECTION_LOST -> R.string.storage_download_error_connection
        PackDownloadErrorKind.LINK_BROKEN -> R.string.storage_download_error_link
        PackDownloadErrorKind.CHECK_FAILED -> R.string.storage_download_error_check
        PackDownloadErrorKind.SERVER_BUSY -> R.string.storage_download_error_busy
        PackDownloadErrorKind.WRITE_FAILED -> R.string.storage_download_error_write
        PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE -> R.string.storage_download_error_confirm
        PackDownloadErrorKind.NOT_OFFERED -> R.string.storage_download_error_not_offered
        PackDownloadErrorKind.BUILT_IN -> R.string.storage_download_error_built_in
        PackDownloadErrorKind.ALREADY_RUNNING -> R.string.storage_download_error_running
        PackDownloadErrorKind.CANCELLED -> R.string.storage_download_cancelled
    }

/** [httpStatus] tells a host that is busy from an address that is wrong. */
internal fun RegionalPackInstallProblem.errorKind(httpStatus: Int? = null): PackDownloadErrorKind = when (this) {
    RegionalPackInstallProblem.BUNDLED_IN_APK -> PackDownloadErrorKind.BUILT_IN
    RegionalPackInstallProblem.ALREADY_INSTALLING -> PackDownloadErrorKind.ALREADY_RUNNING
    RegionalPackInstallProblem.CANCELLED -> PackDownloadErrorKind.CANCELLED
    RegionalPackInstallProblem.NETWORK -> PackDownloadErrorKind.CONNECTION_LOST
    RegionalPackInstallProblem.HTTP_STATUS -> httpErrorKind(httpStatus)
    RegionalPackInstallProblem.URL_NOT_ALLOWED,
    RegionalPackInstallProblem.BAD_ENTRY,
    RegionalPackInstallProblem.BAD_MANIFEST,
    RegionalPackInstallProblem.TOO_MANY_REDIRECTS,
    RegionalPackInstallProblem.REDIRECT_LOOP,
    RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED,
    -> PackDownloadErrorKind.LINK_BROKEN
    RegionalPackInstallProblem.TOO_LARGE,
    RegionalPackInstallProblem.WRONG_SIZE,
    RegionalPackInstallProblem.WRONG_SHA256,
    RegionalPackInstallProblem.BAD_PACK,
    RegionalPackInstallProblem.BAD_ANCHORS,
    -> PackDownloadErrorKind.CHECK_FAILED
    RegionalPackInstallProblem.STORAGE -> PackDownloadErrorKind.WRITE_FAILED
    RegionalPackInstallProblem.INSUFFICIENT_SPACE -> PackDownloadErrorKind.INSUFFICIENT_SPACE
    RegionalPackInstallProblem.NOT_IN_MANIFEST -> PackDownloadErrorKind.NOT_OFFERED
    RegionalPackInstallProblem.CONFIRMATION_UNAVAILABLE -> PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE
}

internal fun RegionalBasemapInstallProblem.errorKind(httpStatus: Int? = null): PackDownloadErrorKind = when (this) {
    RegionalBasemapInstallProblem.BUNDLED_IN_APK -> PackDownloadErrorKind.BUILT_IN
    RegionalBasemapInstallProblem.ALREADY_INSTALLING -> PackDownloadErrorKind.ALREADY_RUNNING
    RegionalBasemapInstallProblem.CANCELLED -> PackDownloadErrorKind.CANCELLED
    RegionalBasemapInstallProblem.NETWORK -> PackDownloadErrorKind.CONNECTION_LOST
    RegionalBasemapInstallProblem.HTTP_STATUS -> httpErrorKind(httpStatus)
    RegionalBasemapInstallProblem.URL_NOT_ALLOWED,
    RegionalBasemapInstallProblem.BAD_ENTRY,
    RegionalBasemapInstallProblem.BAD_MANIFEST,
    RegionalBasemapInstallProblem.TOO_MANY_REDIRECTS,
    RegionalBasemapInstallProblem.REDIRECT_LOOP,
    RegionalBasemapInstallProblem.REDIRECT_NOT_ALLOWED,
    -> PackDownloadErrorKind.LINK_BROKEN
    RegionalBasemapInstallProblem.TOO_LARGE,
    RegionalBasemapInstallProblem.WRONG_SIZE,
    RegionalBasemapInstallProblem.WRONG_SHA256,
    RegionalBasemapInstallProblem.BAD_ARCHIVE,
    -> PackDownloadErrorKind.CHECK_FAILED
    RegionalBasemapInstallProblem.STORAGE -> PackDownloadErrorKind.WRITE_FAILED
    RegionalBasemapInstallProblem.INSUFFICIENT_SPACE -> PackDownloadErrorKind.INSUFFICIENT_SPACE
    RegionalBasemapInstallProblem.NOT_IN_MANIFEST,
    RegionalBasemapInstallProblem.UNKNOWN_FOLDER,
    -> PackDownloadErrorKind.NOT_OFFERED
    RegionalBasemapInstallProblem.CONFIRMATION_UNAVAILABLE -> PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE
}

/** 408, 425, 429 and the 500s pass by themselves; any other answer is the address's fault. */
private fun httpErrorKind(status: Int?): PackDownloadErrorKind =
    if (status == null || status == 408 || status == 425 || status == 429 || status >= 500) {
        PackDownloadErrorKind.SERVER_BUSY
    } else {
        PackDownloadErrorKind.LINK_BROKEN
    }

/**
 * One layer of one map's download, however many files and packs it is made of.
 * What lies on the disk is [MapPackStorageAdvisor]'s to say.
 */
sealed interface RegionDownloadUiState {
    data object Idle : RegionDownloadUiState

    /** Asked for, and no byte here yet: what is offered and the free space are being looked at. */
    data object CheckingSpace : RegionDownloadUiState

    /**
     * Decision 2250: nothing comes until the player has a say ([MapPackDownloadHub.confirm]) or
     * gives it up; with [PackConfirmationReason.WAITING_FOR_WIFI], or until there is Wi-Fi.
     */
    data class AwaitingConfirmation(val reason: PackConfirmationReason) : RegionDownloadUiState

    /** Of part [activePartIndex] (from 0) of [totalParts] alone; [totalBytes] is negative while it is not known. */
    data class Downloading(
        val bytesDownloaded: Long,
        val totalBytes: Long,
        val activePartIndex: Int = 0,
        val totalParts: Int = 1,
    ) : RegionDownloadUiState

    /** Every byte of that part is here: the last checks. */
    data class Verifying(val activePartIndex: Int = 0, val totalParts: Int = 1) : RegionDownloadUiState

    data object Installed : RegionDownloadUiState

    /** The map can be drawn, without [failedFolderCount] of its parts; [reason] is the first one's. */
    data class PartiallyInstalled(val failedFolderCount: Int, val reason: Failed) : RegionDownloadUiState

    data object Cancelled : RegionDownloadUiState

    data class Failed(
        val problemKind: PackDownloadErrorKind,
        /** With [PackDownloadErrorKind.INSUFFICIENT_SPACE]: all that must be free. More than [availableBytes], unless it was Play that refused (decision 2609). */
        val requiredBytes: Long? = null,
        val availableBytes: Long? = null,
    ) : RegionDownloadUiState

    /** Whether it can be cancelled, and not begun again. */
    val isUnderWay: Boolean get() = isWriting || this is AwaitingConfirmation

    /** Whether files may be coming to the disk now. */
    val isWriting: Boolean get() = this is CheckingSpace || this is Downloading || this is Verifying

    /** Whether to offer the download again beside how it ended. */
    val isRetryable: Boolean
        get() = when (this) {
            Cancelled -> true
            is Failed -> problemKind.isRetryable
            is PartiallyInstalled -> reason.problemKind.isRetryable
            else -> false
        }

    /** How far the whole download is, 0 to 1, each part counted alike; `null` when there is nothing to tell it by. */
    val progress: Float?
        get() = when (this) {
            CheckingSpace -> 0f
            is Downloading -> when {
                totalBytes > 0L -> (activePartIndex + (bytesDownloaded.toFloat() / totalBytes).coerceIn(0f, 1f)) / totalParts
                totalParts > 1 -> activePartIndex.toFloat() / totalParts
                else -> null
            }
            is Verifying -> (activePartIndex + 1f) / totalParts
            else -> null
        }
}

/** Both layers of one launch map. */
data class RegionDownloads(
    val basemap: RegionDownloadUiState = RegionDownloadUiState.Idle,
    val scene: RegionDownloadUiState = RegionDownloadUiState.Idle,
) {
    operator fun get(layer: MapPackLayer): RegionDownloadUiState = when (layer) {
        MapPackLayer.BASEMAP -> basemap
        MapPackLayer.SCENE -> scene
    }

    internal fun with(layer: MapPackLayer, state: RegionDownloadUiState): RegionDownloads = when (layer) {
        MapPackLayer.BASEMAP -> copy(basemap = state)
        MapPackLayer.SCENE -> copy(scene = state)
    }
}

/** Decision 2250: how taking a downloaded map off the device goes, or went. */
sealed interface RegionRemovalUiState {
    data object Idle : RegionRemovalUiState

    data object Removing : RegionRemovalUiState

    data class Removed(val freedBytes: Long) : RegionRemovalUiState

    data object Failed : RegionRemovalUiState
}

/**
 * Decision 2510: outcome of removing damaged/pending Play Asset Delivery packs
 * during global storage cleanup.
 */
data class PadCleanupResult(
    val removedPacks: List<PlayRegionalAssetPack> = emptyList(),
    val failedPacks: List<PlayRegionalAssetPack> = emptyList(),
    val skippedPacks: List<PlayRegionalAssetPack> = emptyList(),
    val freedBytes: Long = 0L,
) {
    val removedCount: Int get() = removedPacks.size
    val failedCount: Int get() = failedPacks.size
    val skippedCount: Int get() = skippedPacks.size
    val attemptedCount: Int get() = removedCount + failedCount
}

/**
 * Decision 2510: combined outcome of a global storage cleanup across local
 * remnant files and damaged Play Asset Delivery packs.
 */
data class GlobalCleanupSummary(
    val freedBytes: Long,
    val cleanedLocalCount: Int = 0,
    val failedLocalCount: Int = 0,
    val removedPadCount: Int = 0,
    val failedPadCount: Int = 0,
    val skippedPadCount: Int = 0,
) {
    val cleanedCount: Int get() = cleanedLocalCount + removedPadCount
    val failedCount: Int get() = failedLocalCount + failedPadCount
    val hasFailures: Boolean get() = failedCount > 0
    val hasSkippedOnly: Boolean get() = cleanedCount == 0 && failedCount == 0 && skippedPadCount > 0
}

/** What the storage tab is given to show downloads and to start and cancel them; there is none where nothing can be downloaded. */
class MapPackDownloadControls(
    val states: StateFlow<Map<LaunchStorageRegion, RegionDownloads>>,
    /** The layers with something still to download, as last read from the disk. */
    val offered: Map<LaunchStorageRegion, Set<MapPackLayer>>,
    val onStart: (LaunchStorageRegion, MapPackLayer) -> Unit,
    val onCancel: (LaunchStorageRegion, MapPackLayer) -> Unit,
    /** Decision 2250: the player is ready for the store's own question about a download that waits for it. */
    val onConfirm: (LaunchStorageRegion, MapPackLayer) -> Unit,
    /** The maps the store has put on the device, as last read from the disk. */
    val removable: Set<LaunchStorageRegion>,
    val removals: StateFlow<Map<LaunchStorageRegion, RegionRemovalUiState>>,
    val onRemove: (LaunchStorageRegion) -> Unit,
)

/**
 * Decision 2568: the connections one fetch of a list has open, so that another
 * thread can break them off: a thread that reads one does not see that its
 * coroutine was cancelled until the host says something more.
 */
internal class PackListRequest {
    private val open = ArrayList<HttpURLConnection>()
    private var isBrokenOff = false

    private fun opened(connection: HttpURLConnection) {
        synchronized(open) {
            if (!isBrokenOff) {
                open += connection
                return
            }
        }
        // A redirect followed after the player cancelled.
        throw PackFetchException(RegionalPackInstallProblem.CANCELLED)
    }

    /** Ends what is being read, and lets nothing more be asked. Not for the main thread: it closes sockets. */
    fun breakOff() {
        val left = synchronized(open) {
            isBrokenOff = true
            open.toList().also { open.clear() }
        }
        for (connection in left) connection.disconnect()
    }

    companion object {
        /** The fetch that the work on this thread is for; none for a pack's own file, which its coordinator cancels. */
        val current = ThreadLocal<PackListRequest?>()

        /** [connection], known to the fetch it is for. */
        fun track(connection: URLConnection): URLConnection {
            (connection as? HttpURLConnection)?.let { current.get()?.opened(it) }
            return connection
        }
    }
}

/**
 * Decision 2007: the downloads of the launch maps, 2D and 3D, for the storage
 * tab to start, follow and cancel. Make one for the app, as its two coordinators
 * ask; they have one [ledger], so that the two layers together cannot fill the
 * disk. A layer whose list has no address, or one [isAllowedPackUrl] does not
 * allow, cannot be downloaded: nothing is made for it and nothing asked. May be
 * called from any thread. The downloads end when [scope] does.
 *
 * A layer's packs come one after another, and only those not whole on the disk:
 * so trying again fetches what is missing alone. The list is fetched anew each
 * time, for a host that has mended it.
 *
 * Decision 2250: a map the store has put on the device is taken off it with
 * [remove]. [beforeConfirmation] is told just before the store's own dialog
 * opens, which may end in the game being updated and started again.
 */
class MapPackDownloadHub internal constructor(
    private val sceneRoot: File,
    private val basemapRoot: File,
    private val scope: CoroutineScope,
    sceneManifestUrl: String? = null,
    basemapManifestUrl: String? = null,
    space: StorageSpaceProbe = StatFsStorageSpaceProbe(basemapRoot),
    transport: PackHttpTransport = RegionalPackTransport(HttpsPackTransport { url: URL -> PackListRequest.track(url.openConnection()) }),
    headroomBytes: Long = RegionalM3daPackCoordinator.HEADROOM_BYTES,
    ledger: PackSpaceReservationLedger = PackSpaceReservationLedger(),
    private val playAssetDelivery: PlayAssetPackDeliverySource? = null,
    private val beforeConfirmation: () -> Unit = {},
) {
    /** One layer of one map, from the player's tap to its end. */
    private class Run {
        /** Read and set holding [runs]. */
        var isCancelled = false

        /**
         * Cancels the list or the pack being fetched; with `true`, not the store's download of it.
         * Read holding [runs], called without: it may wait for the store (decision 2609).
         */
        var cancelPack: (keepsStoreDownload: Boolean) -> Unit = {}
    }

    private data class Key(val region: LaunchStorageRegion, val layer: MapPackLayer)

    private val sceneReloads = MutableStateFlow(0)
    private val basemapReloads = MutableStateFlow(0)
    private val storageRefreshes = MutableStateFlow(0)

    /** Goes up with each 3D pack put in its place: an open 3D map reads its trains and landmarks anew. */
    val scene3DReloadToken: StateFlow<Int> = sceneReloads.asStateFlow()

    /**
     * Goes up with each 2D download that put anything in its place, whichever map's, and with
     * [basemapFilesRemoved]: an open 2D map and the network overview look at their own files anew
     * (decision 2012), and draw again only when those have changed.
     */
    val basemapReloadToken: StateFlow<Int> = basemapReloads.asStateFlow()

    /** Goes up with either: what was read of the packs on the disk is old. */
    val storageRefreshToken: StateFlow<Int> = storageRefreshes.asStateFlow()

    private val validSceneUrl: String? = sceneManifestUrl?.takeIf(::isAllowedPackUrl)
    private val validBasemapUrl: String? = basemapManifestUrl?.takeIf(::isAllowedPackUrl)
    private val isPadActive: Boolean get() = playAssetDelivery?.isAvailable == true

    /** External 3D pack roots installed via Google Play Asset Delivery. */
    fun externalM3daRoots(): Map<RegionalM3daPack, File> = playAssetDelivery?.externalM3daRoots().orEmpty()

    /** External 2D basemap roots installed via Google Play Asset Delivery. */
    fun externalBasemapRoots(): Map<String, File> = playAssetDelivery?.externalBasemapRoots().orEmpty()

    private val scenes: RegionalM3daPackCoordinator? = if (validSceneUrl != null || isPadActive) {
        RegionalM3daPackCoordinator(
            validSceneUrl.orEmpty(),
            sceneRoot,
            scope,
            space,
            transport,
            headroomBytes,
            ledger,
            playAssetDelivery,
        ) { installedPack ->
            sceneReloads.update { it + 1 }
            // Decision 2232: a unified PAD regional pack carries both 3D and 2D assets together.
            val regional = PlayRegionalAssetPack.ofM3daPack(installedPack)
            if (regional != null && playAssetDelivery?.packAssetsPath(regional) != null) {
                val main = regional.basemapMap.main
                if (main != null && RegionalBasemapPackLocator.resolveFile(
                        main,
                        RegionalBasemapPackLocator.BASEMAP_FILE,
                        managedRoot = null,
                        externalRoots = playAssetDelivery.externalBasemapRoots(),
                    ) != null
                ) {
                    basemapReloads.update { it + 1 }
                }
            }
            storageRefreshes.update { it + 1 }
        }
    } else {
        null
    }

    private val basemaps: RegionalBasemapPackCoordinator? = if (validBasemapUrl != null || isPadActive) {
        RegionalBasemapPackCoordinator(
            validBasemapUrl.orEmpty(),
            basemapRoot,
            scope,
            space,
            transport,
            headroomBytes,
            ledger,
            playAssetDelivery,
        ) { installedMap, _ ->
            basemapReloads.update { it + 1 }
            // Decision 2232: a unified PAD regional pack carries both 2D and 3D assets together.
            val regional = PlayRegionalAssetPack.ofBasemapMap(installedMap)
            val assetsPath = regional?.let { playAssetDelivery?.packAssetsPath(it) }
            if (regional != null && assetsPath != null &&
                RegionalM3daPackLocator.resolveExternalPackFile(regional.m3daPack, assetsPath) != null
            ) {
                sceneReloads.update { it + 1 }
            }
            storageRefreshes.update { it + 1 }
        }
    } else {
        null
    }

    private val allStates = MutableStateFlow(LaunchStorageRegion.entries.associateWith { RegionDownloads() })
    val states: StateFlow<Map<LaunchStorageRegion, RegionDownloads>> = allStates.asStateFlow()

    private val allRemovals =
        MutableStateFlow<Map<LaunchStorageRegion, RegionRemovalUiState>>(LaunchStorageRegion.entries.associateWith { RegionRemovalUiState.Idle })

    /** Decision 2250: how each map's [remove] goes, or how the last one went until a new download of the map. */
    val removals: StateFlow<Map<LaunchStorageRegion, RegionRemovalUiState>> = allRemovals.asStateFlow()

    /** The last run of each layer, until it is over. Held whenever [allStates] is set, so an old run never speaks over a new one. */
    private val runs = HashMap<Key, Run>()

    /** Decision 2609: the cancels of each map still being carried out. A new download waits for them, or they could end it. Held as [runs]. */
    private val cancels = HashMap<LaunchStorageRegion, Job>()

    /** Whether anything can be downloaded at all. Where not, the storage tab is as it was. */
    val isDownloadEnabled: Boolean get() = scenes != null || basemaps != null

    /** Whether files are being written, by a download just cancelled too; not by one that waits for the player. */
    val isWriting: Boolean
        get() = RegionalM3daPack.entries.any { scenes?.state(it)?.value?.isWriting == true } ||
            RegionalBasemapMap.entries.any { basemaps?.state(it)?.value?.isWriting == true }

    /** Until none is: before that a cleanup would take away what a download is writing. */
    suspend fun awaitWritten() {
        while (isWriting) {
            for (pack in RegionalM3daPack.entries) scenes?.state(pack)?.first { !it.isWriting }
            for (map in RegionalBasemapMap.entries) basemaps?.state(map)?.first { !it.isWriting }
        }
    }

    /** Decision 2012: 2D files were taken off the disk, by the storage tab's cleanup and not by a download. */
    fun basemapFilesRemoved() {
        basemapReloads.update { it + 1 }
        storageRefreshes.update { it + 1 }
    }

    /** Decision 2510: 3D files were taken off the disk, by the storage tab's cleanup and not by a download. */
    fun sceneFilesRemoved() {
        sceneReloads.update { it + 1 }
        storageRefreshes.update { it + 1 }
    }

    fun state(region: LaunchStorageRegion, layer: MapPackLayer): RegionDownloadUiState = states.value.getValue(region)[layer]

    /** The layers that can be downloaded and are not whole on the disk. Reads it: call off the main thread. */
    fun offeredLayers(): Map<LaunchStorageRegion, Set<MapPackLayer>> = LaunchStorageRegion.entries.associateWith { region ->
        buildSet {
            if (basemaps != null && canDownloadBasemap(region) && missingFolders(region).isNotEmpty()) add(MapPackLayer.BASEMAP)
            if (scenes != null && canDownloadScene(region) && missingPacks(region).isNotEmpty()) add(MapPackLayer.SCENE)
        }
    }

    private fun isPadBacked(region: LaunchStorageRegion): Boolean =
        isPadActive && PlayRegionalAssetPack.ofLaunchRegion(region) != null

    private fun canDownloadBasemap(region: LaunchStorageRegion): Boolean =
        !region.basemap.isBundledInApk && (validBasemapUrl != null || isPadBacked(region))

    private fun canDownloadScene(region: LaunchStorageRegion): Boolean =
        validSceneUrl != null || isPadBacked(region)

    /**
     * Downloads what [layer] of [region] has not whole on the disk. `false`, and
     * nothing changed, when it is under way, built in, cannot be downloaded, or the map is being removed.
     * One cancelled a moment ago may be started again: it waits for the old one's end.
     */
    fun start(region: LaunchStorageRegion, layer: MapPackLayer): Boolean {
        val key = Key(region, layer)
        val run = Run()
        val download: suspend () -> RegionDownloadUiState = when (layer) {
            MapPackLayer.BASEMAP -> {
                val coordinator = basemaps?.takeIf { canDownloadBasemap(region) } ?: return false
                suspend { downloadBasemap(coordinator, key, run) }
            }
            MapPackLayer.SCENE -> {
                val coordinator = scenes?.takeIf { canDownloadScene(region) } ?: return false
                suspend { downloadScenes(coordinator, key, run) }
            }
        }
        val before = synchronized(runs) {
            if (runs[key]?.isCancelled == false || allRemovals.value[region] == RegionRemovalUiState.Removing) return false
            runs[key] = run
            setRemoval(region, RegionRemovalUiState.Idle)
            set(key, RegionDownloadUiState.CheckingSpace)
            cancels[region]
        }
        scope.launch(Dispatchers.IO) {
            before?.join()
            finish(key, run, download())
        }
            // One whose scope is over never gets to its own end.
            .invokeOnCompletion { finish(key, run, RegionDownloadUiState.Cancelled) }
        return true
    }

    /**
     * Cancels [layer] of [region], and no other; `false` when it is not under way.
     * The state says so at once, though a silent host may keep the download from
     * ending for 30 seconds more. One already being put in its place ends as installed.
     * Decision 2568: while the list is being fetched, that ends at once and its connection is closed.
     *
     * Decision 2609: never waits for the store, so it may be called on the main thread. The store
     * brings both layers in one pack: while the other one is still wanted, only [layer] stops
     * following it, and the store's download goes on.
     */
    fun cancel(region: LaunchStorageRegion, layer: MapPackLayer): Boolean {
        val key = Key(region, layer)
        synchronized(runs) {
            val run = runs[key]?.takeIf { !it.isCancelled } ?: return false
            run.isCancelled = true
            set(key, RegionDownloadUiState.Cancelled)
            val isStillWanted = isPadBacked(region) && runs.any { (other, it) -> other.region == region && !it.isCancelled }
            val cancelPack = run.cancelPack
            carryOutLocked(listOf(region)) { cancelPack(isStillWanted) }
        }
        return true
    }

    /** Does [work], which cancels downloads of [regions], off this thread and after the cancels before it. Call holding [runs]. */
    private fun carryOutLocked(regions: List<LaunchStorageRegion>, work: () -> Unit) {
        val before = regions.mapNotNull { cancels[it] }
        val job = scope.launch(Dispatchers.IO) {
            before.joinAll()
            work()
        }
        for (region in regions) cancels[region] = job
        job.invokeOnCompletion { synchronized(runs) { for (region in regions) cancels.remove(region, job) } }
    }

    // MARK: Decision 2250: the player's word, and removing a map

    /**
     * Opens the store's own dialog for [layer] of [region], which waits for the player. It asks
     * about every download that waits, so its answer goes to [confirmationAnswered]. `false`
     * when that layer does not wait, or when the dialog could not be opened: the state then
     * says so, and the download may be tried again. Call on the main thread.
     */
    fun confirm(region: LaunchStorageRegion, layer: MapPackLayer): Boolean {
        if (state(region, layer) !is RegionDownloadUiState.AwaitingConfirmation) return false
        val pack = PlayRegionalAssetPack.ofLaunchRegion(region) ?: return false
        beforeConfirmation()
        return when (layer) {
            MapPackLayer.BASEMAP -> basemaps?.requestConfirmation(pack.basemapMap)
            MapPackLayer.SCENE -> scenes?.requestConfirmation(pack.m3daPack)
        } ?: false
    }

    /** What the player answered in the store's dialog: refused or closed, all that still waits is cancelled and may be tried again. */
    fun confirmationAnswered(accepted: Boolean) {
        if (accepted) return
        synchronized(runs) {
            // Decision 2609: told on the main thread, and the store answers a cancel only after a while.
            carryOutLocked(PlayRegionalAssetPack.entries.map { it.launchRegion }) {
                basemaps?.confirmationAnswered(accepted = false)
                scenes?.confirmationAnswered(accepted = false)
            }
        }
    }

    /** The store's packs to take away for [regions], as [planCombinedCleanup] names them; no other map's. */
    private fun storePacksOf(regions: Set<LaunchStorageRegion>): List<PlayRegionalAssetPack> =
        MapPackStorageAdvisor.planCombinedCleanup(sceneRoot, basemapRoot, externalM3daRoots(), externalBasemapRoots(), regions)
            .padPacksToRemove.mapNotNull(PlayRegionalAssetPack::ofPackName).filter { it.launchRegion in regions }

    /** The maps the store has put on the device, whole or not. Reads the disk: call off the main thread. */
    fun removableRegions(): Set<LaunchStorageRegion> =
        if (isPadActive) storePacksOf(LaunchStorageRegion.entries.toSet()).mapTo(LinkedHashSet()) { it.launchRegion } else emptySet()

    /**
     * Decision 2510: shared removal guard for both single-region [remove] and
     * global [cleanupPadPacks]. Never removes the region currently being played,
     * one with an active/pending download, or one already being removed.
     * Must be called while holding [runs].
     */
    private fun isRemovalBlockedLocked(
        region: LaunchStorageRegion,
        pack: PlayRegionalAssetPack,
        activeRegion: LaunchStorageRegion?,
    ): Boolean {
        if (region == activeRegion) return true
        if (runs.keys.any { it.region == region }) return true
        if (allRemovals.value[region] == RegionRemovalUiState.Removing) return true
        val uiState = allStates.value[region]
        if (uiState != null && (uiState.basemap.isUnderWay || uiState.scene.isUnderWay)) return true
        val deliveryStatus = runCatching { playAssetDelivery?.status(pack)?.value }.getOrNull()
        if (deliveryStatus?.isUnderWay == true) return true
        return false
    }

    private fun refreshAfterPadRemoval() {
        sceneReloads.update { it + 1 }
        basemapReloads.update { it + 1 }
        storageRefreshes.update { it + 1 }
    }

    /**
     * Decision 2510: normalizes raw Play pack names (including legacy per-folder
     * `mappack_*` and `scene3d_*` keys), excludes install-time or unknown packs,
     * and deduplicates in encounter order.
     */
    internal fun normalizePadPacksToRemove(rawNames: List<String>): List<PlayRegionalAssetPack> {
        val normalized = LinkedHashSet<PlayRegionalAssetPack>()
        for (raw in rawNames) {
            val name = raw.trim()
            if (name.isEmpty()) continue
            if (PlayInstallTimeAssetPack.holds(name)) continue
            PlayRegionalAssetPack.ofStoredName(name)?.let { normalized += it }
        }
        return normalized.toList()
    }

    /**
     * Decision 2510: computes the current damaged/pending Play Asset Delivery
     * pack names from disk (never healthy installed packs, never install-time packs).
     * Call off the main thread.
     */
    fun damagedPadPacksToRemove(): List<String> {
        if (!isPadActive) return emptyList()
        return MapPackStorageAdvisor.planCombinedCleanup(
            sceneRoot = sceneRoot,
            basemapRoot = basemapRoot,
            sceneExternalRoots = externalM3daRoots(),
            basemapExternalRoots = externalBasemapRoots(),
        ).padPacksToRemove
    }

    /**
     * Decision 2510: removes each damaged/pending Play Asset Delivery pack in
     * [padPacksToRemove] (defaults to [damagedPadPacksToRemove]) via Play's
     * `removePack`, honoring the same active-region and in-flight-download guards
     * as single-region [remove]. Continues across individual failures or
     * non-cancellation exceptions, rolls back removal state on failure or
     * cancellation, and refreshes 2D/3D/New Game tokens whenever at least one
     * removal was attempted.
     */
    suspend fun cleanupPadPacks(
        padPacksToRemove: List<String> = damagedPadPacksToRemove(),
        activeRegionId: String? = null,
    ): PadCleanupResult {
        if (padPacksToRemove.isEmpty()) return PadCleanupResult()
        val packs = normalizePadPacksToRemove(padPacksToRemove)
        if (packs.isEmpty()) return PadCleanupResult()

        val activeRegion = LaunchStorageRegion.of(activeRegionId)
        val delivery = playAssetDelivery
        val removed = mutableListOf<PlayRegionalAssetPack>()
        val failed = mutableListOf<PlayRegionalAssetPack>()
        val skipped = mutableListOf<PlayRegionalAssetPack>()
        var freedBytes = 0L

        for (pack in packs) {
            val region = pack.launchRegion
            var previousRemoval: RegionRemovalUiState = RegionRemovalUiState.Idle
            val store = synchronized(runs) {
                if (isRemovalBlockedLocked(region, pack, activeRegion)) {
                    skipped += pack
                    null
                } else if (delivery == null || !isPadActive) {
                    failed += pack
                    null
                } else {
                    previousRemoval = allRemovals.value[region] ?: RegionRemovalUiState.Idle
                    setRemoval(region, RegionRemovalUiState.Removing)
                    delivery
                }
            } ?: continue

            val bytes = runCatching { store.packAssetsPath(pack)?.let(::bytesUnder) }.getOrNull() ?: 0L
            val isRemoved = try {
                store.remove(pack)
            } catch (e: CancellationException) {
                if (!currentCoroutineContext().isActive) {
                    synchronized(runs) { setRemoval(region, previousRemoval) }
                    if (removed.isNotEmpty() || failed.isNotEmpty()) refreshAfterPadRemoval()
                    throw e
                }
                false
            } catch (_: Throwable) {
                false
            }

            if (isRemoved) {
                freedBytes += bytes
                removed += pack
                synchronized(runs) {
                    for (layer in MapPackLayer.entries) set(Key(region, layer), RegionDownloadUiState.Idle)
                    setRemoval(region, RegionRemovalUiState.Idle)
                }
            } else {
                failed += pack
                synchronized(runs) {
                    setRemoval(region, previousRemoval)
                }
            }
        }

        if (removed.isNotEmpty() || failed.isNotEmpty()) {
            refreshAfterPadRemoval()
        }
        return PadCleanupResult(
            removedPacks = removed.toList(),
            failedPacks = failed.toList(),
            skippedPacks = skipped.toList(),
            freedBytes = freedBytes,
        )
    }

    /**
     * Has the store take [region]'s downloaded map off the device, 2D and 3D together, as they
     * came; [removals] tells how it goes. No file is deleted here: the store would fetch it
     * again with the game's next update. `false`, and nothing changed, for a map the store does
     * not bring, the map currently being played ([activeRegionId]), one being downloaded, and
     * one already being removed.
     */
    fun remove(region: LaunchStorageRegion, activeRegionId: String? = null): Boolean {
        val delivery = playAssetDelivery ?: return false
        val regionalPack = PlayRegionalAssetPack.ofLaunchRegion(region) ?: return false
        if (!isPadBacked(region)) return false
        val activeRegion = LaunchStorageRegion.of(activeRegionId)
        synchronized(runs) {
            if (isRemovalBlockedLocked(region, regionalPack, activeRegion)) return false
            setRemoval(region, RegionRemovalUiState.Removing)
        }
        scope.launch(Dispatchers.IO) {
            var freed = 0L
            var isRemoved = true
            for (pack in storePacksOf(setOf(region))) {
                val bytes = runCatching { delivery.packAssetsPath(pack)?.let(::bytesUnder) }.getOrNull() ?: 0L
                val packRemoved = try {
                    delivery.remove(pack)
                } catch (e: CancellationException) {
                    if (!currentCoroutineContext().isActive) throw e
                    false
                } catch (_: Throwable) {
                    false
                }
                if (packRemoved) freed += bytes else isRemoved = false
            }
            synchronized(runs) {
                // How the downloads ended is old: what is gone can be downloaded again.
                if (isRemoved) for (layer in MapPackLayer.entries) set(Key(region, layer), RegionDownloadUiState.Idle)
                setRemoval(region, if (isRemoved) RegionRemovalUiState.Removed(freed) else RegionRemovalUiState.Failed)
            }
            // After a failure too: part of it may be gone.
            refreshAfterPadRemoval()
        }.invokeOnCompletion { error ->
            if (error != null) synchronized(runs) { setRemoval(region, RegionRemovalUiState.Failed) }
        }
        return true
    }

    private fun bytesUnder(dir: File): Long =
        runCatching { dir.walkTopDown().filter { it.isFile }.sumOf { it.length() } }.getOrDefault(0L)

    private fun setRemoval(region: LaunchStorageRegion, state: RegionRemovalUiState) {
        allRemovals.update { it + (region to state) }
    }

    private fun set(key: Key, state: RegionDownloadUiState) {
        allStates.update { all -> all + (key.region to all.getValue(key.region).with(key.layer, state)) }
    }

    private fun tell(key: Key, run: Run, state: RegionDownloadUiState) = synchronized(runs) {
        if (runs[key] === run && !run.isCancelled) set(key, state)
    }

    /** Decision 2250: the player has had their say, and the store gets ready anew. Told only then: a download does not begin again. */
    private fun tellResumed(key: Key, run: Run) = synchronized(runs) {
        if (state(key.region, key.layer) is RegionDownloadUiState.AwaitingConfirmation) tell(key, run, RegionDownloadUiState.CheckingSpace)
    }

    private fun finish(key: Key, run: Run, end: RegionDownloadUiState) = synchronized(runs) {
        if (runs[key] !== run) return@synchronized
        runs.remove(key)
        // Cancelled while it was failing anyway: the player asked for the one, not the other.
        set(key, if (run.isCancelled && end != RegionDownloadUiState.Installed) RegionDownloadUiState.Cancelled else end)
    }

    /**
     * Decision 2568: what [load] says of the list, for as long as [run] is wanted. Cancelled, this
     * ends with a [CancellationException] at once, and so does the run: the fetch is no child of it,
     * and is broken off behind it.
     */
    private suspend fun <T> askForList(run: Run, load: suspend () -> T): T {
        val waiting = currentCoroutineContext().job
        synchronized(runs) {
            if (run.isCancelled) waiting.cancel() else run.cancelPack = { waiting.cancel() }
        }
        waiting.ensureActive()
        val request = PackListRequest()
        val asking = scope.async(Dispatchers.IO + PackListRequest.current.asContextElement(request)) { load() }
        try {
            return asking.await()
        } finally {
            synchronized(runs) { run.cancelPack = {} }
            if (!asking.isCompleted) {
                asking.cancel()
                // Of no scope: it has to be done also when [scope] is what ended, and nobody waits for it.
                CoroutineScope(Dispatchers.IO).launch { request.breakOff() }
            }
        }
    }

    /**
     * Begins a pack of [run]'s, unless the player has cancelled meanwhile: `false`
     * then. [settled] waits for the end of an older download of it.
     */
    private suspend fun begin(run: Run, settled: suspend () -> Unit, cancel: (keepsStoreDownload: Boolean) -> Unit, startInstall: () -> Boolean): Boolean {
        while (true) {
            settled()
            synchronized(runs) {
                if (run.isCancelled) return false
                if (startInstall()) {
                    run.cancelPack = cancel
                    return true
                }
            }
        }
    }

    // MARK: 2D

    private fun missingFolders(region: LaunchStorageRegion): List<BasemapPackFolder> =
        RegionalBasemapStorage.inspect(region.basemap, basemapRoot, externalBasemapRoots())
            .folders.filter { !it.hasBasemap || it.hasDamaged }.map { it.folder }

    private suspend fun downloadBasemap(coordinator: RegionalBasemapPackCoordinator, key: Key, run: Run): RegionDownloadUiState {
        val map = key.region.basemap
        if (!isPadBacked(key.region)) {
            val list = askForList(run) { coordinator.loadManifest() }
            if (list is RegionalBasemapManifestResult.Failed && coordinator.manifest.value == null) {
                return RegionDownloadUiState.Failed(list.problem.errorKind(list.httpStatus))
            }
        }
        val state = coordinator.state(map)
        state.first { !it.isUnderWay }
        val folders = missingFolders(key.region)
        if (folders.isEmpty()) return RegionDownloadUiState.Installed
        val isBegun = begin(
            run,
            settled = { state.first { !it.isUnderWay } },
            cancel = { keeps -> coordinator.cancel(map, keepsPlayDownload = keeps) },
            startInstall = { coordinator.startInstall(map, folders) },
        )
        if (!isBegun) return RegionDownloadUiState.Cancelled
        var part = RegionDownloadUiState.Verifying()
        val end = state.first { now ->
            when (now) {
                is RegionalBasemapDownloadState.Downloading -> {
                    part = RegionDownloadUiState.Verifying(now.completedFolders, now.totalFolders)
                    tell(key, run, RegionDownloadUiState.Downloading(now.bytesDownloaded, now.totalBytes, now.completedFolders, now.totalFolders))
                }
                is RegionalBasemapDownloadState.Verifying -> tell(key, run, part)
                is RegionalBasemapDownloadState.AwaitingConfirmation -> tell(key, run, RegionDownloadUiState.AwaitingConfirmation(now.reason))
                RegionalBasemapDownloadState.CheckingSpace -> tellResumed(key, run)
                else -> Unit
            }
            !now.isUnderWay
        }
        return when (end) {
            is RegionalBasemapDownloadState.Installed -> RegionDownloadUiState.Installed
            is RegionalBasemapDownloadState.PartiallyInstalled -> RegionDownloadUiState.PartiallyInstalled(
                end.failedFolders.size,
                end.failedFolders.first().let { RegionDownloadUiState.Failed(it.problem.errorKind(it.httpStatus)) },
            )
            is RegionalBasemapDownloadState.Failed ->
                RegionDownloadUiState.Failed(end.problem.errorKind(end.httpStatus), end.requiredBytes, end.availableBytes)
            else -> RegionDownloadUiState.Cancelled
        }
    }

    // MARK: 3D

    private fun missingPacks(region: LaunchStorageRegion): List<RegionalM3daPack> {
        val externals = externalM3daRoots()
        return region.scenePacks.filter {
            !it.isBundledInApk && RegionalM3daPackLocator.resolveReadablePackFile(it, sceneRoot, externals) == null
        }
    }

    private suspend fun downloadScenes(coordinator: RegionalM3daPackCoordinator, key: Key, run: Run): RegionDownloadUiState {
        if (!isPadBacked(key.region)) {
            val list = askForList(run) { coordinator.loadManifest() }
            if (list is RegionalManifestResult.Failed && coordinator.manifest.value == null) {
                return RegionDownloadUiState.Failed(list.problem.errorKind(list.httpStatus))
            }
        }
        for (pack in key.region.scenePacks) coordinator.state(pack).first { !it.isUnderWay }
        val packs = missingPacks(key.region)
        val failures = mutableListOf<RegionDownloadUiState.Failed>()
        for ((index, pack) in packs.withIndex()) {
            val state = coordinator.state(pack)
            val isBegun = begin(
                run,
                settled = { state.first { !it.isUnderWay } },
                cancel = { keeps -> coordinator.cancel(pack, keepsPlayDownload = keeps) },
                startInstall = { coordinator.startInstall(pack) },
            )
            if (!isBegun) return RegionDownloadUiState.Cancelled
            val end = state.first { now ->
                when (now) {
                    is RegionalPackState.Downloading ->
                        tell(key, run, RegionDownloadUiState.Downloading(now.downloadedBytes, now.totalBytes, index, packs.size))
                    RegionalPackState.Verifying -> tell(key, run, RegionDownloadUiState.Verifying(index, packs.size))
                    is RegionalPackState.AwaitingConfirmation -> tell(key, run, RegionDownloadUiState.AwaitingConfirmation(now.reason))
                    // A second pack's look at the space is not told: the whole does not begin again.
                    RegionalPackState.CheckingSpace -> tellResumed(key, run)
                    else -> Unit
                }
                !now.isUnderWay
            }
            when (end) {
                is RegionalPackState.Installed -> Unit
                is RegionalPackState.Failed ->
                    failures += RegionDownloadUiState.Failed(end.problem.errorKind(end.httpStatus), end.requiredBytes, end.availableBytes)
                else -> return RegionDownloadUiState.Cancelled
            }
        }
        return when (failures.size) {
            0 -> RegionDownloadUiState.Installed
            packs.size -> failures.first()
            else -> RegionDownloadUiState.PartiallyInstalled(failures.size, failures.first())
        }
    }
}

private val RegionalPackState.isUnderWay: Boolean
    get() = isWriting || this is RegionalPackState.AwaitingConfirmation

private val RegionalPackState.isWriting: Boolean
    get() = this is RegionalPackState.CheckingSpace || this is RegionalPackState.Downloading || this is RegionalPackState.Verifying

private val RegionalBasemapDownloadState.isUnderWay: Boolean
    get() = isWriting || this is RegionalBasemapDownloadState.AwaitingConfirmation

private val RegionalBasemapDownloadState.isWriting: Boolean
    get() = this is RegionalBasemapDownloadState.CheckingSpace || this is RegionalBasemapDownloadState.Downloading ||
        this is RegionalBasemapDownloadState.Verifying
