package io.github.a91453.railwaygame

import android.content.res.AssetManager
import java.io.FileInputStream
import java.lang.ref.SoftReference
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.ConcurrentHashMap

/**
 * Decision 2287: what came with the game itself, read by its path among the
 * assets: the APK's own, and those of an install-time asset pack
 * ([PlayInstallTimeAssetPack]), which Google Play installs beside the APK and
 * which has no folder to give a `File` of.
 */
interface InstalledSceneAssets {
    /** The whole of the asset at [path], `null` when this copy of the game has none. Never throws. */
    fun open(path: String): ByteBuffer?
}

/**
 * [InstalledSceneAssets] by the app's own [AssetManager]. A stored asset (the
 * build leaves `.m3da` uncompressed) is mapped where it lies in its APK, so only
 * the pages read cost memory (decision 1758); a compressed one is read whole.
 * Decision 2609: either is done once for the whole app, not at each [open].
 */
class AndroidInstalledSceneAssets(private val assets: AssetManager) : InstalledSceneAssets {
    override fun open(path: String): ByteBuffer? = opened.open(path) {
        runCatching { map(path) }.getOrNull()
            ?: runCatching { ByteBuffer.wrap(assets.open(path).use { it.readBytes() }).asReadOnlyBuffer() }.getOrNull()
    }

    /** The mapping outlives the descriptor it was made from. */
    private fun map(path: String): ByteBuffer = assets.openFd(path).use { asset ->
        FileInputStream(asset.fileDescriptor).use { input ->
            input.channel.map(FileChannel.MapMode.READ_ONLY, asset.startOffset, asset.length)
        }
    }

    private companion object {
        /** What an app's assets are does not change while it runs, so every reader has the same. */
        val opened = OpenedSceneAssets()
    }
}

/**
 * Decision 2609: one read-only buffer for each asset, which every reader gets a
 * view of with a position of its own. Held softly: when memory runs short and
 * no reader has it, it goes, and is opened anew when next asked for.
 */
internal class OpenedSceneAssets {
    private val buffers = ConcurrentHashMap<String, SoftReference<ByteBuffer>>()

    /** What [load] gave for [path], now or earlier; `null`, and nothing kept, when it has none. */
    fun open(path: String, load: () -> ByteBuffer?): ByteBuffer? {
        var found: ByteBuffer? = null
        buffers.compute(path) { _, kept ->
            val earlier = kept?.get()
            found = earlier ?: load()
            if (earlier != null) kept else found?.let(::SoftReference)
        }
        return found?.duplicate()
    }
}
