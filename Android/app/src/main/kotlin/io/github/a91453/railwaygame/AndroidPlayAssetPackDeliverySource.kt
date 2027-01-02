package io.github.a91453.railwaygame

import android.app.Activity
import android.content.Context
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import com.google.android.play.core.assetpacks.AssetPackException
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import java.io.File
import java.util.EnumMap
import java.util.concurrent.Executor
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.suspendCancellableCoroutine

// Decision 2232: Google Play Asset Delivery runtime adapter backed by
// `com.google.android.play:asset-delivery-ktx`. Every Play Core call is
// guarded so offline devices, sideloaded debug APKs, and non-Play installs
// degrade cleanly without crashing.

/**
 * Factory creating a live [PlayAssetPackDeliverySource] backed by Google Play's
 * [AssetPackManager], falling back to [UnavailablePlayAssetPackDeliverySource]
 * if Play Core cannot be initialized in the current process.
 */
object PlayAssetDeliveryFactory {
    fun create(context: Context): PlayAssetPackDeliverySource =
        runCatching {
            val manager = AssetPackManagerFactory.getInstance(context.applicationContext)
            AndroidPlayAssetPackDeliverySource(manager)
        }.getOrElse {
            UnavailablePlayAssetPackDeliverySource
        }
}

/**
 * Decision 2250: lends [delivery] this screen's activity for Play's own dialog
 * ([PlayAssetPackDeliverySource.showConfirmation]) and tells [onAnswer] what the
 * player said there: `false` when they closed it in any other way too. Nothing
 * where there is no Play to ask, a preview among them.
 */
@Composable
internal fun PlayConfirmationDialogHost(delivery: PlayAssetPackDeliverySource, onAnswer: (accepted: Boolean) -> Unit) {
    val play = delivery as? AndroidPlayAssetPackDeliverySource ?: return
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { result ->
        play.confirmationClosed()
        onAnswer(result.resultCode == Activity.RESULT_OK)
    }
    DisposableEffect(play, launcher) {
        play.confirmationLauncher = launcher
        onDispose {
            play.confirmationLauncher = null
            play.confirmationClosed()
        }
    }
}

/**
 * Live [PlayAssetPackDeliverySource] powered by Google Play's [AssetPackManager].
 * Registers a single [AssetPackStateUpdateListener] on creation and unregisters
 * it on [close].
 */
internal class AndroidPlayAssetPackDeliverySource(
    private val manager: AssetPackManager,
) : PlayAssetPackDeliverySource {
    private val closed = AtomicBoolean(false)

    /** Decision 2250: what Play's dialog is opened with, while a screen lends it ([PlayConfirmationDialogHost]). */
    @Volatile
    var confirmationLauncher: ActivityResultLauncher<IntentSenderRequest>? = null

    /** Whether the dialog is open: a second tap does not open another. */
    private val isAsking = AtomicBoolean(false)

    private val states: Map<PlayRegionalAssetPack, MutableStateFlow<PlayAssetPackStatus>> =
        EnumMap<PlayRegionalAssetPack, MutableStateFlow<PlayAssetPackStatus>>(PlayRegionalAssetPack::class.java).apply {
            for (pack in PlayRegionalAssetPack.entries) {
                val installed = installedPath(pack)
                val initial = if (installed != null) {
                    PlayAssetPackStatus.Completed(installed)
                } else {
                    PlayAssetPackStatus.NotInstalled
                }
                put(pack, MutableStateFlow(initial))
            }
        }

    private val listener = AssetPackStateUpdateListener { state -> applyState(state) }

    init {
        try {
            manager.registerListener(listener)
        } catch (_: Throwable) {
            // Safe no-op when Play Core cannot attach a listener in non-Play environments.
        }
    }

    override val isAvailable: Boolean
        get() = !closed.get()

    override fun packAssetsPath(pack: PlayRegionalAssetPack): File? = installedPath(pack)

    override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> =
        states.getValue(pack).asStateFlow()

    override fun fetch(pack: PlayRegionalAssetPack): Boolean {
        if (closed.get()) return false
        installedPath(pack)?.let { path ->
            states.getValue(pack).value = PlayAssetPackStatus.Completed(path)
            return true
        }
        // Decision 2609: the other layer's download of the same pack is joined, its progress kept.
        val state = states.getValue(pack)
        while (true) {
            val now = state.value
            if (now.isComing) return true
            if (state.compareAndSet(now, PlayAssetPackStatus.Pending)) break
        }
        return runCatching {
            manager.fetch(listOf(pack.packName))
                .addOnSuccessListener { result ->
                    result.packStates()[pack.packName]?.let(::applyState)
                }
                .addOnFailureListener { error ->
                    applyFailure(pack, error)
                }
            true
        }.getOrElse { error ->
            applyFailure(pack, error)
            false
        }
    }

    /** Asked of Play already, and it goes on by itself: unlike one that waits for the player's word. */
    private val PlayAssetPackStatus.isComing: Boolean
        get() = isUnderWay && this !is PlayAssetPackStatus.RequiresUserConfirmation

    override fun cancel(pack: PlayRegionalAssetPack): Boolean {
        if (closed.get()) return false
        return runCatching {
            val result = manager.cancel(listOf(pack.packName))
            val updated = result.packStates()[pack.packName]
            if (updated != null) {
                applyState(updated)
            } else {
                states.getValue(pack).value = PlayAssetPackStatus.Canceled
            }
            true
        }.getOrElse {
            states.getValue(pack).value = PlayAssetPackStatus.Canceled
            false
        }
    }

    override fun showConfirmation(): Boolean {
        if (closed.get()) return false
        val launcher = confirmationLauncher ?: return false
        if (!isAsking.compareAndSet(false, true)) return true
        val isShown = runCatching { manager.showConfirmationDialog(launcher) }.getOrDefault(false)
        if (!isShown) isAsking.set(false)
        return isShown
    }

    /** The dialog was answered, or went away with its screen. */
    fun confirmationClosed() {
        isAsking.set(false)
    }

    override suspend fun remove(pack: PlayRegionalAssetPack): Boolean {
        if (closed.get()) return false
        val isRemoved = try {
            suspendCancellableCoroutine { waiting ->
                manager.removePack(pack.packName)
                    .addOnCompleteListener(Executor { it.run() }) { task ->
                        if (waiting.isActive) waiting.resume(task.isSuccessful)
                    }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Throwable) {
            false
        }
        if (isRemoved && !closed.get()) states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
        return isRemoved
    }

    override fun refresh() {
        if (closed.get()) return
        for (pack in PlayRegionalAssetPack.entries) {
            val path = installedPath(pack)
            if (path != null) {
                states.getValue(pack).value = PlayAssetPackStatus.Completed(path)
            }
        }
        try {
            manager.getPackStates(PlayRegionalAssetPack.entries.map { it.packName })
                .addOnSuccessListener { result ->
                    if (closed.get()) return@addOnSuccessListener
                    for ((name, state) in result.packStates()) {
                        val pack = PlayRegionalAssetPack.ofPackName(name) ?: continue
                        // Do not overwrite an already-installed pack with an offline error during passive refresh.
                        if (state.status() == AssetPackStatus.FAILED && installedPath(pack) != null) continue
                        applyState(state)
                    }
                }
        } catch (_: Throwable) {
            // Safe no-op offline or in non-Play installs.
        }
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            try {
                manager.unregisterListener(listener)
            } catch (_: Throwable) {
                // Safe no-op on shutdown.
            }
        }
    }

    private fun installedPath(pack: PlayRegionalAssetPack): File? =
        runCatching {
            manager.getPackLocation(pack.packName)
                ?.assetsPath()
                ?.takeIf { it.isNotBlank() }
                ?.let(::File)
                ?.takeIf { it.isDirectory }
        }.getOrNull()

    private fun applyState(state: AssetPackState) {
        if (closed.get()) return
        val pack = PlayRegionalAssetPack.ofPackName(state.name()) ?: return
        val next = when (state.status()) {
            AssetPackStatus.PENDING -> PlayAssetPackStatus.Pending
            AssetPackStatus.DOWNLOADING -> PlayAssetPackStatus.Downloading(
                bytesDownloaded = state.bytesDownloaded().coerceAtLeast(0L),
                totalBytes = state.totalBytesToDownload().takeIf { it > 0L } ?: -1L,
            )
            AssetPackStatus.TRANSFERRING -> PlayAssetPackStatus.Transferring
            AssetPackStatus.COMPLETED -> {
                val path = installedPath(pack)
                if (path != null) {
                    PlayAssetPackStatus.Completed(path)
                } else {
                    PlayAssetPackStatus.Failed(PlayAssetPackError.INTERNAL_ERROR)
                }
            }
            AssetPackStatus.WAITING_FOR_WIFI -> PlayAssetPackStatus.WaitingForWifi
            AssetPackStatus.REQUIRES_USER_CONFIRMATION -> PlayAssetPackStatus.RequiresUserConfirmation
            AssetPackStatus.CANCELED -> PlayAssetPackStatus.Canceled
            AssetPackStatus.FAILED -> failedPlayStatus(
                error = mapPlayAssetPackErrorCode(state.errorCode()),
                errorCode = state.errorCode(),
                totalBytes = state.totalBytesToDownload().takeIf { it > 0L },
            )
            AssetPackStatus.NOT_INSTALLED,
            AssetPackStatus.UNKNOWN,
            -> {
                val path = installedPath(pack)
                if (path != null) PlayAssetPackStatus.Completed(path) else PlayAssetPackStatus.NotInstalled
            }
            else -> PlayAssetPackStatus.NotInstalled
        }
        states.getValue(pack).value = next
    }

    private fun applyFailure(pack: PlayRegionalAssetPack, throwable: Throwable) {
        if (closed.get()) return
        val code = (throwable as? AssetPackException)?.errorCode
        val error = if (code != null && code != AssetPackErrorCode.NO_ERROR) {
            mapPlayAssetPackErrorCode(code)
        } else {
            PlayAssetPackError.PLAY_STORE_UNAVAILABLE
        }
        states.getValue(pack).value = failedPlayStatus(error = error, errorCode = code)
    }
}
