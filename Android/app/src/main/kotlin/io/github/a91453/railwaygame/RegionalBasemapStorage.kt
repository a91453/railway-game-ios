package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.nio.file.Files

/**
 * Decision 1745: one folder of a 2D base map pack as [RegionalBasemapStorage]
 * found it. [bytes] are the whole `basemap.pmtiles` and `terrain.pmtiles` in
 * use (the external copy when it is whole, else the local one);
 * [remnantFiles] are only what lies under the app's own pack folder.
 */
data class BasemapFolderInspection(
    val folder: BasemapPackFolder,
    /** Whether a whole `basemap.pmtiles` was found. */
    val hasBasemap: Boolean,
    val bytes: Long,
    /** At least one whole file in use came from the folder's external, read-only root. */
    val isExternallyManaged: Boolean,
    /** The external root holds a base map or terrain file that is not whole: Play has to remove that pack. */
    val externalDamaged: Boolean,
    /** Damaged `.pmtiles` and `.part` files under `filesDir/assetpacks/mappacks/<folder>/`. */
    val remnantFiles: List<File>,
    val remnantBytes: Long,
    /** Whether a `.part` lies among [remnantFiles]. */
    val hasPartial: Boolean,
    /** Whether a damaged (not `.part`) file lies among [remnantFiles]. */
    val hasDamaged: Boolean,
)

/** Decision 1745: one launch map's 2D base map and hill shading on the disk. */
data class RegionalBasemapInspection(
    val map: RegionalBasemapMap,
    val status: RegionalPackStatus,
    /** Every whole base map and terrain file of the map's folders (bundled ones for Taiwan). */
    val bytes: Long,
    /** Damaged and unfinished files under the app's own pack folder; never anything in an external root. */
    val remnantBytes: Long,
    /** Any file in use lives in a Play Asset Delivery root: removing it goes through Play, not a file delete. */
    val isExternallyManaged: Boolean,
    val folders: List<BasemapFolderInspection>,
    /** The app's own whole files in use (not external ones): what removing the map would delete directly. */
    val localInstalledFiles: List<File> = emptyList(),
) {
    /** Play Asset Delivery packs this map's whole files come from, in folder order. */
    val externalPackNames: List<String>
        get() = folders.filter { it.isExternallyManaged }.map { it.folder.padPackName }

    /** Play Asset Delivery packs holding a file that is not whole. */
    val damagedExternalPackNames: List<String>
        get() = folders.filter { it.externalDamaged }.map { it.folder.padPackName }

    val remnantFiles: List<File> get() = folders.flatMap { it.remnantFiles }
}

/**
 * Decision 1745: read-only storage figures of the five launch maps' 2D base
 * maps (decision 1744's [RegionalBasemapPackLocator]). Taiwan's are in the
 * APK; each other map's main folder and prefecture parts are read under their
 * external root first, then under `filesDir/assetpacks/mappacks/`. Nothing
 * here writes, moves or removes a file, and nothing throws.
 */
object RegionalBasemapStorage {
    const val BUNDLED_BASEMAP_ASSET = "basemap/taiwan.pmtiles"
    const val BUNDLED_TERRAIN_ASSET = "basemap/taiwan_terrain.pmtiles"
    private val PACK_FILES = listOf(RegionalBasemapPackLocator.BASEMAP_FILE, RegionalBasemapPackLocator.TERRAIN_FILE)

    /** Every launch map, in [RegionalBasemapMap]'s order. */
    fun inspect(
        managedRoot: File?,
        externalRoots: Map<String, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { null },
    ): List<RegionalBasemapInspection> =
        RegionalBasemapMap.entries.map { inspect(it, managedRoot, externalRoots, bundledAssetSize) }

    fun inspect(
        map: RegionalBasemapMap,
        managedRoot: File?,
        externalRoots: Map<String, File> = emptyMap(),
        bundledAssetSize: (assetPath: String) -> Long? = { null },
    ): RegionalBasemapInspection {
        val main = map.main
        if (main == null) {
            val bytes = listOf(BUNDLED_BASEMAP_ASSET, BUNDLED_TERRAIN_ASSET)
                .sumOf { path -> (runCatching { bundledAssetSize(path) }.getOrNull() ?: 0L).coerceAtLeast(0L) }
            return RegionalBasemapInspection(map, RegionalPackStatus.BUNDLED, bytes, 0L, false, emptyList())
        }
        val externalCanon = externalRoots.values.mapNotNull { canonical(it) }
        val localInstalled = mutableListOf<File>()
        val folders = (listOf(main) + map.parts).map { folder ->
            inspectFolder(folder, managedRoot, externalRoots, externalCanon, localInstalled)
        }
        val mainInspection = folders.first()
        val status = when {
            mainInspection.hasBasemap -> RegionalPackStatus.INSTALLED
            mainInspection.hasDamaged || mainInspection.externalDamaged -> RegionalPackStatus.DAMAGED
            folders.any { it.hasPartial || it.hasBasemap } -> RegionalPackStatus.PARTIAL
            folders.any { it.hasDamaged || it.externalDamaged } -> RegionalPackStatus.DAMAGED
            else -> RegionalPackStatus.NOT_INSTALLED
        }
        return RegionalBasemapInspection(
            map = map,
            status = status,
            bytes = folders.sumOf { it.bytes },
            remnantBytes = folders.sumOf { it.remnantBytes },
            isExternallyManaged = folders.any { it.isExternallyManaged },
            folders = folders,
            localInstalledFiles = localInstalled.toList(),
        )
    }

    private fun inspectFolder(
        folder: BasemapPackFolder,
        managedRoot: File?,
        externalRoots: Map<String, File>,
        externalCanon: List<File>,
        localInstalled: MutableList<File>,
    ): BasemapFolderInspection {
        val external = externalRoots[folder.padPackName]
            ?: PlayRegionalAssetPack.ofBasemapFolder(folder)?.packName?.let { externalRoots[it] }
        var bytes = 0L
        var fromExternal = false
        var externalDamaged = false
        var hasBasemap = false
        for (name in PACK_FILES) {
            val externalCandidates = listOfNotNull(
                external?.let { File(File(it, folder.directory), name) },
                external?.let { File(File(File(it, "mappacks"), folder.directory), name) },
                external?.let { File(it, name) },
            )
            val externalChecks = externalCandidates.map { it to check(it) }
            val externalWhole = externalChecks.firstOrNull { it.second.isValid }
            if (externalWhole == null && externalChecks.any { (file, c) -> c.problem != PmtilesHeaderProblem.MISSING && isFile(file) }) {
                externalDamaged = true
            }
            val local = managedRoot?.let { File(File(it, folder.directory), name) }
            val localWhole = local?.takeIf { externalWhole == null && check(it).isValid && !isUnder(it, externalCanon) }
            val chosen = externalWhole?.first ?: localWhole
            if (chosen != null) {
                bytes += runCatching { chosen.length() }.getOrDefault(0L)
                if (name == RegionalBasemapPackLocator.BASEMAP_FILE) hasBasemap = true
                if (externalWhole != null) fromExternal = true else localInstalled += chosen
            }
        }
        val remnants = remnantFiles(folder, managedRoot, externalCanon)
        return BasemapFolderInspection(
            folder = folder,
            hasBasemap = hasBasemap,
            bytes = bytes,
            isExternallyManaged = fromExternal,
            externalDamaged = externalDamaged,
            remnantFiles = remnants,
            remnantBytes = remnants.sumOf { runCatching { it.length() }.getOrDefault(0L) },
            hasPartial = remnants.any { it.name.endsWith(RegionalBasemapPackLocator.PART_SUFFIX) },
            hasDamaged = remnants.any { !it.name.endsWith(RegionalBasemapPackLocator.PART_SUFFIX) },
        )
    }

    /**
     * What a cleanup may remove in [folder]'s local directory: its direct
     * children that are regular files (not links), named `*.part` or a
     * `*.pmtiles` that is not a whole v3 archive, and none inside an external
     * root.
     */
    fun remnantFiles(folder: BasemapPackFolder, managedRoot: File?, externalCanon: List<File> = emptyList()): List<File> =
        directRemnants(managedRoot?.let { File(it, folder.directory) }, externalCanon)

    /** Stray `.part` and damaged `.pmtiles` files lying directly in [managedRoot] itself, in no map's folder. */
    fun strayRemnantFiles(managedRoot: File?, externalRoots: Map<String, File> = emptyMap()): List<File> =
        directRemnants(managedRoot, externalRoots.values.mapNotNull { canonical(it) })

    private fun directRemnants(dir: File?, externalCanon: List<File>): List<File> = runCatching {
        val root = dir?.let { canonical(it) } ?: return emptyList()
        if (!root.isDirectory || isUnder(root, externalCanon)) return emptyList()
        val children = root.listFiles() ?: return emptyList()
        children.filter { file ->
            val name = file.name
            val part = name.endsWith(RegionalBasemapPackLocator.PART_SUFFIX)
            (part || name.endsWith(PMTILES_EXTENSION)) &&
                !Files.isSymbolicLink(file.toPath()) &&
                file.isFile &&
                canonical(file)?.parentFile == root &&
                (part || !check(file).isValid)
        }.sortedBy { it.name }
    }.getOrDefault(emptyList())

    private const val PMTILES_EXTENSION = ".pmtiles"

    private fun check(file: File): PmtilesHeaderCheck =
        runCatching { RegionalBasemapPackLocator.validatePmtilesHeader(file) }
            .getOrDefault(PmtilesHeaderCheck(PmtilesHeaderProblem.UNREADABLE))

    private fun isFile(file: File): Boolean = runCatching { file.isFile }.getOrDefault(false)

    internal fun isUnder(file: File, roots: List<File>): Boolean {
        if (roots.isEmpty()) return false
        var probe: File? = canonical(file) ?: return false
        while (probe != null) {
            if (probe in roots) return true
            probe = probe.parentFile
        }
        return false
    }

    internal fun canonical(file: File): File? =
        try {
            file.canonicalFile
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }
}
