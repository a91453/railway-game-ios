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
 * space, the live regions' 3D packs and what a cleanup could free. Reading
 * never changes a file; [cleanupRemnants] removes only `.part` files and
 * damaged `.m3da` files lying directly in the pack folder.
 */
object MapPackStorageAdvisor {
    fun inspect(
        packRoot: File,
        bundledEstimateBytes: Long,
        probe: StorageSpaceProbe,
        externalRoots: Map<RegionalM3daPack, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { path -> bundledEstimateBytes.takeIf { path == Scene3DAsset.TAIPEI_PACK_PATH } },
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
 * Decision 1745: a launch map as the storage tab lists it, with its 2D base
 * map ([RegionalBasemapMap], decision 1744) and its 3D packs
 * ([RegionalM3daPack], decision 1717; Taiwan has three, all with the game: Taipei's
 * in the APK, the others in an install-time pack, decision 2287).
 */
enum class LaunchStorageRegion(
    val regionId: String,
    val basemap: RegionalBasemapMap,
    val scenePacks: List<RegionalM3daPack>,
) {
    TAIWAN("taiwan", RegionalBasemapMap.TAIWAN, listOf(RegionalM3daPack.TAIPEI, RegionalM3daPack.TAIPEI_NORTH, RegionalM3daPack.TAIWAN_SOUTH)),
    HONG_KONG("hongKong", RegionalBasemapMap.HONG_KONG, listOf(RegionalM3daPack.HONG_KONG)),
    FUKUOKA("fukuoka", RegionalBasemapMap.KYUSHU, listOf(RegionalM3daPack.KYUSHU)),
    KANSAI("jp-kansai", RegionalBasemapMap.KANSAI, listOf(RegionalM3daPack.KANSAI)),
    ROVANIEMI("rovaniemi", RegionalBasemapMap.ROVANIEMI, listOf(RegionalM3daPack.ROVANIEMI)),
    ;

    companion object {
        /** Decision 2510: matches both the launch id and GameCore aliases (e.g. `kyushu`, `kansai`). */
        fun of(regionId: String?): LaunchStorageRegion? =
            regionId?.let { id -> entries.firstOrNull { it.regionId == id || id in it.basemap.regionIds } }
    }
}

/**
 * Decision 1745: the Play Asset Delivery pack a 3D pack would come in
 * (`scene3d_` and the region key in snake case: letters, digits and
 * underscores only, as Play requires).
 */
val RegionalM3daPack.padPackName: String
    get() = "scene3d_" + regionKey.replace(Regex("([a-z])([A-Z])"), "$1_$2").lowercase()

/** Decision 1745: one launch map's 2D and 3D packs together. */
data class CombinedRegionStorageRow(
    val region: LaunchStorageRegion,
    val basemapStatus: RegionalPackStatus,
    val basemapBytes: Long,
    val basemapRemnantBytes: Long,
    val sceneStatus: RegionalPackStatus,
    val sceneBytes: Long,
    val sceneRemnantBytes: Long,
    /** A pack in use lives in a Play Asset Delivery root: Play removes it, never a file delete. */
    val isExternallyManaged: Boolean,
    /** Those packs' names as Play knows them (decision 2250), 2D first. */
    val externalPackNames: List<String>,
) {
    val totalBytes: Long get() = basemapBytes + sceneBytes

    /** Damaged and unfinished files of this map under the app's own folders. */
    val remnantBytes: Long get() = basemapRemnantBytes + sceneRemnantBytes
}

/**
 * Decision 1745: what a cleanup would do. [localFilesToDelete] lie under the
 * app's own pack folders and may be deleted directly; [padPacksToRemove] are
 * Play Asset Delivery packs, by the names Play knows (decision 2250), to hand
 * to Play's `removePack`, never deleted file by file.
 */
data class CombinedCleanupPlan(
    val localFilesToDelete: List<File>,
    val localBytes: Long,
    val padPacksToRemove: List<String>,
    /** Decision 2510: on-disk bytes per pack in [padPacksToRemove] (from known external roots). */
    val padBytesByPack: Map<String, Long> = emptyMap(),
) {
    /** Total on-disk bytes across [padPacksToRemove]. */
    val padBytes: Long get() = padBytesByPack.values.sum()
}

/** Decision 1745: the storage tab's 2D and 3D figures of the five launch maps. */
data class CombinedMapPackStorageReport(
    /** Negative when the device would not say. */
    val freeBytes: Long,
    val totalDeviceBytes: Long,
    val tier: StorageSpaceTier?,
    val rows: List<CombinedRegionStorageRow>,
    /** Every bundled and installed 2D and 3D byte of the launch maps. */
    val totalInstalledBytes: Long,
    /** Every damaged and unfinished map file a cleanup may delete, stray ones included. */
    val totalRemnantBytes: Long,
    /** The remnant-only cleanup: local remnants, and Play packs whose files are not whole. */
    val cleanup: CombinedCleanupPlan,
)

/** Decision 1745: [MapPackStorageAdvisor]'s 2D-and-3D additions; the 3D-only calls above stay as they were. */
fun MapPackStorageAdvisor.inspectCombined(
    sceneRoot: File,
    basemapRoot: File,
    probe: StorageSpaceProbe,
    sceneExternalRoots: Map<RegionalM3daPack, File> = emptyMap(),
    basemapExternalRoots: Map<String, File> = emptyMap(),
    bundledAssetSize: (assetPath: String) -> Long? = { null },
): CombinedMapPackStorageReport {
    val scenes = runCatching { RegionalM3daPackLocator.inspect(sceneRoot, sceneExternalRoots, bundledAssetSize) }
        .getOrDefault(emptyList()).associateBy { it.pack }
    val basemaps = RegionalBasemapStorage.inspect(basemapRoot, basemapExternalRoots, bundledAssetSize).associateBy { it.map }
    val rows = LaunchStorageRegion.entries.map { region ->
        val basemap = basemaps[region.basemap]
        val packs = region.scenePacks.mapNotNull { scenes[it] }
        val sceneExternal = region.scenePacks.filter { isSceneExternal(it, sceneExternalRoots) }.map { it.padPackName }
        val basemapExternal = basemap?.externalPackNames.orEmpty()
        CombinedRegionStorageRow(
            region = region,
            basemapStatus = basemap?.status ?: RegionalPackStatus.NOT_INSTALLED,
            basemapBytes = basemap?.bytes ?: 0L,
            basemapRemnantBytes = basemap?.remnantBytes ?: 0L,
            sceneStatus = combinedStatus(packs.map { it.status }),
            sceneBytes = packs.sumOf { it.bytes },
            sceneRemnantBytes = packs.sumOf { it.remnantBytes },
            isExternallyManaged = basemapExternal.isNotEmpty() || sceneExternal.isNotEmpty(),
            externalPackNames = (basemapExternal + sceneExternal).map(::playPackName).distinct(),
        )
    }
    val plan = planCombinedCleanup(sceneRoot, basemapRoot, sceneExternalRoots, basemapExternalRoots)
    val free = runCatching { probe.availableBytes() }.getOrDefault(-1L)
    val total = runCatching { probe.totalBytes() }.getOrDefault(-1L)
    return CombinedMapPackStorageReport(
        freeBytes = free,
        totalDeviceBytes = total,
        tier = StorageSpaceTier.of(free),
        rows = rows,
        totalInstalledBytes = rows.sumOf { it.totalBytes },
        totalRemnantBytes = plan.localBytes,
        cleanup = plan,
    )
}

/**
 * Decision 1745: what a cleanup would remove. Always: the `.part` and
 * damaged files under the app's own 3D and 2D pack folders, and the Play
 * packs whose 2D files are not whole. For each map of [removeRegions] too:
 * its own installed files (deleted directly) and its Play packs (removed by
 * Play), one with nothing usable in it too; Taiwan's bundled maps are never
 * listed, nor is a pack installed with the game ([PlayInstallTimeAssetPack],
 * decision 2287). Nothing is removed here.
 */
fun MapPackStorageAdvisor.planCombinedCleanup(
    sceneRoot: File,
    basemapRoot: File,
    sceneExternalRoots: Map<RegionalM3daPack, File> = emptyMap(),
    basemapExternalRoots: Map<String, File> = emptyMap(),
    removeRegions: Set<LaunchStorageRegion> = emptySet(),
): CombinedCleanupPlan {
    val basemaps = RegionalBasemapStorage.inspect(basemapRoot, basemapExternalRoots)
    val local = LinkedHashSet<File>()
    local += runCatching { remnantFiles(sceneRoot) }.getOrDefault(emptyList())
    basemaps.forEach { local += it.remnantFiles }
    local += RegionalBasemapStorage.strayRemnantFiles(basemapRoot, basemapExternalRoots)
    val pad = LinkedHashSet<String>()
    basemaps.forEach { pad += it.damagedExternalPackNames }
    // Decision 2510: a Play pack holding a damaged 3D .m3da file is also queued for Play's removePack.
    for (pack in RegionalM3daPack.entries) {
        if (isSceneExternalDamaged(pack, sceneExternalRoots)) {
            pad += pack.padPackName
        }
    }
    for (region in LaunchStorageRegion.entries.filter { it in removeRegions }) {
        PlayRegionalAssetPack.ofLaunchRegion(region)?.packName?.takeIf { it in basemapExternalRoots }?.let { pad += it }
        basemaps.firstOrNull { it.map == region.basemap }?.let { inspection ->
            local += inspection.localInstalledFiles
            pad += inspection.externalPackNames
        }
        for (pack in region.scenePacks.filter { !it.isBundledInApk }) {
            if (isSceneExternal(pack, sceneExternalRoots)) {
                pad += pack.padPackName
            } else {
                val file = File(sceneRoot, pack.fileName)
                if (runCatching { RegionalM3daPackLocator.validateM3daHeader(file).isValid }.getOrDefault(false)) local += file
            }
        }
    }
    val files = local.filter { file -> !RegionalBasemapStorage.isUnder(file, externalCanonicals(sceneExternalRoots, basemapExternalRoots)) }
    val normalizedPadPacks = pad
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .filterNot(PlayInstallTimeAssetPack::holds)
        .map(::playPackName)
        .distinct()
    val padBytesByPack = computePadBytesByPack(normalizedPadPacks, sceneExternalRoots, basemapExternalRoots)
    return CombinedCleanupPlan(
        localFilesToDelete = files,
        localBytes = files.sumOf { runCatching { it.length() }.getOrDefault(0L) },
        padPacksToRemove = normalizedPadPacks,
        padBytesByPack = padBytesByPack,
    )
}

/**
 * Decision 1745: removes the `.part` and damaged `.pmtiles` files of the 2D
 * pack folders under [basemapRoot] (each map folder's direct children, and
 * the root's own). Whole files, links, folders, any external root and any
 * saves' folder are never touched.
 */
fun MapPackStorageAdvisor.cleanupBasemapRemnants(
    basemapRoot: File,
    basemapExternalRoots: Map<String, File> = emptyMap(),
): CleanupResult {
    var probe: File? = RegionalBasemapStorage.canonical(basemapRoot) ?: basemapRoot.absoluteFile
    while (probe != null) {
        if (probe.name == SaveSlotRepository.SAVES_FOLDER) return CleanupResult(0, 0L, 0, refused = true)
        probe = probe.parentFile
    }
    val files = RegionalBasemapStorage.inspect(basemapRoot, basemapExternalRoots).flatMap { it.remnantFiles } +
        RegionalBasemapStorage.strayRemnantFiles(basemapRoot, basemapExternalRoots)
    var deleted = 0
    var freed = 0L
    var failed = 0
    for (file in files) {
        val bytes = runCatching { file.length() }.getOrDefault(0L)
        if (runCatching { file.delete() }.getOrDefault(false)) {
            deleted += 1
            freed += bytes
        } else {
            failed += 1
        }
    }
    return CleanupResult(deleted, freed, failed)
}

/** Decision 2250: [name] as Play knows the pack: a region's folders and 3D packs all come in its one. */
private fun playPackName(name: String): String = PlayRegionalAssetPack.ofStoredName(name.trim())?.packName ?: name.trim()

private fun isSceneExternal(pack: RegionalM3daPack, roots: Map<RegionalM3daPack, File>): Boolean =
    roots[pack]?.let { RegionalM3daPackLocator.resolveExternalPackFile(pack, it) } != null

/** Decision 2510: an external root holds a `.m3da` candidate for [pack], none of which passes header validation. */
private fun isSceneExternalDamaged(pack: RegionalM3daPack, roots: Map<RegionalM3daPack, File>): Boolean {
    val root = roots[pack] ?: return false
    if (RegionalM3daPackLocator.resolveExternalPackFile(pack, root) != null) return false
    return RegionalM3daPackLocator.externalCandidates(pack, root).any { file ->
        runCatching { file.isFile }.getOrDefault(false) &&
            !runCatching { RegionalM3daPackLocator.validateM3daHeader(file).isValid }.getOrDefault(false)
    }
}

/** Decision 2510: sums on-disk bytes per pack in [padPacks], deduplicating shared canonical roots. */
private fun computePadBytesByPack(
    padPacks: List<String>,
    sceneExternalRoots: Map<RegionalM3daPack, File>,
    basemapExternalRoots: Map<String, File>,
): Map<String, Long> = buildMap {
    for (packName in padPacks) {
        val pack = PlayRegionalAssetPack.ofStoredName(packName) ?: continue
        val roots = LinkedHashSet<File>()
        sceneExternalRoots[pack.m3daPack]?.let { RegionalBasemapStorage.canonical(it) ?: it }?.let { roots += it }
        basemapExternalRoots[pack.packName]?.let { RegionalBasemapStorage.canonical(it) ?: it }?.let { roots += it }
        for (folder in pack.basemapFolders) {
            basemapExternalRoots[folder.padPackName]?.let { RegionalBasemapStorage.canonical(it) ?: it }?.let { roots += it }
        }
        val bytes = roots.sumOf { dir ->
            runCatching { dir.walkTopDown().filter { it.isFile }.sumOf { it.length() } }.getOrDefault(0L)
        }
        put(packName, bytes)
    }
}

private fun externalCanonicals(scene: Map<RegionalM3daPack, File>, basemap: Map<String, File>): List<File> =
    (scene.values + basemap.values).mapNotNull { RegionalBasemapStorage.canonical(it) }

/** Decision 1745: several packs as one: built-in, else installed, damaged, unfinished, or not there. */
internal fun combinedStatus(statuses: List<RegionalPackStatus>): RegionalPackStatus = when {
    RegionalPackStatus.BUNDLED in statuses -> RegionalPackStatus.BUNDLED
    RegionalPackStatus.INSTALLED in statuses -> RegionalPackStatus.INSTALLED
    RegionalPackStatus.DAMAGED in statuses -> RegionalPackStatus.DAMAGED
    RegionalPackStatus.PARTIAL in statuses -> RegionalPackStatus.PARTIAL
    else -> RegionalPackStatus.NOT_INSTALLED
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
