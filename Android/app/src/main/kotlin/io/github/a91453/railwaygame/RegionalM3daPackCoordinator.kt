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

// Decision 1996: between a screen and decision 1992's installer. Nothing of
// Android but StatFs, by default, for the free space.

/**
 * What [RegionalM3daPackCoordinator] is doing, or last did, with one pack. What
 * lies on the disk is [MapPackStorageAdvisor]'s to say: a pack installed on
 * another day is [Idle] here, and one whose update was [Cancelled] is still there.
 */
internal sealed interface RegionalPackState {
    data object Idle : RegionalPackState

    data object CheckingSpace : RegionalPackState

    /**
     * Decision 2250: Play holds the pack back until the player has a say
     * ([RegionalM3daPackCoordinator.requestConfirmation]). No byte comes
     * meanwhile; with [PackConfirmationReason.WAITING_FOR_WIFI] it goes on by itself on Wi-Fi.
     */
    data class AwaitingConfirmation(val reason: PackConfirmationReason) : RegionalPackState

    /** The pack and its anchors together; [totalBytes] is negative while it is not known. */
    data class Downloading(val downloadedBytes: Long, val totalBytes: Long) : RegionalPackState

    /** Every byte is here: the last checks, and into its place. */
    data object Verifying : RegionalPackState

    /** [bytes] is the pack's size, as [RegionalPackInspection.bytes] gives it. */
    data class Installed(val bytes: Long) : RegionalPackState

    data object Cancelled : RegionalPackState

    data class Failed(
        val problem: RegionalPackInstallProblem,
        val httpStatus: Int? = null,
        val headerProblem: M3daHeaderProblem? = null,
        /** With [RegionalPackInstallProblem.INSUFFICIENT_SPACE]: all that must be free, always more than [availableBytes]. */
        val requiredBytes: Long? = null,
        val availableBytes: Long? = null,
    ) : RegionalPackState
}

/** What [RegionalM3daPackCoordinator.loadManifest] did. */
internal sealed interface RegionalManifestResult {
    data class Loaded(val manifest: RegionalM3daManifest) : RegionalManifestResult

    /** The manifest loaded before, if any, is still the one used. */
    data class Failed(val problem: RegionalPackInstallProblem, val httpStatus: Int? = null) : RegionalManifestResult
}

/**
 * Decision 1996: the packs a host offers ([manifestUrl], `https`) and each one's
 * download into [packRoot], for a screen to start, follow and cancel. Make one
 * for the app: it is what keeps a pack from being downloaded twice at once, and
 * several downloads from filling the disk together. May be called from any thread;
 * only [loadManifest] and the downloads do any work, on [Dispatchers.IO]. The
 * downloads end when [scope] does.
 *
 * [onPackInstalled] is told of each pack once it is in its place and its state
 * says so, on the thread that installed it; what it throws is [scope]'s to handle.
 *
 * Decision 2005: with the [ledger] [RegionalBasemapPackCoordinator] has, each
 * leaves room for the other's downloads too.
 */
internal class RegionalM3daPackCoordinator(
    private val manifestUrl: String = "",
    private val packRoot: File,
    private val scope: CoroutineScope,
    private val space: StorageSpaceProbe = StatFsStorageSpaceProbe(packRoot),
    private val transport: PackHttpTransport = RegionalPackTransport(),
    private val headroomBytes: Long = HEADROOM_BYTES,
    private val ledger: PackSpaceReservationLedger = PackSpaceReservationLedger(),
    private val playAssetDelivery: PlayAssetPackDeliverySource? = null,
    private val onPackInstalled: (RegionalM3daPack) -> Unit = {},
) {
    /** One download. */
    private class Run(val share: PackSpaceReservationLedger.Share) {
        lateinit var job: Job

        /** Set before [job] is cancelled for another reason than the player's word: how it then ends. */
        @Volatile
        var failure: RegionalPackState.Failed? = null
    }

    private val installer = RegionalM3daPackInstaller(packRoot, transport)

    private val states = RegionalM3daPack.entries.associateWith { MutableStateFlow<RegionalPackState>(RegionalPackState.Idle) }

    /** The downloads under way. Holding it, a download's end and its last state are one step. */
    private val running = EnumMap<RegionalM3daPack, Run>(RegionalM3daPack::class.java)

    private val loadedManifest = MutableStateFlow<RegionalM3daManifest?>(null)

    /** The last manifest that could be read; `null` before the first. */
    val manifest: StateFlow<RegionalM3daManifest?> = loadedManifest.asStateFlow()

    fun state(pack: RegionalM3daPack): StateFlow<RegionalPackState> = states.getValue(pack).asStateFlow()

    /** Fetches the manifest anew. One that cannot be fetched or read leaves [manifest] as it was. */
    suspend fun loadManifest(): RegionalManifestResult = withContext(Dispatchers.IO) {
        try {
            val loaded = RegionalM3daManifest.parse(transport.fetchText(manifestUrl) { !isActive })
            if (loaded == null) {
                RegionalManifestResult.Failed(RegionalPackInstallProblem.BAD_MANIFEST)
            } else {
                loadedManifest.value = loaded
                RegionalManifestResult.Loaded(loaded)
            }
        } catch (e: PackFetchException) {
            RegionalManifestResult.Failed(e.problem, e.httpStatus)
        }
    }

    /**
     * Begins to install [pack] as [manifest] now offers it, over an older one too;
     * [state] tells how it goes and how it ended. `false`, and nothing changed,
     * when it is already under way.
     */
    fun startInstall(pack: RegionalM3daPack): Boolean {
        val run = Run(ledger.Share())
        synchronized(running) {
            if (running.putIfAbsent(pack, run) != null) return false
            run.job = scope.launch(Dispatchers.IO, CoroutineStart.LAZY) {
                val end = install(pack, run) { !isActive }
                // Cancelled while it was failing anyway: the player asked for the one, not the other.
                finish(pack, run, if (end is RegionalPackState.Failed && !isActive) RegionalPackState.Cancelled else end)
                if (end is RegionalPackState.Installed) onPackInstalled(pack)
            }
            // Last: whoever follows the state may cancel at once, on this same thread.
            states.getValue(pack).value = RegionalPackState.CheckingSpace
        }
        // One cancelled before it began, or whose scope is over, never gets to its own end.
        run.job.invokeOnCompletion { finish(pack, run, RegionalPackState.Cancelled) }
        run.job.start()
        return true
    }

    /**
     * Decision 2232: resolves [pack]'s whole `.m3da`, trying Play Asset Delivery's
     * unpacked `assetsPath()` first and falling back to [packRoot]. Never throws.
     */
    fun resolveInstalledPack(pack: RegionalM3daPack): File? =
        RegionalM3daPackLocator.resolveReadablePackFile(
            pack,
            packRoot,
            playAssetDelivery?.externalM3daRoots().orEmpty(),
        )

    /**
     * Cancels [pack]'s download, and no other; `false` when there is none. Its
     * state is [RegionalPackState.Cancelled] once its `.part` files are gone:
     * at the next piece read, or after the 30 seconds a silent host is given.
     * One that is already being put in its place ends as installed.
     */
    fun cancel(pack: RegionalM3daPack): Boolean {
        val run = synchronized(running) { running[pack] } ?: return false
        run.job.cancel()
        if (playAssetDelivery != null) {
            PlayRegionalAssetPack.ofM3daPack(pack)?.let { playAssetDelivery.cancel(it) }
        }
        return true
    }

    private fun finish(pack: RegionalM3daPack, run: Run, end: RegionalPackState) {
        // Its place may already be another's.
        synchronized(running) {
            if (running.remove(pack, run)) {
                run.share.release()
                states.getValue(pack).value = run.failure?.takeIf { end is RegionalPackState.Cancelled } ?: end
            }
        }
    }

    /**
     * Decision 2250: opens Play's dialog for [pack], which waits for the player
     * ([RegionalPackState.AwaitingConfirmation]). Play asks about every pack that
     * waits, so the answer goes to [confirmationAnswered] and not to one pack. `false`
     * when it does not wait, or when the dialog could not be opened: the download is
     * then over, as [RegionalPackInstallProblem.CONFIRMATION_UNAVAILABLE],
     * and may be tried again. Call on the main thread.
     */
    fun requestConfirmation(pack: RegionalM3daPack): Boolean {
        val delivery = playAssetDelivery ?: return false
        if (states.getValue(pack).value !is RegionalPackState.AwaitingConfirmation) return false
        if (delivery.showConfirmation()) return true
        // Meanwhile it may have gone on by itself.
        val isWaiting = synchronized(running) {
            (states.getValue(pack).value is RegionalPackState.AwaitingConfirmation).also {
                if (it) running[pack]?.failure = RegionalPackState.Failed(RegionalPackInstallProblem.CONFIRMATION_UNAVAILABLE)
            }
        }
        if (isWaiting) cancel(pack)
        return false
    }

    /**
     * Decision 2250: what the player answered in Play's dialog. Accepted, each download goes
     * on as Play reports it. Refused or closed, every one that still waits is cancelled,
     * and may be started again.
     */
    fun confirmationAnswered(accepted: Boolean) {
        if (accepted) return
        for ((pack, state) in states) {
            if (state.value is RegionalPackState.AwaitingConfirmation) cancel(pack)
        }
    }

    private suspend fun install(pack: RegionalM3daPack, run: Run, isCancelled: () -> Boolean): RegionalPackState {
        if (pack.isBundledInApk) return RegionalPackState.Failed(RegionalPackInstallProblem.BUNDLED_IN_APK)
        if (playAssetDelivery != null) {
            val regional = PlayRegionalAssetPack.ofM3daPack(pack)
            if (regional != null) {
                return installViaPlayAssetDelivery(pack, regional, playAssetDelivery, isCancelled)
            }
            if (manifestUrl.isBlank()) {
                return RegionalPackState.Failed(RegionalPackInstallProblem.NOT_IN_MANIFEST)
            }
        }
        val entry = manifest.value?.entryFor(pack) ?: return RegionalPackState.Failed(RegionalPackInstallProblem.NOT_IN_MANIFEST)
        shortOfSpace(entry, run)?.let { return it }

        val state = states.getValue(pack)
        val sizes = listOfNotNull(entry.file, entry.anchors).map { it.byteCount }
        val planned = run.share.bytesToCome
        state.value = RegionalPackState.Downloading(0L, if (null in sizes) -1L else planned)
        val result = installer.install(
            entry,
            isCancelled,
            onProgress = { bytes, total ->
                run.share.bytesToCome = (planned - bytes).coerceAtLeast(0L)
                state.value = RegionalPackState.Downloading(bytes, total)
            },
            onVerifying = { state.value = RegionalPackState.Verifying },
        )
        return when (result) {
            is RegionalPackInstallResult.Installed -> RegionalPackState.Installed(result.file.length())
            is RegionalPackInstallResult.Failed -> RegionalPackState.Failed(result.problem, result.httpStatus, result.headerProblem)
        }
    }

    /**
     * Decision 2232: resolves [pack] directly from Google Play Asset Delivery's
     * unpacked `assetsPath()` when already installed, or triggers on-demand
     * `fetch(...)` and streams progress until completion, cancellation, or
     * safe degradation when offline or outside Play.
     */
    private suspend fun installViaPlayAssetDelivery(
        pack: RegionalM3daPack,
        regional: PlayRegionalAssetPack,
        delivery: PlayAssetPackDeliverySource,
        isCancelled: () -> Boolean,
    ): RegionalPackState {
        val state = states.getValue(pack)
        delivery.packAssetsPath(regional)?.let { assetsPath ->
            RegionalM3daPackLocator.resolveExternalPackFile(pack, assetsPath)?.let { file ->
                return RegionalPackState.Installed(file.length())
            }
        }
        if (!delivery.isAvailable) {
            return RegionalPackState.Failed(RegionalPackInstallProblem.NOT_IN_MANIFEST)
        }
        if (isCancelled()) return RegionalPackState.Cancelled
        val started = delivery.fetch(regional)
        if (!started) {
            return terminalPadState(pack, delivery.status(regional).value)
                ?: RegionalPackState.Failed(RegionalPackInstallProblem.NOT_IN_MANIFEST)
        }
        val terminal = try {
            delivery.status(regional).first { status ->
                if (isCancelled()) {
                    delivery.cancel(regional)
                    true
                } else {
                    when (status) {
                        PlayAssetPackStatus.Pending -> {
                            state.value = RegionalPackState.CheckingSpace
                            false
                        }
                        PlayAssetPackStatus.WaitingForWifi -> {
                            state.value = RegionalPackState.AwaitingConfirmation(PackConfirmationReason.WAITING_FOR_WIFI)
                            false
                        }
                        PlayAssetPackStatus.RequiresUserConfirmation -> {
                            state.value = RegionalPackState.AwaitingConfirmation(PackConfirmationReason.PLAY_PERMISSION)
                            false
                        }
                        is PlayAssetPackStatus.Downloading -> {
                            state.value = RegionalPackState.Downloading(status.bytesDownloaded, status.totalBytes)
                            false
                        }
                        PlayAssetPackStatus.Transferring -> {
                            state.value = RegionalPackState.Verifying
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
            delivery.cancel(regional)
            return RegionalPackState.Cancelled
        }
        if (isCancelled()) {
            delivery.cancel(regional)
            return RegionalPackState.Cancelled
        }
        return terminalPadState(pack, terminal) ?: RegionalPackState.Cancelled
    }

    private fun terminalPadState(pack: RegionalM3daPack, status: PlayAssetPackStatus): RegionalPackState? = when (status) {
        is PlayAssetPackStatus.Completed -> {
            val file = RegionalM3daPackLocator.resolveExternalPackFile(pack, status.assetsPath)
            if (file != null) {
                RegionalPackState.Installed(file.length())
            } else {
                RegionalPackState.Failed(RegionalPackInstallProblem.BAD_PACK)
            }
        }
        PlayAssetPackStatus.Canceled -> RegionalPackState.Cancelled
        is PlayAssetPackStatus.Failed -> {
            if (status.error == PlayAssetPackError.INSUFFICIENT_STORAGE) {
                val available = runCatching { space.availableBytes() }.getOrDefault(-1L)
                val required = status.totalBytes
                if (required != null && required > 0L && available >= 0L && required > available) {
                    RegionalPackState.Failed(
                        RegionalPackInstallProblem.INSUFFICIENT_SPACE,
                        requiredBytes = required,
                        availableBytes = available,
                    )
                } else {
                    RegionalPackState.Failed(RegionalPackInstallProblem.STORAGE)
                }
            } else {
                RegionalPackState.Failed(status.error.toM3daProblem())
            }
        }
        else -> null
    }

    /**
     * Why there is too little room for [entry]: its bytes, what the other
     * downloads have still to write, and [headroomBytes]. A size the manifest
     * does not tell counts as the largest there may be (decision 2406): a pack
     * can be more than [HEADROOM_BYTES]. `null` when there is room, which is then set aside for [run], and
     * when the device would not say: a full disk then ends it as
     * [RegionalPackInstallProblem.STORAGE].
     */
    private fun shortOfSpace(entry: RegionalM3daPackEntry, run: Run): RegionalPackState.Failed? {
        // Past its limit a size is the installer's to refuse, whatever the space.
        val needed = (entry.file.byteCount ?: Long.MAX_VALUE).coerceAtMost(RegionalM3daPackInstaller.MAX_PACK_BYTES) +
            (entry.anchors?.let { it.byteCount ?: Long.MAX_VALUE } ?: 0L).coerceAtMost(MAX_ANCHORS_FILE_BYTES)
        val short = run.share.setAside(needed, headroomBytes, space) ?: return null
        return RegionalPackState.Failed(
            RegionalPackInstallProblem.INSUFFICIENT_SPACE,
            requiredBytes = short.requiredBytes,
            availableBytes = short.availableBytes,
        )
    }

    companion object {
        /** Left free beside what is downloaded. */
        const val HEADROOM_BYTES = 64L shl 20
    }
}
