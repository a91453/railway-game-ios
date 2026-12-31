package io.github.a91453.railwaygame

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URISyntaxException
import java.nio.ByteBuffer
import java.nio.channels.Channels
import java.nio.channels.FileChannel
import java.nio.channels.WritableByteChannel
import java.security.MessageDigest

// Decision 1996: what decision 1992's installer and the manifest are fetched
// through: redirects followed one by one, each address checked before it is
// asked, and one way to read an answer, to a file or to text. Plain Kotlin.

/** A file that was not fetched, and why. Any other [IOException] is the disk's. */
internal class PackFetchException(
    val problem: RegionalPackInstallProblem,
    /** With [RegionalPackInstallProblem.HTTP_STATUS] and the redirects refused. */
    val httpStatus: Int? = null,
    cause: Throwable? = null,
) : IOException(problem.name, cause)

/**
 * [PackHttpTransport] that follows redirects, as a CDN or a release page
 * answers with. [hop] asks one address and follows none itself. Every address,
 * the first and each a host leads to, must be one [isAllowedPackUrl] allows
 * before it is asked, so nothing leads from `https` to anything else, and
 * there is no switch that lets it. At most [maxRedirects] are followed, and
 * no address is asked twice. With [followRedirects] off a redirect is what it
 * was in decision 1992: an answer other than 200.
 */
internal class RegionalPackTransport(
    private val hop: PackHttpTransport = HttpsPackTransport(),
    private val followRedirects: Boolean = true,
    private val maxRedirects: Int = MAX_REDIRECTS,
    private val allowedHosts: Set<String> = DEFAULT_ALLOWED_PACK_HOSTS,
) : PackHttpTransport {
    override fun open(url: String): PackHttpResponse {
        if (!isAllowedPackUrl(url, allowedHosts)) throw PackFetchException(RegionalPackInstallProblem.URL_NOT_ALLOWED)
        var address = URI(url)
        // URI compares the scheme and the host in either case.
        val asked = hashSetOf(address)
        var followed = 0
        while (true) {
            val response = hop.open(address.toString())
            if (!followRedirects || response.status !in REDIRECT_STATUSES) return response
            response.close()
            fun refused(problem: RegionalPackInstallProblem) = PackFetchException(problem, response.status)
            if (followed >= maxRedirects) throw refused(RegionalPackInstallProblem.TOO_MANY_REDIRECTS)
            followed += 1
            address = redirectTarget(address, response.location, allowedHosts)
                ?: throw refused(RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED)
            if (!asked.add(address)) throw refused(RegionalPackInstallProblem.REDIRECT_LOOP)
        }
    }

    companion object {
        const val MAX_REDIRECTS = 5
        private val REDIRECT_STATUSES = setOf(301, 302, 303, 307, 308)
    }
}

/**
 * Where a `Location` of [location] leads from [from]: a whole address, or one
 * relative to [from]. `null` for none, for one that cannot be read, and for
 * one [isAllowedPackUrl] does not allow.
 */
internal fun redirectTarget(
    from: URI,
    location: String?,
    allowedHosts: Set<String> = DEFAULT_ALLOWED_PACK_HOSTS,
): URI? {
    if (location.isNullOrBlank()) return null
    val target = try {
        when {
            // java.net.URI goes by RFC 2396, not 3986: a query alone would lose the
            // file's name. And not every version of it puts the "/" after a bare host's name.
            location.startsWith("?") -> URI(from.toString().substringBefore('?') + location)
            from.rawPath.isNullOrEmpty() -> from.resolve("/").resolve(URI(location))
            else -> from.resolve(URI(location))
        }
    } catch (_: URISyntaxException) {
        return null
    }
    return target.toString().takeIf { isAllowedPackUrl(it, allowedHosts) }?.let(::URI)
}

/**
 * Reads [url] into what [openOutput] gives, which is asked for only once the
 * host has answered 200 with a size that may be. Never writes past [limit] or
 * [expectedBytes], and ends well only with every byte told there; a file is
 * then on the disk, not only handed to the system. [digest] is given the same
 * bytes. [isCancelled] is asked before each piece is read; [onBytes] is told
 * the bytes so far and all there will be, negative when not known. Blocks.
 */
@Throws(IOException::class)
internal fun PackHttpTransport.fetchInto(
    url: String,
    limit: Long,
    expectedBytes: Long? = null,
    digest: MessageDigest? = null,
    isCancelled: () -> Boolean = { false },
    onBytes: (bytes: Long, total: Long) -> Unit = { _, _ -> },
    openOutput: () -> WritableByteChannel,
) {
    fun refuse(problem: RegionalPackInstallProblem): Nothing = throw PackFetchException(problem)
    if (isCancelled()) refuse(RegionalPackInstallProblem.CANCELLED)
    if ((expectedBytes ?: 0L) > limit) refuse(RegionalPackInstallProblem.TOO_LARGE)
    fromNetwork { open(url) }.use { response ->
        val body = response.body
        if (response.status != HttpURLConnection.HTTP_OK || body == null) {
            throw PackFetchException(RegionalPackInstallProblem.HTTP_STATUS, response.status)
        }
        val told = response.contentLength.takeIf { it >= 0L }
        if (told != null && told > limit) refuse(RegionalPackInstallProblem.TOO_LARGE)
        val expected = expectedBytes ?: told
        if (told != null && told != expected) refuse(RegionalPackInstallProblem.WRONG_SIZE)

        var bytes = 0L
        openOutput().use { output ->
            val buffer = ByteArray(BUFFER_BYTES)
            while (true) {
                if (isCancelled()) refuse(RegionalPackInstallProblem.CANCELLED)
                val read = fromNetwork { body.read(buffer) }
                if (read < 0) break
                bytes += read
                if (bytes > limit) refuse(RegionalPackInstallProblem.TOO_LARGE)
                if (expected != null && bytes > expected) refuse(RegionalPackInstallProblem.WRONG_SIZE)
                digest?.update(buffer, 0, read)
                val piece = ByteBuffer.wrap(buffer, 0, read)
                while (piece.hasRemaining()) output.write(piece)
                onBytes(bytes, expected ?: -1L)
            }
            // On the disk before it takes an installed file's place.
            (output as? FileChannel)?.force(true)
        }
        if (expected != null && bytes != expected) refuse(RegionalPackInstallProblem.WRONG_SIZE)
    }
}

/** The most a manifest may be: a few regions' take a few KB. */
internal const val MAX_MANIFEST_BYTES = 256L shl 10

/** [url]'s text (UTF-8), of [limit] bytes at the most. Blocks. */
@Throws(PackFetchException::class)
internal fun PackHttpTransport.fetchText(
    url: String,
    limit: Long = MAX_MANIFEST_BYTES,
    isCancelled: () -> Boolean = { false },
): String {
    val bytes = ByteArrayOutputStream()
    fetchInto(url, limit, isCancelled = isCancelled) { Channels.newChannel(bytes) }
    return bytes.toByteArray().toString(Charsets.UTF_8)
}

private const val BUFFER_BYTES = 1 shl 16

private inline fun <T> fromNetwork(read: () -> T): T =
    try {
        read()
    } catch (e: PackFetchException) {
        throw e
    } catch (e: IOException) {
        throw PackFetchException(RegionalPackInstallProblem.NETWORK, cause = e)
    }
