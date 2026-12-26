package io.github.a91453.railwaygame

import android.content.Context
import com.google.android.play.core.assetpacks.AssetPackException
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import java.io.File
import java.util.EnumMap
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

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
 * Live [PlayAssetPackDeliverySource] powered by Google Play's [AssetPackManager].
 * Registers a single [AssetPackStateUpdateListener] on creation and unregisters
 * it on [close].
 */
internal class AndroidPlayAssetPackDeliverySource(
    private val manager: AssetPackManager,
) : PlayAssetPackDeliverySource {
    private val closed = AtomicBoolean(false)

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
        states.getValue(pack).value = PlayAssetPackStatus.Pending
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

    override fun remove(pack: PlayRegionalAssetPack): Boolean {
        if (closed.get()) return false
        return runCatching {
            manager.removePack(pack.packName)
                .addOnSuccessListener {
                    if (!closed.get()) {
                        states.getValue(pack).value = PlayAssetPackStatus.NotInstalled
                    }
                }
            true
        }.getOrDefault(false)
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
            AssetPackStatus.FAILED -> PlayAssetPackStatus.Failed(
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
        states.getValue(pack).value = PlayAssetPackStatus.Failed(error = error, errorCode = code)
    }
}
