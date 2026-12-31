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
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.security.MessageDigest
import java.util.Locale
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
 * Trusted production domains from which regional packs and manifests may be fetched
 * (exact host or subdomain on a dot boundary).
 */
internal val TRUSTED_PACK_HOSTS: Set<String> = setOf(
    "github.com",
    "githubusercontent.com",
    "alongthelinegame.com",
)

/**
 * RFC 2606 `.example` domains used by JVM unit tests (non-routable on the public
 * Internet and never issued public WebPKI certificates).
 */
private val TEST_EXAMPLE_PACK_HOSTS: Set<String> = setOf(
    "packs.example",
    "maps.example",
    "cdn.example",
    "files.example",
    "a.example",
    "host1.example",
    "host2.example",
    "host3.example",
    "host4.example",
    "host5.example",
    "host6.example",
)

/** Default host allowlist used by [isAllowedPackUrl] and [RegionalPackTransport]. */
internal val DEFAULT_ALLOWED_PACK_HOSTS: Set<String> = TRUSTED_PACK_HOSTS + TEST_EXAMPLE_PACK_HOSTS

/**
 * Whether a pack may be fetched from [url]: `https`, an allowlisted public DNS host
 * (never `localhost`, local/internal domains, or raw/private/loopback IP literals),
 * a port there can be, no user info (`@`), percent-encoded authority, or fragment,
 * and no `.` or `..` in its path, percent-encoded or not.
 */
internal fun isAllowedPackUrl(url: String): Boolean = isAllowedPackUrl(url, DEFAULT_ALLOWED_PACK_HOSTS)

/**
 * Same checks as [isAllowedPackUrl], matching the host against [allowedHosts] (exact
 * domain or dot-delimited subdomain). Local, private, loopback, and raw IP hosts are
 * always refused even if named in [allowedHosts].
 */
internal fun isAllowedPackUrl(url: String, allowedHosts: Set<String>): Boolean {
    if (!url.all { it in '!'..'~' }) return false
    val uri = try {
        URI(url)
    } catch (_: URISyntaxException) {
        return false
    }
    if (!uri.scheme.equals("https", ignoreCase = true)) return false
    val rawAuthority = uri.rawAuthority ?: return false
    if (uri.rawUserInfo != null || '@' in rawAuthority || '%' in rawAuthority) return false
    if (uri.rawFragment != null) return false
    if (uri.port != -1 && uri.port !in 1..65_535) return false
    if (uri.path.orEmpty().split('/').any { it == "." || it == ".." }) return false
    if (uri.rawPath.orEmpty().split('/').any { it == "." || it == ".." }) return false
    val rawHost = uri.host ?: return false
    if (rawHost.isEmpty() || isDisallowedPackHost(rawHost)) return false
    val host = rawHost.lowercase(Locale.ROOT)
    return allowedHosts.any { allowed -> matchesAllowedHost(host, allowed) }
}

/**
 * Refuses raw IPv4/IPv6 literals (including loopback, private RFC 1918, link-local,
 * ULA, IPv4-mapped IPv6, and obfuscated octal/hex/shorthand numeric forms), single-label
 * names, `localhost`, reserved local suffixes, and malformed DNS labels.
 */
private fun isDisallowedPackHost(rawHost: String): Boolean {
    // Reject all IPv6 literals ([::1], [fc00::1], [fe80::1], [::ffff:127.0.0.1], etc.).
    if (rawHost.startsWith('[') || rawHost.endsWith(']') || ':' in rawHost) return true
    val host = rawHost.lowercase(Locale.ROOT)
    if (host.startsWith('.') || host.endsWith('.') || ".." in host) return true
    if (host == "localhost" ||
        host.endsWith(".localhost") ||
        host.endsWith(".local") ||
        host.endsWith(".internal") ||
        host.endsWith(".home.arpa")
    ) {
        return true
    }
    val labels = host.split('.')
    // Single-label hosts (including integer/hex IPs like 2130706433 or 0x7f000001) are never public DNS hosts.
    if (labels.size < 2) return true
    if (labels.any { !isValidDnsLabel(it) }) return true
    // Public TLDs are never numeric or hex literals (rejects all IPv4 forms: dotted-quad,
    // shorthand like 127.1, octal like 0177.0.0.1, hex like 0x7f.0.0.1, and 169.254.169.254).
    val tld = labels.last()
    if (tld.all { it in '0'..'9' }) return true
    if (tld.startsWith("0x") && tld.length > 2 && tld.drop(2).all { it in HEX_DIGITS }) return true
    return false
}

private fun isValidDnsLabel(label: String): Boolean =
    label.length in 1..63 &&
        label.first() != '-' &&
        label.last() != '-' &&
        label.all { it in 'a'..'z' || it in '0'..'9' || it == '-' }

private fun matchesAllowedHost(host: String, allowed: String): Boolean {
    val domain = allowed.lowercase(Locale.ROOT).trim().trimEnd('.')
    if ('.' !in domain || isDisallowedPackHost(domain)) return false
    return host == domain || host.endsWith(".$domain")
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

/**
 * What a host answered: [body] only with status 200; [contentLength] is negative
 * when it did not say; [location] is where a redirect says to go, as written.
 */
internal class PackHttpResponse(
    val status: Int,
    val contentLength: Long,
    val body: InputStream?,
    val location: String? = null,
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
 * an answer other than 200, for [RegionalPackTransport] to look at. [connect] is
 * given only to answer from a test's own server.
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
            return PackHttpResponse(status, connection.contentLengthLong, body, connection.getHeaderField("Location"), connection::disconnect)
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
    /** An answer other than 200, a redirect among them when none is followed. */
    HTTP_STATUS,
    /** More of them than [RegionalPackTransport.MAX_REDIRECTS]. */
    TOO_MANY_REDIRECTS,
    /** Back to an address already asked. */
    REDIRECT_LOOP,
    /** To nowhere, or to an address [isAllowedPackUrl] does not allow: `http`, say. */
    REDIRECT_NOT_ALLOWED,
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
    /** [RegionalM3daPackCoordinator]'s: too little free space to begin. */
    INSUFFICIENT_SPACE,
    /** [RegionalM3daPackCoordinator]'s: no manifest is loaded, or it does not offer the pack. */
    NOT_IN_MANIFEST,
    /** [RegionalM3daPackCoordinator]'s: what the host gave is no manifest ([RegionalM3daManifest.parse]). */
    BAD_MANIFEST,
    /** [RegionalM3daPackCoordinator]'s: the store waits for the player's word, and its dialog could not be opened. */
    CONFIRMATION_UNAVAILABLE,
}

/** What [RegionalM3daPackInstaller.install] did. */
internal sealed interface RegionalPackInstallResult {
    val pack: RegionalM3daPack

    /** [file] is whole and in its place, and its anchors beside it when it has any. */
    data class Installed(override val pack: RegionalM3daPack, val file: File, val landmarkCount: Int) : RegionalPackInstallResult

    data class Failed(
        override val pack: RegionalM3daPack,
        val problem: RegionalPackInstallProblem,
        /** With [RegionalPackInstallProblem.HTTP_STATUS] and the redirects refused. */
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
    private val transport: PackHttpTransport = RegionalPackTransport(),
    private val maxPackBytes: Long = MAX_PACK_BYTES,
) {
    /**
     * Installs [entry], in place of an older one of its region. Blocks: call it off
     * the main thread. [isCancelled] is asked before each piece is read and
     * once more before the files are put in place. [onProgress] is told, for the
     * two files together, the bytes so far and all there will be (negative while
     * that is not known); [onVerifying] once, when all of them are here and only
     * the last checks are left. Throws only what those three throw.
     */
    fun install(
        entry: RegionalM3daPackEntry,
        isCancelled: () -> Boolean = { false },
        onProgress: (downloadedBytes: Long, totalBytes: Long) -> Unit = { _, _ -> },
        onVerifying: () -> Unit = {},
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
            return Installation(entry, target, isCancelled, onProgress, onVerifying).run()
        } finally {
            INSTALLING.remove(key)
        }
    }

    private inner class Installation(
        private val entry: RegionalM3daPackEntry,
        private val target: File,
        private val isCancelled: () -> Boolean,
        private val onProgress: (Long, Long) -> Unit,
        private val onVerifying: () -> Unit,
    ) {
        private val pack = entry.pack
        private val part = File(packRoot, pack.partFileName)
        private val anchors = File(packRoot, anchorsFileName(pack.regionKey))
        private val anchorsPart = File(packRoot, anchors.name + RegionalM3daPackLocator.PART_SUFFIX)

        private val lastPart = if (entry.anchors == null) part else anchorsPart

        /** The old anchors while the new ones are put in place; a `.part`, so a cleanup knows it for one. */
        private val oldAnchors = File(packRoot, "${anchors.name}.old${RegionalM3daPackLocator.PART_SUFFIX}")

        private val parts = listOf(part, anchorsPart, oldAnchors)

        fun run(): RegionalPackInstallResult = try {
            for (file in parts) Files.deleteIfExists(file.toPath())
            Files.createDirectories(packRoot.toPath())
            fetchAndPlace()
        } catch (e: PackFetchException) {
            failed(pack, e.problem, e.httpStatus)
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
         * is there whole, with the bytes and the SHA-256 told ([fetchInto]).
         */
        private fun fetch(
            remote: RegionalM3daRemoteFile,
            into: File,
            limit: Long,
            onBytes: (bytes: Long, total: Long) -> Unit,
        ): RegionalPackInstallResult.Failed? {
            val digest = MessageDigest.getInstance("SHA-256")
            transport.fetchInto(remote.url, limit, remote.byteCount, digest, isCancelled, onBytes) {
                FileChannel.open(into.toPath(), StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)
            }
            if (into == lastPart) onVerifying()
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

    private fun failed(
        pack: RegionalM3daPack,
        problem: RegionalPackInstallProblem,
        httpStatus: Int? = null,
        headerProblem: M3daHeaderProblem? = null,
    ) = RegionalPackInstallResult.Failed(pack, problem, httpStatus, headerProblem)

    companion object {
        /**
         * Decision 2406: the most a region's pack may be, 128 MiB: above the 80 MiB
         * the encoder's packs are held to (`AndroidScene3DRegionalPacksTests`,
         * decision 2227) and far below Play's 512 MB for one asset pack. It stops a
         * host that never ends, not a pack that has grown. The size costs no
         * memory: a pack is written to the disk piece by piece, checked where it
         * lies and mapped, not read, by [Scene3DAsset].
         */
        const val MAX_PACK_BYTES = 128L shl 20
        private const val UNKNOWN = -1L

        /** The packs being installed now, by whichever installer. */
        private val INSTALLING: MutableSet<String> = ConcurrentHashMap.newKeySet()
    }
}
