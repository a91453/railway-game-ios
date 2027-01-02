package io.github.a91453.railwaygame

import java.io.File
import java.util.EnumMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/** Decision 2609: a [PlayAssetPackDeliverySource] that does as it is told, for the coordinators' and the hub's tests. */
internal class FakePlayDelivery : PlayAssetPackDeliverySource {
    val fetched = CopyOnWriteArrayList<PlayRegionalAssetPack>()
    val cancelled = CopyOnWriteArrayList<PlayRegionalAssetPack>()

    /** What a fetch comes to; a pack already on its way is joined, as by the real one. */
    @Volatile var onFetch: PlayAssetPackStatus = PlayAssetPackStatus.Pending

    /** Called on the cancelling thread, before the cancel is done. */
    @Volatile var beforeCancel: () -> Unit = {}

    private val states = EnumMap<PlayRegionalAssetPack, MutableStateFlow<PlayAssetPackStatus>>(PlayRegionalAssetPack::class.java).apply {
        for (pack in PlayRegionalAssetPack.entries) put(pack, MutableStateFlow(PlayAssetPackStatus.NotInstalled))
    }

    fun tell(pack: PlayRegionalAssetPack, status: PlayAssetPackStatus) {
        states.getValue(pack).value = status
    }

    override fun packAssetsPath(pack: PlayRegionalAssetPack): File? = null

    override fun status(pack: PlayRegionalAssetPack): StateFlow<PlayAssetPackStatus> = states.getValue(pack)

    override fun fetch(pack: PlayRegionalAssetPack): Boolean {
        if (!states.getValue(pack).value.isUnderWay) tell(pack, onFetch)
        // Last: a test that waits for it tells the next status.
        fetched += pack
        return true
    }

    override fun cancel(pack: PlayRegionalAssetPack): Boolean {
        beforeCancel()
        cancelled += pack
        tell(pack, PlayAssetPackStatus.Canceled)
        return true
    }
}
