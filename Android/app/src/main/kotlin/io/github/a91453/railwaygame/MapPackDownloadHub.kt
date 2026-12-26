package io.github.a91453.railwaygame

import androidx.annotation.StringRes
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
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
        /** With [PackDownloadErrorKind.INSUFFICIENT_SPACE]: all that must be free, always more than [availableBytes]. */
        val requiredBytes: Long? = null,
        val availableBytes: Long? = null,
    ) : RegionDownloadUiState

    val isUnderWay: Boolean get() = this is CheckingSpace || this is Downloading || this is Verifying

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

/** What the storage tab is given to show downloads and to start and cancel them; there is none where nothing can be downloaded. */
class MapPackDownloadControls(
    val states: StateFlow<Map<LaunchStorageRegion, RegionDownloads>>,
    /** The layers with something still to download, as last read from the disk. */
    val offered: Map<LaunchStorageRegion, Set<MapPackLayer>>,
    val onStart: (LaunchStorageRegion, MapPackLayer) -> Unit,
    val onCancel: (LaunchStorageRegion, MapPackLayer) -> Unit,
)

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
 */
class MapPackDownloadHub internal constructor(
    private val sceneRoot: File,
    private val basemapRoot: File,
    private val scope: CoroutineScope,
    sceneManifestUrl: String? = null,
    basemapManifestUrl: String? = null,
    space: StorageSpaceProbe = StatFsStorageSpaceProbe(basemapRoot),
    transport: PackHttpTransport = RegionalPackTransport(),
    headroomBytes: Long = RegionalM3daPackCoordinator.HEADROOM_BYTES,
    ledger: PackSpaceReservationLedger = PackSpaceReservationLedger(),
    private val playAssetDelivery: PlayAssetPackDeliverySource? = null,
) {
    /** One layer of one map, from the player's tap to its end. */
    private class Run {
        /** Read and set holding [runs]. */
        var isCancelled = false

        /** Cancels the pack being fetched. */
        var cancelPack: () -> Unit = {}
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

    /** The last run of each layer, until it is over. Held whenever [allStates] is set, so an old run never speaks over a new one. */
    private val runs = HashMap<Key, Run>()

    /** Whether anything can be downloaded at all. Where not, the storage tab is as it was. */
    val isDownloadEnabled: Boolean get() = scenes != null || basemaps != null

    /** Whether files are being written, by a download just cancelled too. */
    val isWriting: Boolean
        get() = RegionalM3daPack.entries.any { scenes?.state(it)?.value?.isUnderWay == true } ||
            RegionalBasemapMap.entries.any { basemaps?.state(it)?.value?.isUnderWay == true }

    /** Until none is: before that a cleanup would take away what a download is writing. */
    suspend fun awaitWritten() {
        while (isWriting) {
            for (pack in RegionalM3daPack.entries) scenes?.state(pack)?.first { !it.isUnderWay }
            for (map in RegionalBasemapMap.entries) basemaps?.state(map)?.first { !it.isUnderWay }
        }
    }

    /** Decision 2012: 2D files were taken off the disk, by the storage tab's cleanup and not by a download. */
    fun basemapFilesRemoved() {
        basemapReloads.update { it + 1 }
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
     * nothing changed, when it is under way, built in, or cannot be downloaded.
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
        synchronized(runs) {
            if (runs[key]?.isCancelled == false) return false
            runs[key] = run
            set(key, RegionDownloadUiState.CheckingSpace)
        }
        scope.launch(Dispatchers.IO) { finish(key, run, download()) }
            // One whose scope is over never gets to its own end.
            .invokeOnCompletion { finish(key, run, RegionDownloadUiState.Cancelled) }
        return true
    }

    /**
     * Cancels [layer] of [region], and no other; `false` when it is not under way.
     * The state says so at once, though a silent host may keep the download from
     * ending for 30 seconds more. One already being put in its place ends as installed.
     */
    fun cancel(region: LaunchStorageRegion, layer: MapPackLayer): Boolean {
        val key = Key(region, layer)
        synchronized(runs) {
            val run = runs[key]?.takeIf { !it.isCancelled } ?: return false
            run.isCancelled = true
            run.cancelPack()
            set(key, RegionDownloadUiState.Cancelled)
        }
        return true
    }

    private fun set(key: Key, state: RegionDownloadUiState) {
        allStates.update { all -> all + (key.region to all.getValue(key.region).with(key.layer, state)) }
    }

    private fun tell(key: Key, run: Run, state: RegionDownloadUiState) = synchronized(runs) {
        if (runs[key] === run && !run.isCancelled) set(key, state)
    }

    private fun finish(key: Key, run: Run, end: RegionDownloadUiState) = synchronized(runs) {
        if (runs[key] !== run) return@synchronized
        runs.remove(key)
        // Cancelled while it was failing anyway: the player asked for the one, not the other.
        set(key, if (run.isCancelled && end != RegionDownloadUiState.Installed) RegionDownloadUiState.Cancelled else end)
    }

    /**
     * Begins a pack of [run]'s, unless the player has cancelled meanwhile: `false`
     * then. [settled] waits for the end of an older download of it.
     */
    private suspend fun begin(run: Run, settled: suspend () -> Unit, cancel: () -> Unit, startInstall: () -> Boolean): Boolean {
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
            val list = coordinator.loadManifest()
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
            cancel = { coordinator.cancel(map) },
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
            val list = coordinator.loadManifest()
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
                cancel = { coordinator.cancel(pack) },
                startInstall = { coordinator.startInstall(pack) },
            )
            if (!isBegun) return RegionDownloadUiState.Cancelled
            val end = state.first { now ->
                when (now) {
                    is RegionalPackState.Downloading ->
                        tell(key, run, RegionDownloadUiState.Downloading(now.downloadedBytes, now.totalBytes, index, packs.size))
                    RegionalPackState.Verifying -> tell(key, run, RegionDownloadUiState.Verifying(index, packs.size))
                    // A second pack's look at the space is not told: the whole does not begin again.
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
    get() = this is RegionalPackState.CheckingSpace || this is RegionalPackState.Downloading || this is RegionalPackState.Verifying

private val RegionalBasemapDownloadState.isUnderWay: Boolean
    get() = this is RegionalBasemapDownloadState.CheckingSpace || this is RegionalBasemapDownloadState.Downloading ||
        this is RegionalBasemapDownloadState.Verifying
