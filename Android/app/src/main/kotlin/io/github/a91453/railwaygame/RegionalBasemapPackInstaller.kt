package io.github.a91453.railwaygame

import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URI
import java.net.URISyntaxException
import java.net.URL
import java.net.URLConnection
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

// Decision 1995: a launch map's 2D base map, its hill shading and its prefecture
// parts, fetched from a plain HTTPS host, checked, and put where
// [RegionalBasemapPackLocator] looks for them. Plain Kotlin, tested without a
// device; no library, no new permission.

/** A file to fetch: its address, the SHA-256 of its bytes (hex, either case), and how many there are, `null` when that is not told. */
internal data class RegionalBasemapRemoteFile(val url: String, val sha256: String, val byteCount: Long? = null)

/** One folder's download: its `basemap.pmtiles` and, only for a map's main folder, its `terrain.pmtiles`. */
internal data class RegionalBasemapFolderEntry(
    val folder: BasemapPackFolder,
    val basemap: RegionalBasemapRemoteFile,
    val terrain: RegionalBasemapRemoteFile? = null,
)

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

/** What a host answered: [body] only with status 200; [contentLength] is negative when it did not say. */
internal class RegionalBasemapResponse(
    val status: Int,
    val contentLength: Long,
    val body: InputStream?,
    private val onClose: () -> Unit = {},
) : Closeable {
    override fun close() = onClose()
}

/** Asks a host for a file. */
internal fun interface RegionalBasemapTransport {
    @Throws(IOException::class)
    fun open(url: String): RegionalBasemapResponse
}

/**
 * [RegionalBasemapTransport] by [HttpURLConnection]. A redirect is not followed:
 * it is an answer other than 200. [connect] is given only to answer from a
 * test's own server.
 */
internal class RegionalBasemapHttpsTransport(
    private val connect: (URL) -> URLConnection = { it.openConnection() },
) : RegionalBasemapTransport {
    override fun open(url: String): RegionalBasemapResponse {
        val connection = connect(URI(url).toURL()) as HttpURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.useCaches = false
            connection.connectTimeout = CONNECT_TIMEOUT_MS
            connection.readTimeout = READ_TIMEOUT_MS
            // The file's own bytes, not a compressed copy of them.
            connection.setRequestProperty("Accept-Encoding", "identity")
            // The system's own names the device's model.
            connection.setRequestProperty("User-Agent", "AlongTheLine")
            val status = connection.responseCode
            val body = if (status == HttpURLConnection.HTTP_OK) connection.inputStream else null
            return RegionalBasemapResponse(status, connection.contentLengthLong, body, connection::disconnect)
        } catch (e: IOException) {
            connection.disconnect()
            throw e
        }
    }

    private companion object {
        const val CONNECT_TIMEOUT_MS = 15_000
        const val READ_TIMEOUT_MS = 30_000
    }
}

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
    /** An answer other than 200, a redirect among them. */
    HTTP_STATUS,
    /** Past the most a file may be. */
    TOO_LARGE,
    /** Not as many bytes as were told. */
    WRONG_SIZE,
    WRONG_SHA256,
    /** Not a PMTiles v3 archive ([RegionalBasemapPackLocator.validatePmtilesHeader]). */
    BAD_ARCHIVE,
    /** The disk is full, or a file could not be written or put in its place. */
    STORAGE,
}

/** What [RegionalBasemapPackInstaller.installFolder] did. */
internal sealed interface RegionalBasemapFolderResult {
    val folder: BasemapPackFolder

    /** [basemap] is whole and in its place, and so is [terrain] when the entry had one. */
    data class Installed(override val folder: BasemapPackFolder, val basemap: File, val terrain: File?) : RegionalBasemapFolderResult

    data class Failed(
        override val folder: BasemapPackFolder,
        val problem: RegionalBasemapInstallProblem,
        /** With [RegionalBasemapInstallProblem.HTTP_STATUS]. */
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
) {
    val installed: List<RegionalBasemapFolderResult.Installed> get() = folders.filterIsInstance<RegionalBasemapFolderResult.Installed>()
    val failed: List<RegionalBasemapFolderResult.Failed> get() = folders.filterIsInstance<RegionalBasemapFolderResult.Failed>()

    /** Whether the main folder was put in place: the map can be drawn, whatever became of its parts. */
    val isMainInstalled: Boolean get() = installed.any { it.folder == map.main }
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
    private val transport: RegionalBasemapTransport = RegionalBasemapHttpsTransport(),
    private val maxFileBytes: Long = MAX_FILE_BYTES,
) {
    /**
     * Installs [map]'s main folder and then those of [parts], in the map's order,
     * from [manifest]. Without its main folder no part would be drawn, so none is
     * tried once that fails; a part that fails leaves the others to be installed.
     * Blocks, as [installFolder] does; [onProgress] is told of one folder at a time.
     */
    fun installMap(
        map: RegionalBasemapMap,
        manifest: RegionalBasemapManifest,
        parts: Set<BasemapPackFolder> = map.parts.toSet(),
        isCancelled: () -> Boolean = { false },
        onProgress: (folder: BasemapPackFolder, downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _, _ -> },
    ): RegionalBasemapMapResult {
        val main = map.main
            ?: return RegionalBasemapMapResult(map, emptyList(), refusal = RegionalBasemapInstallProblem.BUNDLED_IN_APK)
        val folders = listOf(main) + map.parts.filter { it in parts } + (parts - map.parts.toSet() - main)
        val results = mutableListOf<RegionalBasemapFolderResult>()
        for (folder in folders) {
            val entry = manifest.entryFor(folder)
            val result = when {
                folder != main && folder !in map.parts -> failed(folder, RegionalBasemapInstallProblem.UNKNOWN_FOLDER)
                entry == null -> failed(folder, RegionalBasemapInstallProblem.NOT_IN_MANIFEST)
                else -> installFolder(entry, isCancelled) { bytes, total -> onProgress(folder, bytes, total) }
            }
            results += result
            if (result is RegionalBasemapFolderResult.Failed &&
                (folder == main || result.problem == RegionalBasemapInstallProblem.CANCELLED)
            ) {
                break
            }
        }
        return RegionalBasemapMapResult(map, results, notTried = folders.drop(results.size))
    }

    /**
     * Installs [entry], in place of an older one of its folder. Blocks: call it
     * off the main thread. [isCancelled] is asked before each piece is read and
     * once more before the files are put in place. [onProgress] is told, for the
     * folder's files together, the bytes so far and all there will be (negative
     * while that is not known). Throws only what those two throw.
     */
    fun installFolder(
        entry: RegionalBasemapFolderEntry,
        isCancelled: () -> Boolean = { false },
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
            return Installation(entry, directory, isCancelled, onProgress).run()
        } finally {
            INSTALLING.remove(key)
        }
    }

    private inner class Installation(
        private val entry: RegionalBasemapFolderEntry,
        private val directory: File,
        private val isCancelled: () -> Boolean,
        private val onProgress: (Long, Long) -> Unit,
    ) {
        private val folder = entry.folder
        private val basemap = File(directory, RegionalBasemapPackLocator.BASEMAP_FILE)
        private val terrain = File(directory, RegionalBasemapPackLocator.TERRAIN_FILE)
        private val basemapPart = File(directory, basemap.name + RegionalBasemapPackLocator.PART_SUFFIX)
        private val terrainPart = File(directory, terrain.name + RegionalBasemapPackLocator.PART_SUFFIX)

        /** The old hills while the new files are put in place; a `.part`, so a cleanup knows it for one. */
        private val oldTerrain = File(directory, "${terrain.name}.old${RegionalBasemapPackLocator.PART_SUFFIX}")

        /** A fetched file's name while its header is looked at, and no longer. */
        private val checking = File(directory, "checking.pmtiles")

        private val unfinished = listOf(basemapPart, terrainPart, oldTerrain, checking)

        fun run(): RegionalBasemapFolderResult = try {
            for (file in unfinished) Files.deleteIfExists(file.toPath())
            Files.createDirectories(directory.toPath())
            fetchAndPlace()
        } catch (_: NetworkException) {
            failed(folder, RegionalBasemapInstallProblem.NETWORK)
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
         * is there whole: the bytes and the SHA-256 told, and a PMTiles v3
         * header. Nothing past the limit or the bytes told is written.
         */
        private fun fetch(
            remote: RegionalBasemapRemoteFile,
            part: File,
            onBytes: (bytes: Long, total: Long) -> Unit,
        ): RegionalBasemapFolderResult.Failed? {
            if (isCancelled()) return failed(folder, RegionalBasemapInstallProblem.CANCELLED)
            val digest = MessageDigest.getInstance("SHA-256")
            fromNetwork { transport.open(remote.url) }.use { response ->
                val body = response.body
                if (response.status != HttpURLConnection.HTTP_OK || body == null) {
                    return failed(folder, RegionalBasemapInstallProblem.HTTP_STATUS, httpStatus = response.status)
                }
                val told = response.contentLength.takeIf { it >= 0L }
                if (told != null && told > maxFileBytes) return failed(folder, RegionalBasemapInstallProblem.TOO_LARGE)
                val expected = remote.byteCount ?: told
                if (told != null && told != expected) return failed(folder, RegionalBasemapInstallProblem.WRONG_SIZE)

                var bytes = 0L
                FileChannel.open(part.toPath(), StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE).use { output ->
                    val buffer = ByteArray(BUFFER_BYTES)
                    while (true) {
                        if (isCancelled()) return failed(folder, RegionalBasemapInstallProblem.CANCELLED)
                        val read = fromNetwork { body.read(buffer) }
                        if (read < 0) break
                        bytes += read
                        if (bytes > maxFileBytes) return failed(folder, RegionalBasemapInstallProblem.TOO_LARGE)
                        if (expected != null && bytes > expected) return failed(folder, RegionalBasemapInstallProblem.WRONG_SIZE)
                        digest.update(buffer, 0, read)
                        val piece = ByteBuffer.wrap(buffer, 0, read)
                        while (piece.hasRemaining()) output.write(piece)
                        onBytes(bytes, expected ?: UNKNOWN)
                    }
                    // On the disk before it takes an installed file's place.
                    output.force(true)
                }
                if (expected != null && bytes != expected) return failed(folder, RegionalBasemapInstallProblem.WRONG_SIZE)
            }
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

    /** An [IOException] of the connection, told apart from the disk's. */
    private class NetworkException(cause: IOException) : IOException(cause)

    private inline fun <T> fromNetwork(read: () -> T): T =
        try {
            read()
        } catch (e: IOException) {
            throw NetworkException(e)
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
        private const val BUFFER_BYTES = 1 shl 16
        private const val UNKNOWN = -1L

        /** The folders being installed now, by whichever installer. */
        private val INSTALLING: MutableSet<String> = ConcurrentHashMap.newKeySet()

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

        /**
         * Whether a file may be fetched from [url]: `https`, a host and a port there
         * can be, no user name or fragment, and no `.` or `..` in its path,
         * percent-encoded or not.
         */
        fun isAllowedUrl(url: String): Boolean {
            if (!url.all { it in '!'..'~' }) return false
            val uri = try {
                URI(url)
            } catch (_: URISyntaxException) {
                return false
            }
            return uri.scheme.equals("https", ignoreCase = true) &&
                !uri.host.isNullOrEmpty() &&
                (uri.port == -1 || uri.port in 1..65_535) &&
                uri.rawUserInfo == null &&
                uri.rawFragment == null &&
                uri.path.orEmpty().split('/').none { it == "." || it == ".." }
        }

        /** The 32 bytes [text] writes in hex, either case; `null` when it is not a SHA-256. */
        private fun sha256Bytes(text: String): ByteArray? {
            if (text.length != 64 || !text.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) return null
            return ByteArray(32) { text.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
        }
    }
}
