package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

// Decision 1995: a launch map's 2D base map, its hill shading and its prefecture
// parts, fetched from a plain HTTPS host, checked, and put where
// [RegionalBasemapPackLocator] looks for them. Plain Kotlin, tested without a
// device; no library, no new permission. Since decision 2005 it asks hosts by
// the 3D packs' transport ([RegionalPackTransport], [fetchInto]).

/** A file to fetch: its address, the SHA-256 of its bytes (hex, either case), and how many there are, `null` when that is not told. */
internal data class RegionalBasemapRemoteFile(val url: String, val sha256: String, val byteCount: Long? = null)

/** One folder's download: its `basemap.pmtiles` and, only for a map's main folder, its `terrain.pmtiles`. */
internal data class RegionalBasemapFolderEntry(
    val folder: BasemapPackFolder,
    val basemap: RegionalBasemapRemoteFile,
    val terrain: RegionalBasemapRemoteFile? = null,
) {
    /** Of both files together, `null` when one's is not told. */
    val byteCount: Long? get() = basemap.byteCount?.let { bytes -> if (terrain == null) bytes else terrain.byteCount?.plus(bytes) }
}

/**
 * The folders a host offers:
 * `{"version":1,"folders":[{"directory","basemap":{"url","sha256","byteCount"},"terrain":{"url","sha256","byteCount"}}]}`,
 * where each `byteCount` and the whole of `terrain` may be left out.
 */
internal data class RegionalBasemapManifest(val entries: List<RegionalBasemapFolderEntry>) {
    fun entryFor(folder: BasemapPackFolder): RegionalBasemapFolderEntry? = entries.firstOrNull { it.folder == folder }

    companion object {
        const val VERSION = 1L

        /** Far more than the few folders there are could need. */
        private const val MAX_CHARS = 1 shl 20

        /**
         * The manifest in [jsonText]; `null` for text that is not one, or one of
         * another version. An entry of a folder no [RegionalBasemapMap] has, or
         * with a field missing, of another kind or not allowed (its terrain's
         * too), is left out; of two for one folder the first is kept. Never throws.
         */
        fun parse(jsonText: String): RegionalBasemapManifest? {
            if (jsonText.length > MAX_CHARS) return null
            // Not only exceptions: brackets nested without end overflow the reader's stack.
            val root = runCatching { StyleJson.parse(jsonText) }.getOrNull() as? Map<*, *> ?: return null
            if ((root["version"] as? StyleJsonNumber)?.text?.toLongOrNull() != VERSION) return null
            val folders = root["folders"] as? List<*> ?: return null
            return RegionalBasemapManifest(folders.mapNotNull(::entryOf).distinctBy { it.folder })
        }

        private fun entryOf(item: Any?): RegionalBasemapFolderEntry? {
            val fields = item as? Map<*, *> ?: return null
            // Only a name already known here is ever taken: no path can be made of one.
            val folder = RegionalBasemapMap.entries.flatMap { listOfNotNull(it.main) + it.parts }
                .firstOrNull { it.directory == fields["directory"] } ?: return null
            val basemap = fileOf(fields["basemap"]) ?: return null
            // Named but broken: the entry is left out, not installed without its hills.
            val terrain = fields["terrain"]?.let { fileOf(it) ?: return null }
            return RegionalBasemapFolderEntry(folder, basemap, terrain)
                .takeIf { RegionalBasemapPackInstaller.problemOf(it) == null }
        }

        private fun fileOf(item: Any?): RegionalBasemapRemoteFile? {
            val fields = item as? Map<*, *> ?: return null
            val url = fields["url"] as? String ?: return null
            val sha256 = fields["sha256"] as? String ?: return null
            val byteCount = fields["byteCount"]?.let { (it as? StyleJsonNumber)?.text?.toLongOrNull() ?: return null }
            return RegionalBasemapRemoteFile(url, sha256.lowercase(), byteCount)
        }
    }
}

/** Decision 1995's own names of what is now the 3D packs' transport, by which its tests answer for a host. */
internal typealias RegionalBasemapHttpsTransport = HttpsPackTransport
internal typealias RegionalBasemapResponse = PackHttpResponse

/** Why a folder was not installed. Whatever was installed before is as it was. */
internal enum class RegionalBasemapInstallProblem {
    /** Taiwan's: the APK carries it. */
    BUNDLED_IN_APK,
    /** Not a folder of a launch map's, or not of the map asked for. */
    UNKNOWN_FOLDER,
    /** The manifest has no (whole) entry of it. */
    NOT_IN_MANIFEST,
    ALREADY_INSTALLING,
    /** Not a plain `https` address. */
    URL_NOT_ALLOWED,
    /** A SHA-256 that is not one, a byte count that is not above 0, or hills for a prefecture part, which has none. */
    BAD_ENTRY,
    CANCELLED,
    /** No connection, or one that broke off. */
    NETWORK,
    /** An answer other than 200, a redirect among them when none is followed. */
    HTTP_STATUS,
    /** More of them than [RegionalPackTransport.MAX_REDIRECTS]. */
    TOO_MANY_REDIRECTS,
    /** Back to an address already asked. */
    REDIRECT_LOOP,
    /** To nowhere, or to an address [isAllowedPackUrl] does not allow: `http`, say. */
    REDIRECT_NOT_ALLOWED,
    /** Past the most a file may be. */
    TOO_LARGE,
    /** Not as many bytes as were told. */
    WRONG_SIZE,
    WRONG_SHA256,
    /** Not a PMTiles v3 archive ([RegionalBasemapPackLocator.validatePmtilesHeader]). */
    BAD_ARCHIVE,
    /** The disk is full, or a file could not be written or put in its place. */
    STORAGE,
    /** [RegionalBasemapPackCoordinator]'s: too little free space to begin. */
    INSUFFICIENT_SPACE,
    /** [RegionalBasemapPackCoordinator]'s: what the host gave is no manifest ([RegionalBasemapManifest.parse]). */
    BAD_MANIFEST,
    /** [RegionalBasemapPackCoordinator]'s: the store waits for the player's word, and its dialog could not be opened. */
    CONFIRMATION_UNAVAILABLE,
}

/** The same problem of a base map: how a [PackFetchException] is told here. A fetch never gives the 3D packs' own two. */
internal fun RegionalPackInstallProblem.forBasemap(): RegionalBasemapInstallProblem = when (this) {
    RegionalPackInstallProblem.BUNDLED_IN_APK -> RegionalBasemapInstallProblem.BUNDLED_IN_APK
    RegionalPackInstallProblem.ALREADY_INSTALLING -> RegionalBasemapInstallProblem.ALREADY_INSTALLING
    RegionalPackInstallProblem.URL_NOT_ALLOWED -> RegionalBasemapInstallProblem.URL_NOT_ALLOWED
    RegionalPackInstallProblem.BAD_ENTRY -> RegionalBasemapInstallProblem.BAD_ENTRY
    RegionalPackInstallProblem.CANCELLED -> RegionalBasemapInstallProblem.CANCELLED
    RegionalPackInstallProblem.NETWORK -> RegionalBasemapInstallProblem.NETWORK
    RegionalPackInstallProblem.HTTP_STATUS -> RegionalBasemapInstallProblem.HTTP_STATUS
    RegionalPackInstallProblem.TOO_MANY_REDIRECTS -> RegionalBasemapInstallProblem.TOO_MANY_REDIRECTS
    RegionalPackInstallProblem.REDIRECT_LOOP -> RegionalBasemapInstallProblem.REDIRECT_LOOP
    RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED -> RegionalBasemapInstallProblem.REDIRECT_NOT_ALLOWED
    RegionalPackInstallProblem.TOO_LARGE -> RegionalBasemapInstallProblem.TOO_LARGE
    RegionalPackInstallProblem.WRONG_SIZE -> RegionalBasemapInstallProblem.WRONG_SIZE
    RegionalPackInstallProblem.WRONG_SHA256 -> RegionalBasemapInstallProblem.WRONG_SHA256
    RegionalPackInstallProblem.BAD_PACK, RegionalPackInstallProblem.BAD_ANCHORS -> RegionalBasemapInstallProblem.BAD_ARCHIVE
    RegionalPackInstallProblem.STORAGE -> RegionalBasemapInstallProblem.STORAGE
    RegionalPackInstallProblem.INSUFFICIENT_SPACE -> RegionalBasemapInstallProblem.INSUFFICIENT_SPACE
    RegionalPackInstallProblem.NOT_IN_MANIFEST -> RegionalBasemapInstallProblem.NOT_IN_MANIFEST
    RegionalPackInstallProblem.BAD_MANIFEST -> RegionalBasemapInstallProblem.BAD_MANIFEST
    RegionalPackInstallProblem.CONFIRMATION_UNAVAILABLE -> RegionalBasemapInstallProblem.CONFIRMATION_UNAVAILABLE
}

/** What [RegionalBasemapPackInstaller.installFolder] did. */
internal sealed interface RegionalBasemapFolderResult {
    val folder: BasemapPackFolder

    /** [basemap] is whole and in its place, and so is [terrain] when the entry had one. */
    data class Installed(override val folder: BasemapPackFolder, val basemap: File, val terrain: File?) : RegionalBasemapFolderResult

    data class Failed(
        override val folder: BasemapPackFolder,
        val problem: RegionalBasemapInstallProblem,
        /** With [RegionalBasemapInstallProblem.HTTP_STATUS] and the redirects refused. */
        val httpStatus: Int? = null,
        /** With [RegionalBasemapInstallProblem.BAD_ARCHIVE]. */
        val headerProblem: PmtilesHeaderProblem? = null,
    ) : RegionalBasemapFolderResult
}

/** What [RegionalBasemapPackInstaller.installMap] did, folder by folder in the order they were tried. */
internal data class RegionalBasemapMapResult(
    val map: RegionalBasemapMap,
    val folders: List<RegionalBasemapFolderResult>,
    /** Left alone because the main folder failed, or the player cancelled. */
    val notTried: List<BasemapPackFolder> = emptyList(),
    /** Why the whole map was refused: [RegionalBasemapInstallProblem.BUNDLED_IN_APK]. */
    val refusal: RegionalBasemapInstallProblem? = null,
    /** Only parts were asked for: the main folder was in place before, and is as it was. */
    val mainWasThere: Boolean = false,
) {
    val installed: List<RegionalBasemapFolderResult.Installed> get() = folders.filterIsInstance<RegionalBasemapFolderResult.Installed>()
    val failed: List<RegionalBasemapFolderResult.Failed> get() = folders.filterIsInstance<RegionalBasemapFolderResult.Failed>()

    /** Whether the main folder is in place, by this or from before: the map can be drawn, whatever became of its parts. */
    val isMainInstalled: Boolean get() = mainWasThere || installed.any { it.folder == map.main }
    val isComplete: Boolean get() = refusal == null && toRetry.isEmpty()

    /** The folders still to install, each of which [RegionalBasemapPackInstaller.installFolder] can do by itself. */
    val toRetry: List<BasemapPackFolder> get() = failed.map { it.folder } + notTried
}

/**
 * Decision 1995: fetches a map's folders into [managedRoot] ([RegionalBasemapPackLocator.packRoot]).
 *
 * A folder's files are fetched as `.part`, and only when all are found right are
 * they renamed into place, the hills first. Until then nothing already
 * installed is touched; if the renaming fails the old hills are put back.
 * Every way out, a cancelled one too, removes the folder's unfinished files:
 * a download is begun again from its start, never continued. Those a process
 * that was killed left behind are removed by the next install of that folder;
 * the `.part` ones by [cleanupBasemapRemnants] too. What is written is always
 * named by [BasemapPackFolder], never by the host.
 */
internal class RegionalBasemapPackInstaller(
    private val managedRoot: File,
    private val transport: PackHttpTransport = RegionalPackTransport(),
    private val maxFileBytes: Long = MAX_FILE_BYTES,
) {
    /**
     * Installs [map]'s main folder and then those of [parts], in the map's order,
     * from [manifest]. Without its main folder no part would be drawn, so none is
     * tried once that fails; a part that fails leaves the others to be installed.
     * With [mainIsThere] the main folder is left as it is and only the parts are
     * installed. Blocks, as [installFolder] does; [onVerifying] and [onProgress]
     * are told of one folder at a time, [onProgress] first with no bytes as each
     * is begun.
     */
    fun installMap(
        map: RegionalBasemapMap,
        manifest: RegionalBasemapManifest,
        parts: Set<BasemapPackFolder> = map.parts.toSet(),
        isCancelled: () -> Boolean = { false },
        mainIsThere: Boolean = false,
        onVerifying: (folder: BasemapPackFolder) -> Unit = {},
        onProgress: (folder: BasemapPackFolder, downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _, _ -> },
    ): RegionalBasemapMapResult {
        val main = map.main
            ?: return RegionalBasemapMapResult(map, emptyList(), refusal = RegionalBasemapInstallProblem.BUNDLED_IN_APK)
        val folders = foldersOf(map, parts, mainIsThere)
        val results = mutableListOf<RegionalBasemapFolderResult>()
        for (folder in folders) {
            val entry = manifest.entryFor(folder)
            val result = when {
                folder != main && folder !in map.parts -> failed(folder, RegionalBasemapInstallProblem.UNKNOWN_FOLDER)
                entry == null -> failed(folder, RegionalBasemapInstallProblem.NOT_IN_MANIFEST)
                else -> {
                    onProgress(folder, 0L, entry.byteCount ?: UNKNOWN)
                    installFolder(entry, isCancelled, { onVerifying(folder) }) { bytes, total -> onProgress(folder, bytes, total) }
                }
            }
            results += result
            if (result is RegionalBasemapFolderResult.Failed &&
                (folder == main || result.problem == RegionalBasemapInstallProblem.CANCELLED)
            ) {
                break
            }
        }
        return RegionalBasemapMapResult(map, results, notTried = folders.drop(results.size), mainWasThere = mainIsThere)
    }

    /**
     * Installs [entry], in place of an older one of its folder. Blocks: call it
     * off the main thread. [isCancelled] is asked before each piece is read and
     * once more before the files are put in place. [onProgress] is told, for the
     * folder's files together, the bytes so far and all there will be (negative
     * while that is not known); [onVerifying] once, when all of them are here and
     * only the last checks are left. Throws only what those three throw.
     */
    fun installFolder(
        entry: RegionalBasemapFolderEntry,
        isCancelled: () -> Boolean = { false },
        onVerifying: () -> Unit = {},
        onProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _ -> },
    ): RegionalBasemapFolderResult {
        problemOf(entry)?.let { return failed(entry.folder, it) }
        if (listOfNotNull(entry.basemap, entry.terrain).any { (it.byteCount ?: 0L) > maxFileBytes }) {
            return failed(entry.folder, RegionalBasemapInstallProblem.TOO_LARGE)
        }
        val directory = File(managedRoot, entry.folder.directory)
        val key = runCatching { directory.canonicalPath }.getOrDefault(directory.absolutePath)
        if (!INSTALLING.add(key)) return failed(entry.folder, RegionalBasemapInstallProblem.ALREADY_INSTALLING)
        try {
            return Installation(entry, directory, isCancelled, onVerifying, onProgress).run()
        } finally {
            INSTALLING.remove(key)
        }
    }

    private inner class Installation(
        private val entry: RegionalBasemapFolderEntry,
        private val directory: File,
        private val isCancelled: () -> Boolean,
        private val onVerifying: () -> Unit,
        private val onProgress: (Long, Long) -> Unit,
    ) {
        private val folder = entry.folder
        private val basemap = File(directory, RegionalBasemapPackLocator.BASEMAP_FILE)
        private val terrain = File(directory, RegionalBasemapPackLocator.TERRAIN_FILE)
        private val basemapPart = File(directory, basemap.name + RegionalBasemapPackLocator.PART_SUFFIX)
        private val terrainPart = File(directory, terrain.name + RegionalBasemapPackLocator.PART_SUFFIX)

        private val lastPart = if (entry.terrain == null) basemapPart else terrainPart

        /** The old hills while the new files are put in place; a `.part`, so a cleanup knows it for one. */
        private val oldTerrain = File(directory, "${terrain.name}.old${RegionalBasemapPackLocator.PART_SUFFIX}")

        /** A fetched file's name while its header is looked at, and no longer. */
        private val checking = File(directory, "checking.pmtiles")

        private val unfinished = listOf(basemapPart, terrainPart, oldTerrain, checking)

        fun run(): RegionalBasemapFolderResult = try {
            for (file in unfinished) Files.deleteIfExists(file.toPath())
            Files.createDirectories(directory.toPath())
            fetchAndPlace()
        } catch (e: PackFetchException) {
            failed(folder, e.problem.forBasemap(), e.httpStatus)
        } catch (_: IOException) {
            failed(folder, RegionalBasemapInstallProblem.STORAGE)
        } finally {
            for (file in unfinished) file.delete()
        }

        private fun fetchAndPlace(): RegionalBasemapFolderResult {
            val terrainBytes = if (entry.terrain == null) 0L else entry.terrain.byteCount ?: UNKNOWN
            fetch(entry.basemap, basemapPart) { bytes, total ->
                onProgress(bytes, if (total < 0L || terrainBytes < 0L) UNKNOWN else total + terrainBytes)
            }?.let { return it }
            if (entry.terrain != null) {
                val before = basemapPart.length()
                fetch(entry.terrain, terrainPart) { bytes, total ->
                    onProgress(before + bytes, if (total < 0L) UNKNOWN else before + total)
                }?.let { return it }
            }
            if (isCancelled()) return failed(folder, RegionalBasemapInstallProblem.CANCELLED)
            place()
            return RegionalBasemapFolderResult.Installed(folder, basemap, terrain.takeIf { entry.terrain != null })
        }

        /**
         * Reads [remote] into [part], which must not be there yet; `null` when it
         * is there whole: the bytes and the SHA-256 told ([fetchInto]), and a
         * PMTiles v3 header.
         */
        private fun fetch(
            remote: RegionalBasemapRemoteFile,
            part: File,
            onBytes: (bytes: Long, total: Long) -> Unit,
        ): RegionalBasemapFolderResult.Failed? {
            val digest = MessageDigest.getInstance("SHA-256")
            transport.fetchInto(remote.url, maxFileBytes, remote.byteCount, digest, isCancelled, onBytes) {
                FileChannel.open(part.toPath(), StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)
            }
            if (part == lastPart) onVerifying()
            if (!digest.digest().contentEquals(sha256Bytes(remote.sha256))) {
                return failed(folder, RegionalBasemapInstallProblem.WRONG_SHA256)
            }
            return headerProblemOf(part)?.let { failed(folder, RegionalBasemapInstallProblem.BAD_ARCHIVE, headerProblem = it) }
        }

        /** The locator takes no `.part` for an archive whatever is in it, so [part] goes by another name for the look. */
        private fun headerProblemOf(part: File): PmtilesHeaderProblem? {
            rename(part, checking)
            val problem = RegionalBasemapPackLocator.validatePmtilesHeader(checking).problem
            if (problem == null) rename(checking, part)
            return problem
        }

        /**
         * The hills, then the base map. Each rename replaces a file whole, and the
         * old hills are copied rather than moved aside, so at every moment there
         * is a whole file under each name that had one; between the two renames
         * the old base map stands with the new hills. An entry without hills
         * leaves those there are: they fit any base map of their map.
         */
        private fun place() {
            if (entry.terrain == null) {
                rename(basemapPart, basemap)
                return
            }
            val hadTerrain = terrain.isFile
            if (hadTerrain) {
                Files.copy(terrain.toPath(), oldTerrain.toPath())
                FileChannel.open(oldTerrain.toPath(), StandardOpenOption.WRITE).use { it.force(true) }
            }
            rename(terrainPart, terrain)
            try {
                rename(basemapPart, basemap)
            } catch (e: IOException) {
                if (hadTerrain) rename(oldTerrain, terrain) else Files.deleteIfExists(terrain.toPath())
                throw e
            }
        }

        /** In one step or not at all: both are in one folder. */
        private fun rename(from: File, to: File) {
            Files.move(from.toPath(), to.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        }
    }

    private fun failed(
        folder: BasemapPackFolder,
        problem: RegionalBasemapInstallProblem,
        httpStatus: Int? = null,
        headerProblem: PmtilesHeaderProblem? = null,
    ) = RegionalBasemapFolderResult.Failed(folder, problem, httpStatus, headerProblem)

    companion object {
        /** The most one file may be: four times the largest shipped (Yamaguchi's base map, 15.7 MB). */
        const val MAX_FILE_BYTES = 64L shl 20
        private const val UNKNOWN = -1L

        /** The folders being installed now, by whichever installer. */
        private val INSTALLING: MutableSet<String> = ConcurrentHashMap.newKeySet()

        /**
         * The folders [installMap] tries, in its order: [map]'s main folder, unless
         * [mainIsThere], those of [parts] in the map's order, and last any that are not the map's.
         */
        fun foldersOf(map: RegionalBasemapMap, parts: Set<BasemapPackFolder>, mainIsThere: Boolean = false): List<BasemapPackFolder> {
            val main = listOfNotNull(map.main)
            return (if (mainIsThere) emptyList() else main) + map.parts.filter { it in parts } + (parts - map.parts.toSet() - main.toSet())
        }

        /** What is wrong with [entry] before anything is asked of its host, `null` for nothing. */
        fun problemOf(entry: RegionalBasemapFolderEntry): RegionalBasemapInstallProblem? {
            val isMain = RegionalBasemapMap.entries.any { it.main == entry.folder }
            val files = listOfNotNull(entry.basemap, entry.terrain)
            return when {
                !isMain && RegionalBasemapMap.entries.none { entry.folder in it.parts } -> RegionalBasemapInstallProblem.UNKNOWN_FOLDER
                !files.all { isAllowedUrl(it.url) } -> RegionalBasemapInstallProblem.URL_NOT_ALLOWED
                files.any { sha256Bytes(it.sha256) == null || (it.byteCount ?: 1L) <= 0L } -> RegionalBasemapInstallProblem.BAD_ENTRY
                !isMain && entry.terrain != null -> RegionalBasemapInstallProblem.BAD_ENTRY
                else -> null
            }
        }

        /** Whether a file may be fetched from [url]: the 3D packs' rule, [isAllowedPackUrl]. */
        fun isAllowedUrl(url: String): Boolean = isAllowedPackUrl(url)

        /** The 32 bytes [text] writes in hex, either case; `null` when it is not a SHA-256. */
        private fun sha256Bytes(text: String): ByteArray? {
            if (text.length != 64 || !text.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) return null
            return ByteArray(32) { text.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }
    }
}
