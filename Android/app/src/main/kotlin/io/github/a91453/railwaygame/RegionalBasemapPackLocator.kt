package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile

/**
 * Decision 1744: one folder of a map's 2D base map, as iOS's
 * `RailwayGameApp/Resources/MapPacks/` lays them out: [directory] holds
 * `basemap.pmtiles` and, for a map's main folder, `terrain.pmtiles`.
 * [padPackName] is the Play Asset Delivery pack that would carry it (letters,
 * digits and underscores only, as Play requires).
 */
data class BasemapPackFolder(val directory: String) {
    val padPackName: String get() = "mappack_" + directory.replace('-', '_')
}

/**
 * Decision 1744: the 2D base maps of the five launch maps. Taiwan's are in the
 * APK (`assets/basemap/taiwan.pmtiles`, `taiwan_terrain.pmtiles`); the other
 * four come as packs, the Kyushu-Yamaguchi and Kansai ones with a part per
 * prefecture downloaded apart (iOS decision 991), each holding tiles none of
 * the others has.
 */
enum class RegionalBasemapMap(
    val regionIds: Set<String>,
    val main: BasemapPackFolder?,
    val parts: List<BasemapPackFolder>,
) {
    TAIWAN(setOf("taiwan"), main = null, parts = emptyList()),
    HONG_KONG(setOf("hongKong"), BasemapPackFolder("hongkong"), emptyList()),
    KYUSHU(
        setOf("fukuoka", "kyushu"),
        BasemapPackFolder("fukuoka"),
        listOf("kagoshima", "kumamoto", "miyazaki", "nagasaki", "oita", "saga", "yamaguchi").map { BasemapPackFolder("fukuoka-$it") },
    ),
    KANSAI(
        setOf("jp-kansai", "kansai"),
        BasemapPackFolder("kansai"),
        listOf("hyogo", "kyoto", "nara", "shiga", "wakayama").map { BasemapPackFolder("kansai-$it") },
    ),
    ROVANIEMI(setOf("rovaniemi"), BasemapPackFolder("rovaniemi"), emptyList()),
    ;

    val isBundledInApk: Boolean get() = main == null

    companion object {
        /** The map of GameCore's region id, `null` for none, a blank map's or any other region's. */
        fun of(regionId: String?): RegionalBasemapMap? =
            regionId?.let { id -> entries.firstOrNull { id in it.regionIds } }
    }
}

/** Why a file is not a PMTiles v3 archive. */
enum class PmtilesHeaderProblem { MISSING, PARTIAL, UNREADABLE, TOO_SHORT, BAD_MAGIC, BAD_VERSION }

/** [RegionalBasemapPackLocator.validatePmtilesHeader]'s answer: [problem] is `null` for a v3 archive. */
data class PmtilesHeaderCheck(val problem: PmtilesHeaderProblem?, val byteCount: Long = 0L) {
    val isValid: Boolean get() = problem == null
}

/**
 * Decision 1744: the MapLibre addresses the 2D map's style draws from. The
 * Taiwan defaults are the bundled style's own, so [isBundledTaiwan] leaves the
 * style as it is. [partUrls] are the installed prefecture parts, in their
 * folders' order, each drawn as a source of its own (iOS `BaseMapStyle`'s
 * `parts`).
 */
data class ResolvedBasemapSources(
    val regionId: String?,
    val basemapUrl: String = RegionalBasemapPackLocator.BUNDLED_BASEMAP_URL,
    val terrainUrl: String? = RegionalBasemapPackLocator.BUNDLED_TERRAIN_URL,
    val partUrls: List<String> = emptyList(),
) {
    val isBundledTaiwan: Boolean
        get() = basemapUrl == RegionalBasemapPackLocator.BUNDLED_BASEMAP_URL &&
            terrainUrl == RegionalBasemapPackLocator.BUNDLED_TERRAIN_URL &&
            partUrls.isEmpty()
}

/**
 * Decision 1744: finds a launch map's 2D base map and hill shading, the 2D
 * counterpart of [RegionalM3daPackLocator] (decisions 1717 and 1737). A
 * folder is read first under its external, read-only root (where Play Asset
 * Delivery unpacks [BasemapPackFolder.padPackName]), then in
 * `filesDir/assetpacks/mappacks/<folder>/`; a map with no whole base map
 * draws Taiwan's bundled one. A file counts only with a PMTiles v3 header.
 * Nothing here writes or removes a file, and nothing throws.
 */
object RegionalBasemapPackLocator {
    const val PACK_DIRECTORY = "assetpacks/mappacks"
    const val BASEMAP_FILE = "basemap.pmtiles"
    const val TERRAIN_FILE = "terrain.pmtiles"
    const val PART_SUFFIX = ".part"
    const val BUNDLED_BASEMAP_URL = "pmtiles://asset://basemap/taiwan.pmtiles"
    const val BUNDLED_TERRAIN_URL = "pmtiles://asset://basemap/taiwan_terrain.pmtiles"
    private const val MAPPACKS_DIRECTORY = "mappacks"

    /** PMTiles v3's fixed header. */
    const val PMTILES_HEADER_BYTES = 127
    private val PMTILES_MAGIC = "PMTiles".toByteArray(Charsets.US_ASCII)
    private const val PMTILES_VERSION = 3

    fun packRoot(filesDir: File): File = File(filesDir, PACK_DIRECTORY)

    /**
     * Whether [file] starts as a PMTiles v3 archive: at least the 127-byte
     * header, the magic `PMTiles` and version 3. A `.part` file is never one.
     */
    fun validatePmtilesHeader(file: File): PmtilesHeaderCheck {
        if (file.name.endsWith(PART_SUFFIX)) {
            return PmtilesHeaderCheck(PmtilesHeaderProblem.PARTIAL, runCatching { file.length() }.getOrDefault(0L))
        }
        return try {
            if (!file.isFile) return PmtilesHeaderCheck(PmtilesHeaderProblem.MISSING)
            RandomAccessFile(file, "r").use { input ->
                val length = input.length()
                if (length < PMTILES_HEADER_BYTES) return PmtilesHeaderCheck(PmtilesHeaderProblem.TOO_SHORT, length)
                val head = ByteArray(PMTILES_MAGIC.size + 1)
                input.readFully(head)
                if (!PMTILES_MAGIC.indices.all { head[it] == PMTILES_MAGIC[it] }) {
                    return PmtilesHeaderCheck(PmtilesHeaderProblem.BAD_MAGIC, length)
                }
                if (head[PMTILES_MAGIC.size].toInt() != PMTILES_VERSION) {
                    return PmtilesHeaderCheck(PmtilesHeaderProblem.BAD_VERSION, length)
                }
                PmtilesHeaderCheck(null, length)
            }
        } catch (_: IOException) {
            PmtilesHeaderCheck(PmtilesHeaderProblem.UNREADABLE)
        } catch (_: SecurityException) {
            PmtilesHeaderCheck(PmtilesHeaderProblem.UNREADABLE)
        }
    }

    /**
     * Where [fileName] of [folder] may lie, in the order tried: under its
     * external root (`<root>/<folder>/<file>`, `<root>/mappacks/<folder>/<file>`
     * for Decision 2232's unified regional PAD packs, then `<root>/<file>`),
     * then `<managedRoot>/<folder>/<file>`.
     */
    fun candidates(folder: BasemapPackFolder, fileName: String, managedRoot: File?, externalRoots: Map<String, File>): List<File> {
        val external = externalRoots[folder.padPackName]
            ?: PlayRegionalAssetPack.ofBasemapFolder(folder)?.packName?.let { externalRoots[it] }
        return listOfNotNull(
            external?.let { File(File(it, folder.directory), fileName) },
            external?.let { File(File(File(it, MAPPACKS_DIRECTORY), folder.directory), fileName) },
            external?.let { File(it, fileName) },
            managedRoot?.let { File(File(it, folder.directory), fileName) },
        )
    }

    /** The first of [candidates] that is a whole archive, `null` for none. */
    fun resolveFile(folder: BasemapPackFolder, fileName: String, managedRoot: File?, externalRoots: Map<String, File> = emptyMap()): File? =
        runCatching {
            candidates(folder, fileName, managedRoot, externalRoots).firstOrNull { validatePmtilesHeader(it).isValid }
        }.getOrNull()

    /**
     * The sources the 2D map of [regionId] draws: its pack's base map, its
     * hill shading when the pack has it (none otherwise, as iOS draws no
     * shading then) and its installed parts; Taiwan's bundled ones for
     * Taiwan, a blank map, any other region, or a map whose base map is not
     * (yet) whole on the disk. [address] writes a file's address.
     */
    fun resolve(
        regionId: String?,
        managedRoot: File?,
        externalRoots: Map<String, File> = emptyMap(),
        address: (File) -> String = ::pmtilesFileUrl,
    ): ResolvedBasemapSources {
        val bundled = ResolvedBasemapSources(regionId)
        val map = RegionalBasemapMap.of(regionId) ?: return bundled
        val main = map.main ?: return bundled
        val basemap = resolveFile(main, BASEMAP_FILE, managedRoot, externalRoots) ?: return bundled
        val terrain = resolveFile(main, TERRAIN_FILE, managedRoot, externalRoots)
        val parts = map.parts.mapNotNull { resolveFile(it, BASEMAP_FILE, managedRoot, externalRoots) }
        return ResolvedBasemapSources(
            regionId = regionId,
            basemapUrl = address(basemap),
            terrainUrl = terrain?.let(address),
            partUrls = parts.map(address),
        )
    }

    /**
     * Decision 2012: [resolve] for a map that stays open while files are
     * downloaded or taken away. Equal answers mean the very same files, so
     * nothing need be drawn again; a file put in another's place has another
     * address ([pmtilesVersionUrl]). Taiwan's bundled tiles for anything that
     * goes wrong.
     */
    fun resolveLive(regionId: String?, managedRoot: File?, externalRoots: Map<String, File> = emptyMap()): ResolvedBasemapSources =
        runCatching { resolve(regionId, managedRoot, externalRoots, ::pmtilesVersionUrl) }.getOrElse { ResolvedBasemapSources(regionId) }

    /**
     * Decision 2012: the whole base map files [regionId]'s own map is drawn
     * from, its main folder's and then its parts'; none without the main one,
     * and none for Taiwan, whose is in the APK.
     */
    fun basemapFiles(regionId: String?, managedRoot: File?, externalRoots: Map<String, File> = emptyMap()): List<File> {
        val map = RegionalBasemapMap.of(regionId) ?: return emptyList()
        val main = map.main?.let { resolveFile(it, BASEMAP_FILE, managedRoot, externalRoots) } ?: return emptyList()
        return listOf(main) + map.parts.mapNotNull { resolveFile(it, BASEMAP_FILE, managedRoot, externalRoots) }
    }

    /**
     * Decision 2012: [pmtilesFileUrl] of the file as it is now. MapLibre keeps
     * an archive's index by its address for as long as the app runs, and would
     * read a file put in the same place by the old one's. So which letters and
     * digits are percent-encoded tells the file's size and time: MapLibre
     * decodes them all to the same path.
     */
    fun pmtilesVersionUrl(file: File): String {
        val plain = pmtilesFileUrl(file)
        var version = runCatching { (file.lastModified() * 31 + file.length()).hashCode() }.getOrDefault(0)
        val start = plain.lastIndexOf("://") + 3
        val out = ArrayList<String>()
        var at = plain.length - 1
        while (at >= start) {
            val isEncoded = at - 2 >= start && plain[at - 2] == '%'
            if (isEncoded) {
                out.add(plain.substring(at - 2, at + 1))
                at -= 3
                continue
            }
            val ch = plain[at]
            if (ch.isLetterOrDigit()) {
                out.add(if (version and 1 == 0) "$ch" else "%${HEX[ch.code shr 4]}${HEX[ch.code and 0xF]}")
                version = version ushr 1
            } else {
                out.add("$ch")
            }
            at -= 1
        }
        return plain.substring(0, start) + out.asReversed().joinToString("")
    }

    /**
     * MapLibre's address of a PMTiles file on the disk:
     * `pmtiles://file://<canonical path>`, every byte other than an
     * unreserved character or `/` percent-encoded.
     */
    fun pmtilesFileUrl(file: File): String {
        val path = runCatching { file.canonicalPath }.getOrElse { file.absolutePath }
        return "pmtiles://file://" + encodePath(path)
    }

    private fun encodePath(path: String): String {
        val out = StringBuilder(path.length)
        for (byte in path.toByteArray(Charsets.UTF_8)) {
            val c = byte.toInt() and 0xFF
            val ch = c.toChar()
            if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '-' || ch == '.' || ch == '_' || ch == '~' || ch == '/') {
                out.append(ch)
            } else {
                out.append('%').append(HEX[c shr 4]).append(HEX[c and 0xF])
            }
        }
        return out.toString()
    }

    private const val HEX = "0123456789ABCDEF"
}
