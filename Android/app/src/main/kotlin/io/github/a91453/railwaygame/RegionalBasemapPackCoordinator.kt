package io.github.a91453.railwaygame

import java.io.File
import java.util.EnumMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Decision 2005: between a screen and decision 1995's installer, as
// RegionalM3daPackCoordinator (decision 1996) is for the 3D packs. Nothing of
// Android but StatFs, by default, for the free space.

/**
 * What [RegionalBasemapPackCoordinator] is doing, or last did, with one map.
 * What lies on the disk is [RegionalBasemapStorage]'s to say: a map installed on
 * another day is [Idle] here, and one [Cancelled] keeps the folders it had got.
 */
internal sealed interface RegionalBasemapDownloadState {
    data object Idle : RegionalBasemapDownloadState

    data object CheckingSpace : RegionalBasemapDownloadState

    /**
     * Decision 2250: Play holds the pack back until the player has a say
     * ([RegionalBasemapPackCoordinator.requestConfirmation]). No byte comes
     * meanwhile; with [PackConfirmationReason.WAITING_FOR_WIFI] it goes on by itself on Wi-Fi.
     */
    data class AwaitingConfirmation(val reason: PackConfirmationReason) : RegionalBasemapDownloadState

    /**
     * [bytesDownloaded] of [totalBytes] of [folder]'s own files; [totalBytes] is
     * negative while it is not known. [completedFolders] of the [totalFolders]
     * asked for are over with, those that failed too.
     */
    data class Downloading(
        val folder: BasemapPackFolder,
        val completedFolders: Int,
        val totalFolders: Int,
        val bytesDownloaded: Long,
        val totalBytes: Long,
    ) : RegionalBasemapDownloadState

    /** Every byte of [folder] is here: the last checks, and into its place. */
    data class Verifying(val folder: BasemapPackFolder) : RegionalBasemapDownloadState

    /** All that was asked for is in its place: [installedFolders], of [bytes] together. */
    data class Installed(val installedFolders: List<BasemapPackFolder>, val bytes: Long) : RegionalBasemapDownloadState

    /** The map can be drawn, without [failedFolders]; [installedFolders] is what this download put in place. */
    data class PartiallyInstalled(
        val installedFolders: List<BasemapPackFolder>,
        val failedFolders: List<RegionalBasemapFolderResult.Failed>,
    ) : RegionalBasemapDownloadState {
        /** For [RegionalBasemapPackCoordinator.startInstall], to try them alone. */
        val toRetry: List<BasemapPackFolder> get() = failedFolders.map { it.folder }
    }

    data object Cancelled : RegionalBasemapDownloadState

    /** Nothing was put in place. */
    data class Failed(
        val problem: RegionalBasemapInstallProblem,
        val httpStatus: Int? = null,
        val headerProblem: PmtilesHeaderProblem? = null,
        /** With [RegionalBasemapInstallProblem.INSUFFICIENT_SPACE]: all that must be free. More than [availableBytes], unless it was Play that refused (decision 2609). */
        val requiredBytes: Long? = null,
        val availableBytes: Long? = null,
    ) : RegionalBasemapDownloadState
}

/** What [RegionalBasemapPackCoordinator.loadManifest] did. */
internal sealed interface RegionalBasemapManifestResult {
    data class Loaded(val manifest: RegionalBasemapManifest) : RegionalBasemapManifestResult

    /** The manifest loaded before, if any, is still the one used. */
    data class Failed(val problem: RegionalBasemapInstallProblem, val httpStatus: Int? = null) : RegionalBasemapManifestResult
}

/**
 * Decision 2005: the base maps a host offers ([manifestUrl], `https`) and each
 * map's download into [managedRoot] ([RegionalBasemapPackLocator.packRoot]), for
 * a screen to start, follow and cancel. Make one for the app: it is what keeps a
 * map from being downloaded twice at once. Give it the [ledger] that
 * [RegionalM3daPackCoordinator] has, and downloads of the two cannot fill the
 * disk together. May be called from any thread; only [loadManifest] and the
 * downloads do any work, on [Dispatchers.IO]. The downloads end when [scope] does.
 *
 * [onMapInstalled] is told, once the state says how it ended, of each download
 * that put at least one folder in its place, one cancelled or with parts missing
 * too, for a map on the screen to be read anew. It is told on the thread that
 * installed; what it throws is [scope]'s to handle.
 */
internal class RegionalBasemapPackCoordinator(
    private val manifestUrl: String = "",
    private val managedRoot: File,
    private val scope: CoroutineScope,
    private val space: StorageSpaceProbe = StatFsStorageSpaceProbe(managedRoot),
    private val transport: PackHttpTransport = RegionalPackTransport(),
    private val headroomBytes: Long = RegionalM3daPackCoordinator.HEADROOM_BYTES,
    private val ledger: PackSpaceReservationLedger = PackSpaceReservationLedger(),
    private val playAssetDelivery: PlayAssetPackDeliverySource? = null,
    private val onMapInstalled: ((RegionalBasemapMap, RegionalBasemapMapResult) -> Unit)? = null,
) {
    /** One download; [play] is its hold on Play's, where Play brings the map. */
    private class Run(val share: PackSpaceReservationLedger.Share, val play: PlayDownloadHold?) {
        lateinit var job: Job

        /** Set before [job] is cancelled for another reason than the player's word: how it then ends. */
        @Volatile
        var failure: RegionalBasemapDownloadState.Failed? = null
    }

    /** How a download ended; [result] is `null` when it was not begun. */
    private class End(val state: RegionalBasemapDownloadState, val result: RegionalBasemapMapResult? = null)

    private val installer = RegionalBasemapPackInstaller(managedRoot, transport)

    private val states =
        RegionalBasemapMap.entries.associateWith { MutableStateFlow<RegionalBasemapDownloadState>(RegionalBasemapDownloadState.Idle) }

    /** The downloads under way. Holding it, a download's end and its last state are one step. */
    private val running = EnumMap<RegionalBasemapMap, Run>(RegionalBasemapMap::class.java)

    private val loadedManifest = MutableStateFlow<RegionalBasemapManifest?>(null)

    /** The last manifest that could be read; `null` before the first. */
    val manifest: StateFlow<RegionalBasemapManifest?> = loadedManifest.asStateFlow()

    fun state(map: RegionalBasemapMap): StateFlow<RegionalBasemapDownloadState> = states.getValue(map).asStateFlow()

    /** Fetches the manifest anew. One that cannot be fetched or read leaves [manifest] as it was. */
    suspend fun loadManifest(): RegionalBasemapManifestResult = withContext(Dispatchers.IO) {
        try {
            val loaded = RegionalBasemapManifest.parse(transport.fetchText(manifestUrl, MAX_MANIFEST_BYTES) { !isActive })
            if (loaded == null) {
                RegionalBasemapManifestResult.Failed(RegionalBasemapInstallProblem.BAD_MANIFEST)
            } else {
                loadedManifest.value = loaded
                RegionalBasemapManifestResult.Loaded(loaded)
            }
        } catch (e: PackFetchException) {
            RegionalBasemapManifestResult.Failed(e.problem.forBasemap(), e.httpStatus)
        }
    }

    /**
     * Begins to install [parts] of [map] as [manifest] now offers them, over older
     * ones too: by default its main folder and every prefecture. The main folder
     * comes first, and comes also when [parts] does not name it but it is not on
     * the disk, for no part is drawn without it. So the parts that failed
     * ([RegionalBasemapDownloadState.PartiallyInstalled.toRetry]) can be tried
     * again without it. [state] tells how it goes and how it ended. `false`, and
     * nothing changed, when a download of [map] is already under way.
     */
    fun startInstall(map: RegionalBasemapMap, parts: List<BasemapPackFolder> = listOfNotNull(map.main) + map.parts): Boolean {
        val run = Run(ledger.Share(), PlayDownloadHold.of(playAssetDelivery, PlayRegionalAssetPack.ofBasemapMap(map)))
        val wanted = parts.toSet()
        synchronized(running) {
            if (running.putIfAbsent(map, run) != null) return false
            run.job = scope.launch(Dispatchers.IO, CoroutineStart.LAZY) {
                val end = install(map, wanted, run) { !isActive }
                // Cancelled while it was failing anyway: the player asked for the one, not the other.
                val isCancelled = !isActive && end.state !is RegionalBasemapDownloadState.Installed
                finish(map, run, if (isCancelled) RegionalBasemapDownloadState.Cancelled else end.state)
                if (end.result != null && end.result.installed.isNotEmpty()) onMapInstalled?.invoke(map, end.result)
            }
            // Last: whoever follows the state may cancel at once, on this same thread.
            states.getValue(map).value = RegionalBasemapDownloadState.CheckingSpace
        }
        // One cancelled before it began, or whose scope is over, never gets to its own end.
        run.job.invokeOnCompletion { finish(map, run, RegionalBasemapDownloadState.Cancelled) }
        run.job.start()
        return true
    }

    /**
     * Cancels [map]'s download, and no other; `false` when there is none. Its
     * state is [RegionalBasemapDownloadState.Cancelled] once its unfinished files
     * are gone: at the next piece read, or after the 30 seconds a silent host is
     * given. The folders already in their place stay, and when the last is just
     * being put there it ends as installed.
     *
     * Decision 2609: Play is told so on the calling thread, which waits for it: not for
     * the main thread. With [keepsPlayDownload] Play is not told, and brings the map
     * all the same, for the 3D pack that came to wait for it too.
     */
    fun cancel(map: RegionalBasemapMap, keepsPlayDownload: Boolean = false): Boolean {
        val run = synchronized(running) { running[map] } ?: return false
        end(run, keepsPlayDownload)
        return true
    }

    private fun end(run: Run, keepsPlayDownload: Boolean = false) {
        // Play first: once the state says it is over, no word to Play is left to reach a later download.
        run.play?.letGo(cancelsDownload = !keepsPlayDownload)
        run.job.cancel()
    }

    private fun finish(map: RegionalBasemapMap, run: Run, end: RegionalBasemapDownloadState) {
        // Its place may already be another's.
        synchronized(running) {
            if (running.remove(map, run)) {
                run.share.release()
                states.getValue(map).value = run.failure?.takeIf { end is RegionalBasemapDownloadState.Cancelled } ?: end
            }
        }
    }

    /**
     * Decision 2250: opens Play's dialog for [map], which waits for the player
     * ([RegionalBasemapDownloadState.AwaitingConfirmation]). Play asks about every pack that
     * waits, so the answer goes to [confirmationAnswered] and not to one map. `false`
     * when it does not wait, or when the dialog could not be opened: the download is
     * then over, as [RegionalBasemapInstallProblem.CONFIRMATION_UNAVAILABLE],
     * and may be tried again. Call on the main thread.
     */
    fun requestConfirmation(map: RegionalBasemapMap): Boolean {
        val delivery = playAssetDelivery ?: return false
        if (states.getValue(map).value !is RegionalBasemapDownloadState.AwaitingConfirmation) return false
        if (delivery.showConfirmation()) return true
        // Meanwhile it may have gone on by itself.
        val waiting = synchronized(running) {
            running[map]?.takeIf { states.getValue(map).value is RegionalBasemapDownloadState.AwaitingConfirmation }
                ?.also { it.failure = RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.CONFIRMATION_UNAVAILABLE) }
        }
        // Decision 2609: this is the main thread, and Play answers a cancel only after a while.
        if (waiting != null) scope.launch(Dispatchers.IO) { end(waiting) }
        return false
    }

    /**
     * Decision 2250: what the player answered in Play's dialog. Accepted, each download goes
     * on as Play reports it. Refused or closed, every one that still waits is cancelled,
     * and may be started again. Not for the main thread, as [cancel].
     */
    fun confirmationAnswered(accepted: Boolean) {
        if (accepted) return
        for ((map, state) in states) {
            if (state.value is RegionalBasemapDownloadState.AwaitingConfirmation) cancel(map)
        }
    }

    private suspend fun install(map: RegionalBasemapMap, wanted: Set<BasemapPackFolder>, run: Run, isCancelled: () -> Boolean): End {
        val main = map.main ?: return End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.BUNDLED_IN_APK))
        if (playAssetDelivery != null) {
            val regional = PlayRegionalAssetPack.ofBasemapMap(map)
            if (regional != null) {
                val hold = run.play ?: return End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NOT_IN_MANIFEST))
                return installViaPlayAssetDelivery(map, main, regional, playAssetDelivery, hold, isCancelled)
            }
            if (manifestUrl.isBlank()) {
                return End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NOT_IN_MANIFEST))
            }
        }
        val mainIsThere = main !in wanted &&
            RegionalBasemapPackLocator.resolveFile(main, RegionalBasemapPackLocator.BASEMAP_FILE, managedRoot) != null
        // None loaded offers nothing: the installer then says so of each folder.
        val offered = manifest.value ?: RegionalBasemapManifest(emptyList())
        val folders = RegionalBasemapPackInstaller.foldersOf(map, wanted, mainIsThere)
        val entries = folders.map { folder -> offered.entryFor(folder)?.takeIf { folder == main || folder in map.parts } }
        val planned = entries.map { it?.let(::mostBytesOf) ?: 0L }
        // With nothing to fetch (no part is without the main folder), room is not what is wrong.
        val isAnyFetched = if (mainIsThere) entries.any { it != null } else entries.first() != null
        if (isAnyFetched) {
            run.share.setAside(planned.sum(), headroomBytes, space)?.let { short ->
                return End(
                    RegionalBasemapDownloadState.Failed(
                        RegionalBasemapInstallProblem.INSUFFICIENT_SPACE,
                        requiredBytes = short.requiredBytes,
                        availableBytes = short.availableBytes,
                    ),
                )
            }
        }

        val state = states.getValue(map)
        val result = installer.installMap(
            map,
            offered,
            wanted,
            isCancelled,
            mainIsThere,
            onVerifying = { state.value = RegionalBasemapDownloadState.Verifying(it) },
            onProgress = { folder, bytes, total ->
                val index = folders.indexOf(folder)
                // Once the host has told a size, that; never more than was set aside.
                val whole = if (total < 0L) planned[index] else total.coerceAtMost(planned[index])
                run.share.bytesToCome = (whole - bytes).coerceAtLeast(0L) + planned.drop(index + 1).sum()
                state.value = RegionalBasemapDownloadState.Downloading(folder, index, folders.size, bytes, total)
            },
        )
        return End(stateOf(result), result)
    }

    /**
     * Decision 2232: resolves [map]'s PMTiles directly from Play Asset Delivery's
     * unpacked `assetsPath()` when already installed, or triggers on-demand
     * `fetch(...)` and streams progress until completion, cancellation, or safe
     * degradation offline / outside Play.
     */
    private suspend fun installViaPlayAssetDelivery(
        map: RegionalBasemapMap,
        main: BasemapPackFolder,
        regional: PlayRegionalAssetPack,
        delivery: PlayAssetPackDeliverySource,
        hold: PlayDownloadHold,
        isCancelled: () -> Boolean,
    ): End {
        val state = states.getValue(map)
        delivery.packAssetsPath(regional)?.let { assetsPath ->
            inspectPadBasemap(map, main, regional, assetsPath)?.let { return it }
        }
        if (!delivery.isAvailable) {
            return End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NOT_IN_MANIFEST))
        }
        if (isCancelled()) return End(RegionalBasemapDownloadState.Cancelled)
        shortOfSpaceForPlay(delivery, regional, space)?.let { short ->
            return End(
                RegionalBasemapDownloadState.Failed(
                    RegionalBasemapInstallProblem.INSUFFICIENT_SPACE,
                    requiredBytes = short.requiredBytes,
                    availableBytes = short.availableBytes,
                ),
            )
        }
        val started = hold.fetch() ?: return End(RegionalBasemapDownloadState.Cancelled)
        if (!started) {
            return terminalPadEnd(map, main, regional, delivery.status(regional).value)
                ?: End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NOT_IN_MANIFEST))
        }
        val terminal = try {
            delivery.status(regional).first { status ->
                if (isCancelled()) {
                    hold.letGo()
                    true
                } else {
                    when (status) {
                        PlayAssetPackStatus.Pending -> {
                            state.value = RegionalBasemapDownloadState.CheckingSpace
                            false
                        }
                        PlayAssetPackStatus.WaitingForWifi -> {
                            state.value = RegionalBasemapDownloadState.AwaitingConfirmation(PackConfirmationReason.WAITING_FOR_WIFI)
                            false
                        }
                        PlayAssetPackStatus.RequiresUserConfirmation -> {
                            state.value = RegionalBasemapDownloadState.AwaitingConfirmation(PackConfirmationReason.PLAY_PERMISSION)
                            false
                        }
                        is PlayAssetPackStatus.Downloading -> {
                            state.value = RegionalBasemapDownloadState.Downloading(
                                folder = main,
                                completedFolders = 0,
                                totalFolders = 1,
                                bytesDownloaded = status.bytesDownloaded,
                                totalBytes = status.totalBytes,
                            )
                            false
                        }
                        PlayAssetPackStatus.Transferring -> {
                            state.value = RegionalBasemapDownloadState.Verifying(main)
                            false
                        }
                        is PlayAssetPackStatus.Completed,
                        PlayAssetPackStatus.Canceled,
                        is PlayAssetPackStatus.Failed,
                        -> true
                        PlayAssetPackStatus.NotInstalled -> false
                    }
                }
            }
        } catch (_: CancellationException) {
            hold.letGo()
            return End(RegionalBasemapDownloadState.Cancelled)
        }
        if (isCancelled()) {
            hold.letGo()
            return End(RegionalBasemapDownloadState.Cancelled)
        }
        return terminalPadEnd(map, main, regional, terminal) ?: End(RegionalBasemapDownloadState.Cancelled)
    }

    private fun terminalPadEnd(
        map: RegionalBasemapMap,
        main: BasemapPackFolder,
        regional: PlayRegionalAssetPack,
        status: PlayAssetPackStatus,
    ): End? = when (status) {
        is PlayAssetPackStatus.Completed -> {
            inspectPadBasemap(map, main, regional, status.assetsPath)
                ?: End(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.BAD_ARCHIVE))
        }
        PlayAssetPackStatus.Canceled -> End(RegionalBasemapDownloadState.Cancelled)
        is PlayAssetPackStatus.Failed -> {
            val failed = if (status.error == PlayAssetPackError.INSUFFICIENT_STORAGE) {
                // Decision 2609: Play's word is enough, whatever the free space looks like from here.
                RegionalBasemapDownloadState.Failed(
                    RegionalBasemapInstallProblem.INSUFFICIENT_SPACE,
                    requiredBytes = status.totalBytes ?: estimatedRegionBytes(regional),
                    availableBytes = space.availableBytesOrNull(),
                )
            } else {
                RegionalBasemapDownloadState.Failed(status.error.toBasemapProblem())
            }
            End(failed)
        }
        else -> null
    }

    private fun inspectPadBasemap(
        map: RegionalBasemapMap,
        main: BasemapPackFolder,
        regional: PlayRegionalAssetPack,
        assetsPath: File,
    ): End? {
        val extRoots = mapOf(regional.packName to assetsPath)
        val mainBasemap = RegionalBasemapPackLocator.resolveFile(
            main,
            RegionalBasemapPackLocator.BASEMAP_FILE,
            managedRoot = null,
            externalRoots = extRoots,
        ) ?: return null
        val mainTerrain = RegionalBasemapPackLocator.resolveFile(
            main,
            RegionalBasemapPackLocator.TERRAIN_FILE,
            managedRoot = null,
            externalRoots = extRoots,
        )
        val installed = mutableListOf(RegionalBasemapFolderResult.Installed(main, mainBasemap, mainTerrain))
        for (part in map.parts) {
            val partBasemap = RegionalBasemapPackLocator.resolveFile(
                part,
                RegionalBasemapPackLocator.BASEMAP_FILE,
                managedRoot = null,
                externalRoots = extRoots,
            )
            if (partBasemap != null) {
                installed += RegionalBasemapFolderResult.Installed(part, partBasemap, terrain = null)
            }
        }
        val result = RegionalBasemapMapResult(map, installed)
        val totalBytes = installed.sumOf { it.basemap.length() + (it.terrain?.length() ?: 0L) }
        return End(RegionalBasemapDownloadState.Installed(installed.map { it.folder }, totalBytes), result)
    }

    private fun stateOf(result: RegionalBasemapMapResult): RegionalBasemapDownloadState {
        val installed = result.installed
        val failed = result.failed
        return when {
            failed.isEmpty() -> RegionalBasemapDownloadState.Installed(
                installed.map { it.folder },
                installed.sumOf { it.basemap.length() + (it.terrain?.length() ?: 0L) },
            )
            result.isMainInstalled -> RegionalBasemapDownloadState.PartiallyInstalled(installed.map { it.folder }, failed)
            // The main folder's: no other was tried.
            else -> failed.first().let { RegionalBasemapDownloadState.Failed(it.problem, it.httpStatus, it.headerProblem) }
        }
    }

    /**
     * The most [entry]'s files may write. One whose size is not told counts as the
     * largest there may be: unlike a 3D pack, a whole map's folders together are
     * more than the headroom, so counting it as none could fill the disk. Past
     * that limit a size is the installer's to refuse, whatever the space.
     */
    private fun mostBytesOf(entry: RegionalBasemapFolderEntry): Long = listOfNotNull(entry.basemap, entry.terrain).sumOf {
        (it.byteCount ?: RegionalBasemapPackInstaller.MAX_FILE_BYTES).coerceAtMost(RegionalBasemapPackInstaller.MAX_FILE_BYTES)
    }

    companion object {
        /** The most a manifest may be, as [RegionalBasemapManifest.parse] takes it: a few folders' take a few KB. */
        const val MAX_MANIFEST_BYTES = 1L shl 20
    }
}
