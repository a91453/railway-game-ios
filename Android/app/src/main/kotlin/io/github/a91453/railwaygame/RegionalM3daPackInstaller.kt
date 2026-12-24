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

// Decision 1992: a region's 3D pack and its landmarks' anchors, fetched from a
// plain HTTPS host, checked, and put where [RegionalM3daPackLocator] looks for
// them. Plain Kotlin, tested without a device; no library, no new permission.

/** A file to fetch: its address, the SHA-256 of its bytes (hex, either case), and how many there are, `null` when that is not told. */
internal data class RegionalM3daRemoteFile(val url: String, val sha256: String, val byteCount: Long? = null)

/** One region's download: its `.m3da` and, for a pack with landmarks, its `_anchors.json`. */
internal data class RegionalM3daPackEntry(
    val pack: RegionalM3daPack,
    val file: RegionalM3daRemoteFile,
    val anchors: RegionalM3daRemoteFile? = null,
)

/**
 * The packs a host offers:
 * `{"version":1,"packs":[{"regionKey","url","sha256","byteCount","anchors":{"url","sha256","byteCount"}}]}`,
 * where each `byteCount` and the whole of `anchors` may be left out.
 */
internal data class RegionalM3daManifest(val entries: List<RegionalM3daPackEntry>) {
    fun entryFor(pack: RegionalM3daPack): RegionalM3daPackEntry? = entries.firstOrNull { it.pack == pack }

    companion object {
        const val VERSION = 1L

        /** Far more than the few regions there are could need. */
        private const val MAX_CHARS = 1 shl 20

        /**
         * The manifest in [jsonText]; `null` for text that is not one, or one of
         * another version. An entry of a region not known here, or with a field
         * missing, of another kind or not allowed (its anchors' too), is left
         * out; of two for one region the first is kept. Never throws.
         */
        fun parse(jsonText: String): RegionalM3daManifest? {
            if (jsonText.length > MAX_CHARS) return null
            // Not only exceptions: brackets nested without end overflow the reader's stack.
            val root = runCatching { StyleJson.parse(jsonText) }.getOrNull() as? Map<*, *> ?: return null
            if ((root["version"] as? StyleJsonNumber)?.text?.toLongOrNull() != VERSION) return null
            val packs = root["packs"] as? List<*> ?: return null
            return RegionalM3daManifest(packs.mapNotNull(::entryOf).distinctBy { it.pack })
        }

        private fun entryOf(item: Any?): RegionalM3daPackEntry? {
            val fields = item as? Map<*, *> ?: return null
            val pack = RegionalM3daPack.entries.firstOrNull { it.regionKey == fields["regionKey"] } ?: return null
            val file = fileOf(fields) ?: return null
            // Named but broken: the entry is left out, not installed without its landmarks.
            val anchors = fields["anchors"]?.let { fileOf(it) ?: return null }
            return RegionalM3daPackEntry(pack, file, anchors)
        }

        private fun fileOf(item: Any?): RegionalM3daRemoteFile? {
            val fields = item as? Map<*, *> ?: return null
            val url = (fields["url"] as? String)?.takeIf(::isAllowedPackUrl) ?: return null
            val sha256 = (fields["sha256"] as? String)?.let(::normalizedSha256) ?: return null
            val byteCount = fields["byteCount"]?.let { count ->
                (count as? StyleJsonNumber)?.text?.toLongOrNull()?.takeIf { it > 0L } ?: return null
            }
            return RegionalM3daRemoteFile(url, sha256, byteCount)
        }
    }
}

/**
 * Whether a pack may be fetched from [url]: `https`, a host and a port there can
 * be, no user name or fragment, and no `.` or `..` in its path, percent-encoded or not.
 */
internal fun isAllowedPackUrl(url: String): Boolean {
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

/** [text] in lower case when it is a SHA-256 in hex, else `null`. */
internal fun normalizedSha256(text: String): String? =
    text.lowercase().takeIf { it.length == 64 && it.all { ch -> ch in HEX_DIGITS } }

private const val HEX_DIGITS = "0123456789abcdef"

private fun hexOf(bytes: ByteArray): String = buildString(bytes.size * 2) {
    for (byte in bytes) {
        append(HEX_DIGITS[(byte.toInt() shr 4) and 0xF])
        append(HEX_DIGITS[byte.toInt() and 0xF])
    }
}

/** What a host answered: [body] only with status 200; [contentLength] is negative when it did not say. */
internal class PackHttpResponse(
    val status: Int,
    val contentLength: Long,
    val body: InputStream?,
    private val onClose: () -> Unit = {},
) : Closeable {
    override fun close() = onClose()
}

/** Asks a host for a file. */
internal fun interface PackHttpTransport {
    @Throws(IOException::class)
    fun open(url: String): PackHttpResponse
}

/**
 * [PackHttpTransport] by [HttpURLConnection]. A redirect is not followed: it is
 * an answer other than 200. [connect] is given only to answer from a test's own server.
 */
internal class HttpsPackTransport(
    private val connect: (URL) -> URLConnection = { it.openConnection() },
) : PackHttpTransport {
    override fun open(url: String): PackHttpResponse {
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
            return PackHttpResponse(status, connection.contentLengthLong, body, connection::disconnect)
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

/** Why a pack was not installed. Whatever was installed before is as it was. */
internal enum class RegionalPackInstallProblem {
    /** Taipei's: the APK carries it. */
    BUNDLED_IN_APK,
    ALREADY_INSTALLING,
    URL_NOT_ALLOWED,
    /** A SHA-256 that is not one, or a byte count that is not above 0. */
    BAD_ENTRY,
    CANCELLED,
    /** No connection, or one that broke off. */
    NETWORK,
    /** An answer other than 200, a redirect among them. */
    HTTP_STATUS,
    /** Past the most a pack or an anchors file may be. */
    TOO_LARGE,
    /** Not as many bytes as were told. */
    WRONG_SIZE,
    WRONG_SHA256,
    /** Not a whole `M3DA` v2 pack ([RegionalM3daPackLocator.validateM3daHeader]). */
    BAD_PACK,
    /** No landmark can be read from it ([parseRegionalLandmarkAnchors]). */
    BAD_ANCHORS,
    /** The disk is full, or a file could not be written or put in its place. */
    STORAGE,
}

/** What [RegionalM3daPackInstaller.install] did. */
internal sealed interface RegionalPackInstallResult {
    val pack: RegionalM3daPack

    /** [file] is whole and in its place, and its anchors beside it when it has any. */
    data class Installed(override val pack: RegionalM3daPack, val file: File, val landmarkCount: Int) : RegionalPackInstallResult

    data class Failed(
        override val pack: RegionalM3daPack,
        val problem: RegionalPackInstallProblem,
        /** With [RegionalPackInstallProblem.HTTP_STATUS]. */
        val httpStatus: Int? = null,
        /** With [RegionalPackInstallProblem.BAD_PACK]. */
        val headerProblem: M3daHeaderProblem? = null,
    ) : RegionalPackInstallResult
}

/**
 * Decision 1992: fetches a region's pack into [packRoot] ([RegionalM3daPackLocator.packRoot]).
 *
 * Both files are fetched as `.part`, and only when both are found right are
 * they renamed into place, the anchors first. Until then nothing already
 * installed is touched; if the renaming fails the old anchors are put back.
 * Every way out, a cancelled one too, removes this pack's `.part` files:
 * a download is begun again from its start, never continued. Those a process
 * that was killed left behind are removed by the next install of that pack, or
 * by [MapPackStorageAdvisor.cleanupRemnants]. What is written is always named
 * by [RegionalM3daPack], never by the host.
 */
internal class RegionalM3daPackInstaller(
    private val packRoot: File,
    private val transport: PackHttpTransport = HttpsPackTransport(),
    private val maxPackBytes: Long = MAX_PACK_BYTES,
) {
    /**
     * Installs [entry], in place of an older one of its region. Blocks: call it off
     * the main thread. [isCancelled] is asked before each piece is read and
     * once more before the files are put in place. [onProgress] is told, for the
     * two files together, the bytes so far and all there will be (negative while
     * that is not known). Throws only what those two throw.
     */
    fun install(
        entry: RegionalM3daPackEntry,
        isCancelled: () -> Boolean = { false },
        onProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _ -> },
    ): RegionalPackInstallResult {
        val pack = entry.pack
        if (pack.isBundledInApk) return failed(pack, RegionalPackInstallProblem.BUNDLED_IN_APK)
        for (file in listOfNotNull(entry.file, entry.anchors)) {
            if (!isAllowedPackUrl(file.url)) return failed(pack, RegionalPackInstallProblem.URL_NOT_ALLOWED)
            if (normalizedSha256(file.sha256) == null || (file.byteCount ?: 1L) <= 0L) {
                return failed(pack, RegionalPackInstallProblem.BAD_ENTRY)
            }
        }
        val target = File(packRoot, pack.fileName)
        val key = runCatching { target.canonicalPath }.getOrDefault(target.absolutePath)
        if (!INSTALLING.add(key)) return failed(pack, RegionalPackInstallProblem.ALREADY_INSTALLING)
        try {
            return Installation(entry, target, isCancelled, onProgress).run()
        } finally {
            INSTALLING.remove(key)
        }
    }

    private inner class Installation(
        private val entry: RegionalM3daPackEntry,
        private val target: File,
        private val isCancelled: () -> Boolean,
        private val onProgress: (Long, Long) -> Unit,
    ) {
        private val pack = entry.pack
        private val part = File(packRoot, pack.partFileName)
        private val anchors = File(packRoot, anchorsFileName(pack.regionKey))
        private val anchorsPart = File(packRoot, anchors.name + RegionalM3daPackLocator.PART_SUFFIX)

        /** The old anchors while the new ones are put in place; a `.part`, so a cleanup knows it for one. */
        private val oldAnchors = File(packRoot, "${anchors.name}.old${RegionalM3daPackLocator.PART_SUFFIX}")

        private val parts = listOf(part, anchorsPart, oldAnchors)

        fun run(): RegionalPackInstallResult = try {
            for (file in parts) Files.deleteIfExists(file.toPath())
            Files.createDirectories(packRoot.toPath())
            fetchAndPlace()
        } catch (_: NetworkException) {
            failed(pack, RegionalPackInstallProblem.NETWORK)
        } catch (_: IOException) {
            failed(pack, RegionalPackInstallProblem.STORAGE)
        } finally {
            for (file in parts) file.delete()
        }

        private fun fetchAndPlace(): RegionalPackInstallResult {
            val anchorsBytes = if (entry.anchors == null) 0L else entry.anchors.byteCount ?: UNKNOWN
            fetch(entry.file, part, maxPackBytes) { bytes, total ->
                onProgress(bytes, if (total < 0L || anchorsBytes < 0L) UNKNOWN else total + anchorsBytes)
            }?.let { return it }
            val check = RegionalM3daPackLocator.validateM3daHeader(part)
            if (!check.isValid) return failed(pack, RegionalPackInstallProblem.BAD_PACK, headerProblem = check.problem)

            var landmarkCount = 0
            if (entry.anchors != null) {
                fetch(entry.anchors, anchorsPart, MAX_ANCHORS_FILE_BYTES) { bytes, total ->
                    onProgress(check.byteCount + bytes, if (total < 0L) UNKNOWN else check.byteCount + total)
                }?.let { return it }
                landmarkCount = parseRegionalLandmarkAnchors(anchorsPart.readText()).size
                if (landmarkCount == 0) return failed(pack, RegionalPackInstallProblem.BAD_ANCHORS)
            }
            if (isCancelled()) return failed(pack, RegionalPackInstallProblem.CANCELLED)
            place()
            return RegionalPackInstallResult.Installed(pack, target, landmarkCount)
        }

        /**
         * Reads [remote] into [into], which must not be there yet; `null` when it
         * is there whole, with the bytes and the SHA-256 told. Nothing past
         * [limit] or the bytes told is written.
         */
        private fun fetch(
            remote: RegionalM3daRemoteFile,
            into: File,
            limit: Long,
            onBytes: (bytes: Long, total: Long) -> Unit,
        ): RegionalPackInstallResult.Failed? {
            if (isCancelled()) return failed(pack, RegionalPackInstallProblem.CANCELLED)
            if ((remote.byteCount ?: 0L) > limit) return failed(pack, RegionalPackInstallProblem.TOO_LARGE)
            val digest = MessageDigest.getInstance("SHA-256")
            fromNetwork { transport.open(remote.url) }.use { response ->
                val body = response.body
                if (response.status != HttpURLConnection.HTTP_OK || body == null) {
                    return failed(pack, RegionalPackInstallProblem.HTTP_STATUS, httpStatus = response.status)
                }
                val told = response.contentLength.takeIf { it >= 0L }
                if (told != null && told > limit) return failed(pack, RegionalPackInstallProblem.TOO_LARGE)
                val expected = remote.byteCount ?: told
                if (told != null && told != expected) return failed(pack, RegionalPackInstallProblem.WRONG_SIZE)

                var bytes = 0L
                FileChannel.open(into.toPath(), StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE).use { output ->
                    val buffer = ByteArray(BUFFER_BYTES)
                    while (true) {
                        if (isCancelled()) return failed(pack, RegionalPackInstallProblem.CANCELLED)
                        val read = fromNetwork { body.read(buffer) }
                        if (read < 0) break
                        bytes += read
                        if (bytes > limit) return failed(pack, RegionalPackInstallProblem.TOO_LARGE)
                        if (expected != null && bytes > expected) return failed(pack, RegionalPackInstallProblem.WRONG_SIZE)
                        digest.update(buffer, 0, read)
                        val piece = ByteBuffer.wrap(buffer, 0, read)
                        while (piece.hasRemaining()) output.write(piece)
                        onBytes(bytes, expected ?: UNKNOWN)
                    }
                    // On the disk before it takes an installed file's place.
                    output.force(true)
                }
                if (expected != null && bytes != expected) return failed(pack, RegionalPackInstallProblem.WRONG_SIZE)
            }
            if (hexOf(digest.digest()) != normalizedSha256(remote.sha256)) return failed(pack, RegionalPackInstallProblem.WRONG_SHA256)
            return null
        }

        /**
         * The anchors, then the pack. Each rename replaces a file whole; between
         * the two the old pack stands with the new anchors, which still reads
         * (an anchor whose mesh the pack has not is passed over).
         */
        private fun place() {
            if (entry.anchors == null) {
                rename(part, target)
                // As on a first install, this pack has no landmarks to stand.
                anchors.delete()
                return
            }
            val hadAnchors = anchors.isFile
            if (hadAnchors) Files.copy(anchors.toPath(), oldAnchors.toPath())
            rename(anchorsPart, anchors)
            try {
                rename(part, target)
            } catch (e: IOException) {
                if (hadAnchors) rename(oldAnchors, anchors) else Files.deleteIfExists(anchors.toPath())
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
        pack: RegionalM3daPack,
        problem: RegionalPackInstallProblem,
        httpStatus: Int? = null,
        headerProblem: M3daHeaderProblem? = null,
    ) = RegionalPackInstallResult.Failed(pack, problem, httpStatus, headerProblem)

    companion object {
        /** The most a region's pack may be, as decision 1716's encoder is held to. */
        const val MAX_PACK_BYTES = 50L shl 20
        private const val BUFFER_BYTES = 1 shl 16
        private const val UNKNOWN = -1L

        /** The packs being installed now, by whichever installer. */
        private val INSTALLING: MutableSet<String> = ConcurrentHashMap.newKeySet()
    }
}
