package io.github.a91453.railwaygame

import android.os.StatFs
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.Locale

/** The device's space where the game keeps its files. A negative answer means it could not be read. */
interface StorageSpaceProbe {
    fun availableBytes(): Long
    fun totalBytes(): Long
}

/** [StorageSpaceProbe] by [StatFs] on [dir], or the nearest folder above it that exists. */
class StatFsStorageSpaceProbe(private val dir: File) : StorageSpaceProbe {
    private fun statFs(): StatFs? {
        var probe: File? = dir
        while (probe != null && !probe.exists()) probe = probe.parentFile
        return probe?.let { existing -> runCatching { StatFs(existing.path) }.getOrNull() }
    }

    override fun availableBytes(): Long = runCatching { statFs()?.availableBytes }.getOrNull() ?: -1L

    override fun totalBytes(): Long = runCatching { statFs()?.totalBytes }.getOrNull() ?: -1L
}

/** Decision 1717: how much room the device has left (decision 1619's tiers on iOS). */
enum class StorageSpaceTier {
    /** At least 1 GiB free. */
    COMFORTABLE,
    /** At least 250 MiB free. */
    LOW,
    /** Less than 250 MiB free. */
    CRITICAL,
    ;

    companion object {
        const val COMFORTABLE_MIN_BYTES = 1L shl 30
        const val LOW_MIN_BYTES = 250L shl 20

        /** `null` when the free space could not be read. */
        fun of(availableBytes: Long): StorageSpaceTier? = when {
            availableBytes < 0L -> null
            availableBytes >= COMFORTABLE_MIN_BYTES -> COMFORTABLE
            availableBytes >= LOW_MIN_BYTES -> LOW
            else -> CRITICAL
        }
    }
}

/** One live region's pack in the storage list. */
data class RegionalPackEntry(
    val pack: RegionalM3daPack,
    val status: RegionalPackStatus,
    /** Bundled or installed bytes; 0 for a pack not there or not whole. */
    val bytes: Long,
    /** A damaged file and a `.part` of this pack. */
    val remnantBytes: Long,
)

/** Decision 1717: the storage tab's figures, read off the main thread. */
data class MapPackStorageSnapshot(
    /** Negative when the device would not say. */
    val availableBytes: Long,
    val totalBytes: Long,
    val tier: StorageSpaceTier?,
    val bundledBytes: Long,
    val installedPackBytes: Long,
    /** Every `.part` file and damaged `.m3da` file in the pack folder. */
    val remnantFileCount: Int,
    val reclaimableBytes: Long,
    val entries: List<RegionalPackEntry>,
)

/** What [MapPackStorageAdvisor.cleanupRemnants] did. */
data class CleanupResult(
    val deletedCount: Int,
    val freedBytes: Long,
    val failedCount: Int,
    /** The folder was refused outright (it is the saves' folder, or inside it); nothing was removed. */
    val refused: Boolean = false,
)

/**
 * Decision 1717 (Android counterpart of iOS decision 1619): the device's free
 * space, the six live regions' 3D packs and what a cleanup could free. Reading
 * never changes a file; [cleanupRemnants] removes only `.part` files and
 * damaged `.m3da` files lying directly in the pack folder.
 */
object MapPackStorageAdvisor {
    fun inspect(
        packRoot: File,
        bundledEstimateBytes: Long,
        probe: StorageSpaceProbe,
        externalRoots: Map<RegionalM3daPack, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { bundledEstimateBytes },
    ): MapPackStorageSnapshot {
        val inspections = RegionalM3daPackLocator.inspect(packRoot, externalRoots, bundledAssetSize)
        val entries = inspections.map { RegionalPackEntry(it.pack, it.status, it.bytes, it.remnantBytes) }
        val remnants = remnantFiles(packRoot)
        val available = runCatching { probe.availableBytes() }.getOrDefault(-1L)
        val total = runCatching { probe.totalBytes() }.getOrDefault(-1L)
        return MapPackStorageSnapshot(
            availableBytes = available,
            totalBytes = total,
            tier = StorageSpaceTier.of(available),
            bundledBytes = entries.filter { it.status == RegionalPackStatus.BUNDLED }.sumOf { it.bytes },
            installedPackBytes = entries.filter { it.status == RegionalPackStatus.INSTALLED }.sumOf { it.bytes },
            remnantFileCount = remnants.size,
            reclaimableBytes = remnants.sumOf { it.length() },
            entries = entries,
        )
    }

    /**
     * Removes the `.part` files and damaged `.m3da` files lying directly in
     * [packRoot]. A whole pack, a folder, a link, any other file, anything
     * outside [packRoot] and any saves' folder are never touched; nor is an
     * external, read-only pack root (decision 1737), which this never takes.
     */
    fun cleanupRemnants(packRoot: File): CleanupResult {
        if (isSavesFolder(packRoot)) return CleanupResult(0, 0L, 0, refused = true)
        var deleted = 0
        var freed = 0L
        var failed = 0
        for (file in remnantFiles(packRoot)) {
            val bytes = file.length()
            if (runCatching { file.delete() }.getOrDefault(false)) {
                deleted += 1
                freed += bytes
            } else {
                failed += 1
            }
        }
        return CleanupResult(deleted, freed, failed)
    }

    /** What a cleanup would remove: direct children of [packRoot], regular files, not links. */
    internal fun remnantFiles(packRoot: File): List<File> {
        if (isSavesFolder(packRoot)) return emptyList()
        val root = canonical(packRoot) ?: return emptyList()
        if (!root.isDirectory) return emptyList()
        val children = root.listFiles() ?: return emptyList()
        return children.filter { file ->
            val name = file.name
            val candidate = name.endsWith(RegionalM3daPackLocator.PART_SUFFIX) || name.endsWith(RegionalM3daPackLocator.PACK_EXTENSION)
            candidate &&
                !Files.isSymbolicLink(file.toPath()) &&
                file.isFile &&
                canonical(file)?.parentFile == root &&
                (name.endsWith(RegionalM3daPackLocator.PART_SUFFIX) || !RegionalM3daPackLocator.validateM3daHeader(file).isValid)
        }.sortedBy { it.name }
    }

    /** Whether [dir] is a folder named `saves` or lies inside one. */
    private fun isSavesFolder(dir: File): Boolean {
        var probe: File? = canonical(dir) ?: dir.absoluteFile
        while (probe != null) {
            if (probe.name == SaveSlotRepository.SAVES_FOLDER) return true
            probe = probe.parentFile
        }
        return false
    }

    private fun canonical(file: File): File? =
        try {
            file.canonicalFile
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }
}

/**
 * Decision 1717: a size in decimal megabytes or gigabytes, as iOS's storage
 * card writes it (decision 1619): "0 MB", "<1 MB", "35 MB", "1.25 GB".
 */
fun formatStorageBytes(bytes: Long): String = when {
    bytes <= 0L -> "0 MB"
    bytes < 1_000_000L -> "<1 MB"
    bytes < 1_000_000_000L -> "${Math.round(bytes / 1_000_000.0)} MB"
    else -> String.format(Locale.ROOT, "%.2f GB", bytes / 1_000_000_000.0)
}
