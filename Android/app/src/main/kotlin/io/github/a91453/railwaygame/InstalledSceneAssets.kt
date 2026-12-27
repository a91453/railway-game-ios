package io.github.a91453.railwaygame

import android.content.res.AssetManager
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.channels.FileChannel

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
 */
class AndroidInstalledSceneAssets(private val assets: AssetManager) : InstalledSceneAssets {
    override fun open(path: String): ByteBuffer? =
        runCatching { map(path) }.getOrNull()
            ?: runCatching { ByteBuffer.wrap(assets.open(path).use { it.readBytes() }) }.getOrNull()

    /** The mapping outlives the descriptor it was made from. */
    private fun map(path: String): ByteBuffer = assets.openFd(path).use { asset ->
        FileInputStream(asset.fileDescriptor).use { input ->
            input.channel.map(FileChannel.MapMode.READ_ONLY, asset.startOffset, asset.length)
        }
    }
}
