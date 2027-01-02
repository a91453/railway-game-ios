package io.github.a91453.railwaygame

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.URI
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 1996: redirects are followed one by one and only to `https`, a pack
 * is not begun without room for it, and each pack's download can be followed and
 * cancelled by itself. As in [RegionalM3daPackInstallerTest], the app's own
 * transport is run and only the address it connects to is changed: each host is
 * a folder of one server on this machine, so every address here is an `https`
 * one and is checked as a player's is.
 */
class RegionalM3daPackCoordinatorTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val packRoot: File by lazy { RegionalM3daPackLocator.packRoot(tempDir.root) }
    private val server = HttpServer.create(InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0)
    private val serverThreads = Executors.newCachedThreadPool()
    private val scope = CoroutineScope(SupervisorJob())

    /** Every address connected to, in order. */
    private val asked = CopyOnWriteArrayList<String>()

    /** Lets every answer held back by a test go on, so none outlives it. */
    private val holds = CopyOnWriteArrayList<CountDownLatch>()

    @Before
    fun startServer() {
        server.executor = serverThreads
        server.start()
    }

    @After
    fun stopServer() {
        holds.forEach { it.countDown() }
        scope.cancel()
        server.stop(0)
        serverThreads.shutdownNow()
    }

    private val hop = HttpsPackTransport { url ->
        asked += url.toString()
        URL("http", "127.0.0.1", server.address.port, "/${url.host}${url.file}").openConnection()
    }

    /** [at] is a host and a path: `cdn.example/pack`. */
    private fun serve(at: String, answer: (HttpExchange) -> Unit) {
        server.createContext("/$at") { exchange ->
            try {
                answer(exchange)
            } catch (_: IOException) {
                // The app has left.
            } finally {
                exchange.close()
            }
        }
    }

    private fun serve(at: String, bytes: ByteArray) = serve(at) { it.sendResponseHeaders(200, bytes.size.toLong()); it.responseBody.write(bytes) }

    private fun redirect(at: String, location: String?, status: Int = 302) = serve(at) {
        location?.let { to -> it.responseHeaders.add("Location", to) }
        it.sendResponseHeaders(status, -1)
    }

    /** Sends the first [sent] bytes of [bytes], and the rest once the second latch is let go; the first tells it is waiting. */
    private fun serveHeld(at: String, bytes: ByteArray, sent: Int = HELD_AFTER): Pair<CountDownLatch, CountDownLatch> {
        val waiting = CountDownLatch(1)
        val hold = CountDownLatch(1).also { holds += it }
        serve(at) {
            it.sendResponseHeaders(200, bytes.size.toLong())
            it.responseBody.write(bytes, 0, sent)
            it.responseBody.flush()
            waiting.countDown()
            hold.await(20, TimeUnit.SECONDS)
            it.responseBody.write(bytes, sent, bytes.size - sent)
        }
        return waiting to hold
    }

    private fun CountDownLatch.reached() = assertTrue(await(20, TimeUnit.SECONDS))

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private val kansai = RegionalM3daPack.KANSAI
    private val kyushu = RegionalM3daPack.KYUSHU
    private val packBytes = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 9_000, 60), M3daTestPacks.Mesh("set-n700s-head", 3, 3)))
    private val anchorsBytes = """[{"baseHeight":0,"latitude":34.6873729,"longitude":135.5258584,"name":"osaka-castle"}]""".toByteArray()
    private val allBytes = (packBytes.size + anchorsBytes.size).toLong()

    private fun remote(at: String, bytes: ByteArray, byteCount: Long? = bytes.size.toLong()) =
        RegionalM3daRemoteFile("https://$at", sha256(bytes), byteCount)

    private fun filesThere(): List<String> = packRoot.list().orEmpty().sorted()

    /** An older pack of Kansai's, whole. */
    private val oldPack = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 4, 6)))

    private fun installOld() {
        packRoot.mkdirs()
        File(packRoot, "kansai_pack.m3da").writeBytes(oldPack)
    }

    private fun assertOldIsWhole() {
        assertEquals(listOf("kansai_pack.m3da"), filesThere())
        assertArrayEquals(oldPack, File(packRoot, "kansai_pack.m3da").readBytes())
    }

    // MARK: Redirects

    private fun install(at: String, transport: PackHttpTransport = RegionalPackTransport(hop)): RegionalPackInstallResult {
        asked.clear()
        return RegionalM3daPackInstaller(packRoot, transport).install(RegionalM3daPackEntry(kansai, remote(at, packBytes)))
    }

    private fun assertInstalledFrom(at: String, vararg addresses: String) {
        assertTrue(at, install(at) is RegionalPackInstallResult.Installed)
        assertEquals(at, addresses.toList(), asked)
        assertArrayEquals(at, packBytes, File(packRoot, "kansai_pack.m3da").readBytes())
        assertEquals(at, listOf("kansai_pack.m3da"), filesThere())
        packRoot.deleteRecursively()
    }

    /** Refused with nothing installed, and again over an older pack, which stays as it was. */
    private fun assertRefused(problem: RegionalPackInstallProblem, status: Int?, at: String, transport: PackHttpTransport = RegionalPackTransport(hop)) {
        val expected = RegionalPackInstallResult.Failed(kansai, problem, status)
        assertEquals(at, expected, install(at, transport))
        assertEquals(at, emptyList<String>(), filesThere())
        installOld()
        assertEquals(at, expected, install(at, transport))
        assertOldIsWhole()
        packRoot.deleteRecursively()
    }

    @Test
    fun oneRedirect_ofEveryKind_andTwo_areFollowed() {
        serve("cdn.example/pack", packBytes)
        for (status in listOf(301, 302, 303, 307, 308)) {
            redirect("packs.example/$status", "https://cdn.example/pack", status)
            assertInstalledFrom("packs.example/$status", "https://packs.example/$status", "https://cdn.example/pack")
        }
        // A release page's: to another host with a signed address, and from there once more.
        val signed = "https://files.example/a/b?sp=r&sig=x%2Fy%3D&name=attachment%3B%20kansai"
        redirect("packs.example/release", signed)
        redirect("files.example/a/b", "https://cdn.example/pack")
        assertInstalledFrom("packs.example/release", "https://packs.example/release", signed, "https://cdn.example/pack")
    }

    @Test
    fun aLocationMayBeRelative_andStaysHttps() {
        serve("cdn.example/v2/pack", packBytes)
        serve("cdn.example/pack", packBytes)
        for ((index, case) in listOf(
            "pack" to "https://cdn.example/v2/pack",
            "../pack" to "https://cdn.example/pack",
            "/v2/pack?x=1" to "https://cdn.example/v2/pack?x=1",
            "//cdn.example/pack" to "https://cdn.example/pack",
            "HTTPS://cdn.example/pack" to "https://cdn.example/pack",
        ).withIndex()) {
            val (location, address) = case
            redirect("cdn.example/v2/from$index", location)
            assertInstalledFrom("cdn.example/v2/from$index", "https://cdn.example/v2/from$index", address)
        }
        // What java.net.URI, by the older rule or in an older version, gets wrong.
        assertEquals("https://a.example/b/c?y=2", "${redirectTarget(URI("https://a.example/b/c?x=1"), "?y=2")}")
        assertEquals("https://a.example/evil.example/c", "${redirectTarget(URI("https://a.example"), "evil.example/c")}")
        assertEquals("https://a.example/evil.example/c", "${redirectTarget(URI("https://a.example?x=1"), "evil.example/c")}")
    }

    @Test
    fun fiveRedirectsAreFollowed_andTheSixthRefused() {
        serve("packs.example/end", packBytes)
        redirect("packs.example/r1", "/end")
        for (left in 2..6) redirect("packs.example/r$left", "/r${left - 1}")
        val five = (5 downTo 1).map { "https://packs.example/r$it" }
        assertInstalledFrom("packs.example/r5", *five.toTypedArray(), "https://packs.example/end")
        assertRefused(RegionalPackInstallProblem.TOO_MANY_REDIRECTS, 302, "packs.example/r6")
        assertEquals(listOf("https://packs.example/r6") + five, asked)
        // Another limit, and none at all.
        assertRefused(RegionalPackInstallProblem.TOO_MANY_REDIRECTS, 302, "packs.example/r2", RegionalPackTransport(hop, maxRedirects = 1))
        assertRefused(RegionalPackInstallProblem.TOO_MANY_REDIRECTS, 302, "packs.example/r1", RegionalPackTransport(hop, maxRedirects = 0))
        assertEquals(listOf("https://packs.example/r1"), asked)
    }

    @Test
    fun aLoop_isRefusedAtItsFirstTurn() {
        redirect("packs.example/a", "https://cdn.example/b")
        redirect("cdn.example/b", "https://packs.example/a")
        assertRefused(RegionalPackInstallProblem.REDIRECT_LOOP, 302, "packs.example/a")
        assertEquals(listOf("https://packs.example/a", "https://cdn.example/b"), asked)
        // To itself, its host's name in the other case.
        redirect("packs.example/self", "https://PACKS.example/self", 301)
        assertRefused(RegionalPackInstallProblem.REDIRECT_LOOP, 301, "packs.example/self")
        assertEquals(listOf("https://packs.example/self"), asked)
    }

    @Test
    fun aRedirectToAnythingButHttps_isRefused_andNeverAsked() {
        serve("cdn.example/pack", packBytes)
        val locations = listOf(
            "http://cdn.example/pack", "HTTP://cdn.example/pack", "http://cdn.example:443/pack", "http:/pack", "http:pack",
            "file:///etc/hosts", "javascript:alert(1)", "data:text/plain,x", "ftp://cdn.example/pack", "content://cdn.example/pack",
            "jar:https://cdn.example/a.jar!/b", "https:", "https://", "https:///pack", "https:cdn.example/pack",
            "https://user:word@cdn.example/pack", "//user@cdn.example/pack", "https://cdn.example/pack#x", "#x",
            "https://cdn.example/../pack", "../../../pack", "%2e%2e/pack", "https://cdn.example:0/pack",
            "https://cdn.example/a b", "https://cdn.example/a|b", "https://[cdn/pack", "", " ", null,
            "https://localhost/pack", "https://127.0.0.1/pack", "https://169.254.169.254/latest/meta-data/",
            "https://[::1]/pack", "https://[fe80::1]/pack", "https://evil.com/pack", "https://github.com@127.0.0.1/pack",
        )
        locations.forEachIndexed { index, location ->
            redirect("packs.example/v$index/x", location)
            assertRefused(RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED, 302, "packs.example/v$index/x")
            assertEquals("$location", listOf("https://packs.example/v$index/x"), asked)
        }
        for (location in locations + "https://cdn.example/圖" + "https://cdn.example/a\nb") {
            assertNull("$location", redirectTarget(URI("https://packs.example/v/x"), location))
        }
        // At the second redirect as at the first.
        redirect("packs.example/first", "https://cdn.example/second", 307)
        redirect("cdn.example/second", "http://cdn.example/pack", 308)
        assertRefused(RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED, 308, "packs.example/first")
        assertEquals(listOf("https://packs.example/first", "https://cdn.example/second"), asked)
        // And the address it begins from.
        asked.clear()
        val first = runCatching { RegionalPackTransport(hop).open("http://cdn.example/pack") }.exceptionOrNull()
        assertEquals(RegionalPackInstallProblem.URL_NOT_ALLOWED, (first as PackFetchException).problem)
        assertEquals(emptyList<String>(), asked)
    }

    @Test
    fun withRedirectsOff_oneIsAnAnswerOtherThan200_asIsOneNotToFollow() {
        serve("cdn.example/pack", packBytes)
        redirect("packs.example/moved", "https://cdn.example/pack")
        assertRefused(RegionalPackInstallProblem.HTTP_STATUS, 302, "packs.example/moved", RegionalPackTransport(hop, followRedirects = false))
        assertEquals(listOf("https://packs.example/moved"), asked)
        assertInstalledFrom("packs.example/moved", "https://packs.example/moved", "https://cdn.example/pack")
        for (status in listOf(300, 304, 305)) {
            redirect("packs.example/$status", "https://cdn.example/pack", status)
            assertRefused(RegionalPackInstallProblem.HTTP_STATUS, status, "packs.example/$status")
        }
        // What the last host answers is what counts.
        redirect("packs.example/gone", "https://cdn.example/none")
        assertRefused(RegionalPackInstallProblem.HTTP_STATUS, 404, "packs.example/gone")
    }

    @Test
    fun everyAnswerIsClosed_theRedirectsToo() {
        val open = CopyOnWriteArrayList<String>()
        val counted = PackHttpTransport { url ->
            open += url
            val next = mapOf("https://a.example/1" to "/2", "https://a.example/2" to "/3")[url]
            PackHttpResponse(if (next == null) 200 else 302, -1L, if (next == null) "text".byteInputStream() else null, next) { open -= url }
        }
        assertEquals("text", RegionalPackTransport(counted).fetchText("https://a.example/1"))
        assertEquals(emptyList<String>(), open)
        assertTrue(runCatching { RegionalPackTransport(counted, maxRedirects = 1).fetchText("https://a.example/1") }.isFailure)
        assertEquals(emptyList<String>(), open)
    }

    // MARK: The manifest

    private val manifestUrl = "https://packs.example/manifest.json"

    private fun record(pack: RegionalM3daPack, file: RegionalM3daRemoteFile, anchors: RegionalM3daRemoteFile? = null): String {
        fun fields(remote: RegionalM3daRemoteFile) =
            """"url":"${remote.url}","sha256":"${remote.sha256}"""" + remote.byteCount?.let { ""","byteCount":$it""" }.orEmpty()
        return """{"regionKey":"${pack.regionKey}",${fields(file)}${anchors?.let { ""","anchors":{${fields(it)}}""" }.orEmpty()}}"""
    }

    private fun manifestOf(vararg records: String) = """{"version":1,"packs":[${records.joinToString(",")}]}"""

    /** The device's free space, as a test says. */
    private class FakeSpace(@Volatile var available: Long = 1L shl 40) : StorageSpaceProbe {
        override fun availableBytes(): Long = available
        override fun totalBytes(): Long = 1L shl 40
    }

    private val space = FakeSpace()

    /** What [offering] has the host give at [manifestUrl]. */
    @Volatile
    private var offered: ByteArray? = null

    private fun serveOffered() = serve("packs.example/manifest.json") {
        val bytes = offered!!
        it.sendResponseHeaders(200, bytes.size.toLong())
        it.responseBody.write(bytes)
    }

    private fun coordinator(
        url: String = manifestUrl,
        probe: StorageSpaceProbe = space,
        scope: CoroutineScope = this.scope,
        onPackInstalled: (RegionalM3daPack) -> Unit = {},
    ) = RegionalM3daPackCoordinator(url, packRoot, scope, probe, RegionalPackTransport(hop), onPackInstalled = onPackInstalled)

    /** [coordinator] with a manifest of [records] loaded, in place of any before, and nothing asked for since. */
    private fun RegionalM3daPackCoordinator.offering(vararg records: String): RegionalM3daPackCoordinator {
        if (offered == null) serveOffered()
        offered = manifestOf(*records).toByteArray()
        assertTrue(runBlocking { loadManifest() } is RegionalManifestResult.Loaded)
        asked.clear()
        return this
    }

    private val anchorsRemote = remote("cdn.example/kansai_anchors", anchorsBytes)

    /** Kansai's pack and anchors, served. */
    private fun kansaiRecord(): String {
        serve("cdn.example/kansai", packBytes)
        serve("cdn.example/kansai_anchors", anchorsBytes)
        return record(kansai, remote("cdn.example/kansai", packBytes), anchorsRemote)
    }

    private fun RegionalPackState.isOver() =
        this is RegionalPackState.Installed || this is RegionalPackState.Failed || this == RegionalPackState.Cancelled

    private fun RegionalM3daPackCoordinator.await(pack: RegionalM3daPack, wanted: (RegionalPackState) -> Boolean = { it.isOver() }): RegionalPackState =
        runBlocking { withTimeout(20_000) { state(pack).first(wanted) } }

    private fun RegionalM3daPackCoordinator.installAndAwait(pack: RegionalM3daPack): RegionalPackState {
        assertTrue(startInstall(pack))
        return await(pack)
    }

    /** Every state of [pack] from now on, told on the thread that sets it, so that none is passed over. */
    private fun RegionalM3daPackCoordinator.statesOf(pack: RegionalM3daPack): List<RegionalPackState> {
        val seen = CopyOnWriteArrayList<RegionalPackState>()
        scope.launch(Dispatchers.Unconfined) { state(pack).collect { seen += it } }
        return seen
    }

    /** The states seen up to [last]: a state is there to be read a moment before those following it are told. */
    private fun List<RegionalPackState>.upTo(last: RegionalPackState): List<RegionalPackState> {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20)
        while (last() != last && System.nanoTime() < deadline) Thread.sleep(1)
        return toList().also { assertEquals(last, it.last()) }
    }

    @Test
    fun aManifestThatCannotBeRead_leavesTheOneLoadedBefore() {
        redirect("packs.example/manifest.json", "https://cdn.example/m1")
        val good = manifestOf(kansaiRecord())
        var answer: (HttpExchange) -> Unit = {}
        serve("cdn.example/m1") { answer(it) }
        fun answers(text: String, told: Boolean = true) {
            val bytes = text.toByteArray()
            answer = { it.sendResponseHeaders(200, if (told) bytes.size.toLong() else 0L); it.responseBody.write(bytes) }
        }
        val coordinator = coordinator()
        fun load() = runBlocking { coordinator.loadManifest() }

        // None loaded yet.
        answer = { it.sendResponseHeaders(404, -1) }
        assertEquals(RegionalManifestResult.Failed(RegionalPackInstallProblem.HTTP_STATUS, 404), load())
        assertNull(coordinator.manifest.value)

        // Through a redirect, as large as one may be.
        answers(good.padEnd(256 * 1024))
        val loaded = (load() as RegionalManifestResult.Loaded).manifest
        assertEquals(listOf("https://packs.example/manifest.json", "https://cdn.example/m1"), asked.takeLast(2))
        assertEquals(RegionalM3daManifest.parse(good), loaded)
        assertEquals(loaded, coordinator.manifest.value)

        val bad = RegionalManifestResult.Failed(RegionalPackInstallProblem.BAD_MANIFEST)
        val large = RegionalManifestResult.Failed(RegionalPackInstallProblem.TOO_LARGE)
        for ((expected, prepare) in listOf<Pair<RegionalManifestResult, () -> Unit>>(
            RegionalManifestResult.Failed(RegionalPackInstallProblem.HTTP_STATUS, 503) to { answer = { it.sendResponseHeaders(503, -1) } },
            bad to { answers("<html>sign in</html>") },
            bad to { answers("") },
            bad to { answers(good.replace("\"version\":1", "\"version\":2")) },
            large to { answers(good.padEnd(256 * 1024 + 1)) },
            large to { answers(good.padEnd(256 * 1024 + 1), told = false) },
            RegionalManifestResult.Failed(RegionalPackInstallProblem.REDIRECT_NOT_ALLOWED, 302) to {
                answer = { it.responseHeaders.add("Location", "http://cdn.example/m2"); it.sendResponseHeaders(302, -1) }
            },
            // Cut short: here an end like any other, on Android the connection's failure.
            RegionalManifestResult.Failed(RegionalPackInstallProblem.WRONG_SIZE) to { answer = { it.sendResponseHeaders(200, 500); it.responseBody.write(1) } },
        )) {
            prepare()
            assertEquals(expected, load())
            assertEquals(loaded, coordinator.manifest.value)
        }
        // And a newer one takes its place.
        answers(manifestOf())
        assertEquals(RegionalManifestResult.Loaded(RegionalM3daManifest(emptyList())), load())
        assertEquals(RegionalM3daManifest(emptyList()), coordinator.manifest.value)

        asked.clear()
        val plain = runBlocking { coordinator(url = "http://packs.example/manifest.json").loadManifest() }
        assertEquals(RegionalManifestResult.Failed(RegionalPackInstallProblem.URL_NOT_ALLOWED), plain)
        assertEquals(emptyList<String>(), asked)
    }

    // MARK: A whole run

    @Test
    fun fromTheManifestToTheMap_everyStateInItsOrder() {
        val told = CopyOnWriteArrayList<String>()
        val isTold = CountDownLatch(1)
        lateinit var coordinator: RegionalM3daPackCoordinator
        coordinator = coordinator(onPackInstalled = { pack ->
            // Already so when it is told: the file, the state, and that it may be begun again.
            told += "$pack ${RegionalM3daPackLocator.inspect(pack, packRoot).status} ${coordinator.state(pack).value} ${coordinator.cancel(pack)}"
            isTold.countDown()
        })
        kansaiRecord()
        // The pack itself by two redirects.
        redirect("packs.example/k", "https://files.example/k")
        redirect("files.example/k", "https://cdn.example/kansai")
        coordinator.offering(record(kansai, remote("packs.example/k", packBytes), anchorsRemote))

        val seen = coordinator.statesOf(kansai)
        val installed = RegionalPackState.Installed(packBytes.size.toLong())
        assertEquals(installed, coordinator.installAndAwait(kansai))
        assertEquals(
            listOf("https://packs.example/k", "https://files.example/k", "https://cdn.example/kansai", "https://cdn.example/kansai_anchors"),
            asked,
        )
        assertEquals(listOf(RegionalPackState.Idle, RegionalPackState.CheckingSpace, RegionalPackState.Downloading(0L, allBytes)), seen.take(3))
        assertEquals(listOf(RegionalPackState.Downloading(allBytes, allBytes), RegionalPackState.Verifying, installed), seen.takeLast(3))
        val downloading = seen.drop(2).dropLast(2).map { it as RegionalPackState.Downloading }
        // More than one piece of the pack, then its anchors.
        assertTrue("$downloading", downloading.size > 3)
        assertTrue(downloading.all { it.totalBytes == allBytes })
        assertTrue(downloading.zipWithNext().all { (a, b) -> a.downloadedBytes < b.downloadedBytes })

        // Told after the state is set, on the installing thread.
        isTold.reached()
        assertEquals(listOf("KANSAI INSTALLED $installed false"), told)
        assertEquals(RegionalPackInspection(kansai, RegionalPackStatus.INSTALLED, packBytes.size.toLong(), 0L), RegionalM3daPackLocator.inspect(kansai, packRoot))
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())
        assertEquals(RegionalPackState.Idle, coordinator.state(kyushu).value)
    }

    @Test
    fun whenNoOneTellsTheSize_theTotalIsNotKnown_andVerifyingStillComes() {
        serve("cdn.example/untold") { it.sendResponseHeaders(200, 0); it.responseBody.write(packBytes) }
        val coordinator = coordinator().offering(record(kansai, remote("cdn.example/untold", packBytes, byteCount = null)))
        val told = coordinator.statesOf(kansai)
        val seen = told.upTo(coordinator.installAndAwait(kansai))
        assertEquals(RegionalPackState.Installed(packBytes.size.toLong()), seen.last())
        assertTrue(seen.filterIsInstance<RegionalPackState.Downloading>().all { it.totalBytes < 0L })
        assertEquals(RegionalPackState.Downloading(packBytes.size.toLong(), -1L), seen[seen.size - 3])
        assertEquals(RegionalPackState.Verifying, seen[seen.size - 2])
    }

    @Test
    fun aFailure_saysWhy_andMayBeTriedAgain() {
        val told = CopyOnWriteArrayList<RegionalM3daPack>()
        val coordinator = coordinator(onPackInstalled = { told += it })
        // Nothing loaded; below, nothing offered, and Taipei's, which the APK carries.
        val notOffered = RegionalPackState.Failed(RegionalPackInstallProblem.NOT_IN_MANIFEST)
        assertEquals(notOffered, coordinator.installAndAwait(kansai))
        var isUp = false
        serve("cdn.example/down") {
            if (isUp) it.sendResponseHeaders(200, packBytes.size.toLong()) else it.sendResponseHeaders(503, -1)
            it.responseBody.write(packBytes)
        }
        serve("cdn.example/page", "<html>".toByteArray())
        coordinator.offering(
            record(kansai, remote("cdn.example/down", packBytes)),
            record(kyushu, remote("cdn.example/page", "<html>".toByteArray())),
            record(RegionalM3daPack.TAIPEI, remote("cdn.example/down", packBytes)),
        )
        assertEquals(notOffered, coordinator.installAndAwait(RegionalM3daPack.HONG_KONG))
        assertEquals(RegionalPackState.Failed(RegionalPackInstallProblem.BUNDLED_IN_APK), coordinator.installAndAwait(RegionalM3daPack.TAIPEI))
        assertEquals(emptyList<String>(), asked)
        assertFalse(packRoot.exists())

        assertEquals(
            RegionalPackState.Failed(RegionalPackInstallProblem.BAD_PACK, headerProblem = M3daHeaderProblem.TOO_SHORT),
            coordinator.installAndAwait(kyushu),
        )
        assertEquals(RegionalPackState.Failed(RegionalPackInstallProblem.HTTP_STATUS, httpStatus = 503), coordinator.installAndAwait(kansai))
        assertEquals(emptyList<RegionalM3daPack>(), told)
        isUp = true
        assertTrue(coordinator.startInstall(kansai))
        assertTrue(coordinator.await(kansai) is RegionalPackState.Installed)
    }

    // MARK: Room

    @Test
    fun withoutRoom_itIsNotBegun_andNothingIsTouched() {
        val coordinator = coordinator().offering(kansaiRecord())
        val required = allBytes + (64L shl 20)
        for (available in listOf(0L, allBytes, required - 1)) {
            space.available = available
            val short = RegionalPackState.Failed(RegionalPackInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = available)
            val seen = coordinator.statesOf(kansai)
            assertEquals(short, coordinator.installAndAwait(kansai))
            // Not even the folder is made.
            assertFalse(packRoot.exists())
            assertEquals(listOf(RegionalPackState.CheckingSpace, short), seen.upTo(short).takeLast(2))

            installOld()
            // A cut-short download is not taken away either.
            File(packRoot, kansai.partFileName).writeBytes(ByteArray(9))
            assertEquals(short, coordinator.installAndAwait(kansai))
            assertEquals(9L, File(packRoot, kansai.partFileName).length())
            assertTrue(File(packRoot, kansai.partFileName).delete())
            assertOldIsWhole()
            packRoot.deleteRecursively()
        }
        assertEquals(emptyList<String>(), asked)
        // With just enough, it is.
        space.available = required
        assertTrue(coordinator.installAndAwait(kansai) is RegionalPackState.Installed)
    }

    @Test
    fun whenTheDeviceDoesNotSay_itIsTried() {
        space.available = -1L
        val served = kansaiRecord()
        assertTrue(coordinator().offering(served).installAndAwait(kansai) is RegionalPackState.Installed)
        packRoot.deleteRecursively()
        val broken = object : StorageSpaceProbe {
            override fun availableBytes(): Long = error("no answer")
            override fun totalBytes(): Long = error("no answer")
        }
        assertTrue(coordinator(probe = broken).offering(served).installAndAwait(kansai) is RegionalPackState.Installed)
        assertEquals(RegionalPackStatus.INSTALLED, RegionalM3daPackLocator.inspect(kansai, packRoot).status)
    }

    @Test
    fun aSizeNotTold_countsAsTheLargest_andOnePastTheLimitIsTooLarge() {
        kansaiRecord()
        val coordinator = coordinator().offering(
            record(kansai, remote("cdn.example/kansai", packBytes, byteCount = null), anchorsRemote.copy(byteCount = null)),
            record(kyushu, remote("cdn.example/kansai", packBytes, byteCount = 1L shl 50)),
            record(RegionalM3daPack.ROVANIEMI, remote("cdn.example/kansai", packBytes, byteCount = Long.MAX_VALUE)),
        )
        // Decision 2406: the largest pack is more than what is left free, so it is asked for beside it.
        val most = RegionalM3daPackInstaller.MAX_PACK_BYTES + MAX_ANCHORS_FILE_BYTES + RegionalM3daPackCoordinator.HEADROOM_BYTES
        space.available = most - 1
        val short = coordinator.installAndAwait(kansai) as RegionalPackState.Failed
        assertEquals(most, short.requiredBytes)
        space.available = most
        assertTrue(coordinator.installAndAwait(kansai) is RegionalPackState.Installed)
        space.available = 1L shl 40
        for (pack in listOf(kyushu, RegionalM3daPack.ROVANIEMI)) {
            assertEquals(RegionalPackState.Failed(RegionalPackInstallProblem.TOO_LARGE), coordinator.installAndAwait(pack))
        }
    }

    @Test
    fun whatTheOthersHaveStillToWrite_isCounted() {
        val (waiting, hold) = serveHeld("cdn.example/slow", packBytes)
        val coordinator = coordinator().offering(record(kyushu, remote("cdn.example/slow", packBytes)), kansaiRecord())
        // Room for either, not for both.
        val headroom = 64L shl 20
        space.available = headroom + allBytes + 50
        assertTrue(coordinator.startInstall(kyushu))
        waiting.reached()
        coordinator.await(kyushu) { it is RegionalPackState.Downloading && it.downloadedBytes >= HELD_AFTER }
        val short = coordinator.installAndAwait(kansai) as RegionalPackState.Failed
        assertEquals(RegionalPackInstallProblem.INSUFFICIENT_SPACE, short.problem)
        val written = (coordinator.state(kyushu).value as RegionalPackState.Downloading).downloadedBytes
        assertEquals(headroom + allBytes + packBytes.size - written, short.requiredBytes)
        hold.countDown()
        assertTrue(coordinator.await(kyushu) is RegionalPackState.Installed)
        // It has written all it will: only its own bytes count again.
        assertTrue(coordinator.installAndAwait(kansai) is RegionalPackState.Installed)
    }

    // MARK: Once at a time, and cancelled

    @Test
    fun startedAgainWhileUnderWay_isPassedOver() {
        val (waiting, hold) = serveHeld("cdn.example/slow", packBytes)
        val coordinator = coordinator().offering(record(kansai, remote("cdn.example/slow", packBytes)))
        val seen = coordinator.statesOf(kansai)
        // Eight at once, and one gets it.
        val barrier = CyclicBarrier(8)
        val begun = (1..8).map { serverThreads.submit<Boolean> { barrier.await(); coordinator.startInstall(kansai) } }.map { it.get(20, TimeUnit.SECONDS) }
        assertEquals(1, begun.count { it })
        waiting.reached()
        coordinator.await(kansai) { it is RegionalPackState.Downloading && it.downloadedBytes >= HELD_AFTER }
        val before = coordinator.state(kansai).value
        val part = File(packRoot, kansai.partFileName)
        val partBytes = part.length()
        assertFalse(coordinator.startInstall(kansai))
        assertEquals(before, coordinator.state(kansai).value)
        assertEquals(partBytes, part.length())
        hold.countDown()
        assertTrue(coordinator.await(kansai) is RegionalPackState.Installed)
        assertEquals(listOf("https://cdn.example/slow"), asked)
        assertEquals(1, seen.count { it == RegionalPackState.CheckingSpace })
        // Once it is over it may be begun anew, over the one installed.
        assertTrue(coordinator.startInstall(kansai))
        assertTrue(coordinator.await(kansai) is RegionalPackState.Installed)
        assertEquals(2, asked.size)
    }

    @Test
    fun oneIsCancelled_andTheOtherGoesOn() {
        installOld()
        val (kansaiWaiting, kansaiHold) = serveHeld("cdn.example/slow1", packBytes)
        val (kyushuWaiting, kyushuHold) = serveHeld("cdn.example/slow2", packBytes)
        val told = CopyOnWriteArrayList<RegionalM3daPack>()
        val coordinator = coordinator(onPackInstalled = { told += it })
            .offering(record(kansai, remote("cdn.example/slow1", packBytes)), record(kyushu, remote("cdn.example/slow2", packBytes)))
        assertFalse(coordinator.cancel(kansai))
        assertEquals(RegionalPackState.Idle, coordinator.state(kansai).value)
        assertTrue(coordinator.startInstall(kansai))
        assertTrue(coordinator.startInstall(kyushu))
        kansaiWaiting.reached()
        kyushuWaiting.reached()
        for (pack in listOf(kansai, kyushu)) coordinator.await(pack) { it is RegionalPackState.Downloading && it.downloadedBytes > 0L }

        assertTrue(coordinator.cancel(kansai))
        kansaiHold.countDown()
        assertEquals(RegionalPackState.Cancelled, coordinator.await(kansai))
        // Its .part is gone, its older pack whole, and the other's download where it was.
        assertEquals(listOf("kansai_pack.m3da", "kyushu_pack.m3da.part"), filesThere())
        assertArrayEquals(oldPack, File(packRoot, "kansai_pack.m3da").readBytes())
        assertTrue(coordinator.state(kyushu).value is RegionalPackState.Downloading)
        assertFalse(coordinator.cancel(kansai))

        kyushuHold.countDown()
        assertTrue(coordinator.await(kyushu) is RegionalPackState.Installed)
        assertArrayEquals(packBytes, File(packRoot, "kyushu_pack.m3da").readBytes())
        // And the one cancelled may be begun again.
        assertTrue(coordinator.startInstall(kansai))
        assertTrue(coordinator.await(kansai) is RegionalPackState.Installed)
        assertEquals(RegionalPackState.Installed(packBytes.size.toLong()), coordinator.state(kyushu).value)
        assertArrayEquals(packBytes, File(packRoot, "kansai_pack.m3da").readBytes())
    }

    @Test
    fun cancelledAtAnyMoment_theOldPackStays() {
        installOld()
        val coordinator = coordinator().offering(kansaiRecord())
        val moments = listOf<(RegionalPackState) -> Boolean>(
            { it == RegionalPackState.CheckingSpace },
            { it == RegionalPackState.Downloading(0L, allBytes) },
            { it is RegionalPackState.Downloading && it.downloadedBytes > 0L },
            { it == RegionalPackState.Verifying },
        )
        for ((index, moment) in moments.withIndex()) {
            val watching = CoroutineScope(SupervisorJob())
            watching.launch(Dispatchers.Unconfined) { coordinator.state(kansai).collect { if (moment(it)) coordinator.cancel(kansai) } }
            assertTrue(coordinator.startInstall(kansai))
            assertEquals("$index", RegionalPackState.Cancelled, coordinator.await(kansai))
            assertOldIsWhole()
            watching.cancel()
        }
        assertTrue(coordinator.installAndAwait(kansai) is RegionalPackState.Installed)
    }

    @Test
    fun aFailureAfterACancel_isACancel() {
        val asking = CountDownLatch(1)
        val hold = CountDownLatch(1).also { holds += it }
        val slowProbe = object : StorageSpaceProbe {
            override fun availableBytes(): Long = 0L.also { asking.countDown(); hold.await(20, TimeUnit.SECONDS) }
            override fun totalBytes(): Long = 0L
        }
        val coordinator = coordinator(probe = slowProbe).offering(kansaiRecord())
        assertTrue(coordinator.startInstall(kansai))
        asking.reached()
        assertTrue(coordinator.cancel(kansai))
        // Still under way until it has let go.
        assertFalse(coordinator.startInstall(kansai))
        hold.countDown()
        assertEquals(RegionalPackState.Cancelled, coordinator.await(kansai))
        assertFalse(packRoot.exists())
    }

    @Test
    fun whenTheScopeIsOver_noDownloadIsLeftUnderWay() {
        val (waiting, hold) = serveHeld("cdn.example/slow", packBytes)
        val own = CoroutineScope(SupervisorJob())
        val coordinator = coordinator(scope = own).offering(record(kansai, remote("cdn.example/slow", packBytes)))
        assertTrue(coordinator.startInstall(kansai))
        waiting.reached()
        own.cancel()
        hold.countDown()
        assertEquals(RegionalPackState.Cancelled, coordinator.await(kansai))
        assertEquals(emptyList<String>(), filesThere())
        // One begun after it never runs, and does not stand as if it did.
        assertTrue(coordinator.startInstall(kansai))
        assertEquals(RegionalPackState.Cancelled, coordinator.state(kansai).value)
        assertFalse(coordinator.cancel(kansai))
    }

    /** Held by their source: no Android, no library but coroutines, no way past `https`, and redirects followed as the app makes them. */
    @Test
    fun theyArePlainKotlin() {
        for (name in listOf("RegionalPackTransport.kt", "RegionalM3daPackCoordinator.kt")) {
            val source = StringsAndWiringTestSources.source(name)
            assertFalse(name, Regex("""^import (android|okhttp|com\.)""", RegexOption.MULTILINE).containsMatchIn(source))
            assertFalse(name, source.contains("http://"))
        }
        for (name in listOf("RegionalM3daPackInstaller.kt", "RegionalM3daPackCoordinator.kt")) {
            assertTrue(name, StringsAndWiringTestSources.source(name).contains("transport: PackHttpTransport = RegionalPackTransport(),"))
        }
    }

    // MARK: Decision 2609: room for a pack that Play brings

    private fun onPlay(play: FakePlayDelivery) =
        RegionalM3daPackCoordinator(packRoot = packRoot, scope = scope, space = space, playAssetDelivery = play)

    @Test
    fun withoutRoomForPlaysPack_playIsNotAsked() {
        for (regional in PlayRegionalAssetPack.entries) {
            val play = FakePlayDelivery()
            val coordinator = onPlay(play)
            val required = estimatedRegionBytes(regional) * 2 + (256L shl 20)
            for (available in listOf(0L, estimatedRegionBytes(regional), required - 1)) {
                space.available = available
                assertEquals(
                    RegionalPackState.Failed(RegionalPackInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = available),
                    coordinator.installAndAwait(regional.m3daPack),
                )
            }
            assertEquals(emptyList<PlayRegionalAssetPack>(), play.fetched)
            // Enough to the byte, and a device that does not say: Play is asked.
            for (available in listOf(required, -1L)) {
                space.available = available
                play.onFetch = PlayAssetPackStatus.Failed(PlayAssetPackError.NETWORK_UNAVAILABLE)
                assertEquals(RegionalPackState.Failed(RegionalPackInstallProblem.NETWORK), coordinator.installAndAwait(regional.m3daPack))
            }
            assertEquals(listOf(regional, regional), play.fetched)
        }
    }

    @Test
    fun whenPlayHasNoRoom_thatIsWhatIsSaid_whateverIsKnown() {
        val regional = PlayRegionalAssetPack.KANSAI
        val play = FakePlayDelivery()
        val coordinator = onPlay(play)
        val plenty = 1L shl 33
        for ((available, told) in listOf(plenty to plenty, -1L to null)) {
            space.available = available
            // Not told, less than is free, and more.
            for (total in listOf(null, 120L shl 20, 1L shl 34)) {
                play.onFetch = PlayAssetPackStatus.Failed(PlayAssetPackError.INSUFFICIENT_STORAGE, errorCode = -10, totalBytes = total)
                assertEquals(
                    RegionalPackState.Failed(
                        RegionalPackInstallProblem.INSUFFICIENT_SPACE,
                        requiredBytes = total ?: estimatedRegionBytes(regional),
                        availableBytes = told,
                    ),
                    coordinator.installAndAwait(kansai),
                )
            }
        }
    }

    /** The estimate is no less than what the release puts in each pack's 2D part, and leaves room for its 3D one. */
    @Test
    fun theEstimate_coversTheMapsInTheRepository() {
        for (regional in PlayRegionalAssetPack.entries) {
            val maps = regional.basemapFolders.flatMap { folder ->
                listOf("basemap.pmtiles", "terrain.pmtiles").map {
                    StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks/${folder.directory}/$it")
                }
            }.filter { it.isFile }.sumOf { it.length() }
            assertTrue("$regional: $maps", maps < estimatedRegionBytes(regional))
        }
    }

    @Test
    fun cancelledBeforePlayIsAsked_itIsNeverAsked_andAHoldIsLetGoOnce() {
        val play = FakePlayDelivery()
        val kept = PlayDownloadHold.of(play, PlayRegionalAssetPack.KANSAI)
        assertEquals(true, kept?.fetch())
        kept?.letGo(cancelsDownload = false)
        kept?.letGo()
        assertEquals(emptyList<PlayRegionalAssetPack>(), play.cancelled)
        val early = PlayDownloadHold.of(play, PlayRegionalAssetPack.KYUSHU)
        early?.letGo()
        early?.letGo()
        assertNull(early?.fetch())
        assertEquals(listOf(PlayRegionalAssetPack.KYUSHU), play.cancelled)
        assertEquals(listOf(PlayRegionalAssetPack.KANSAI), play.fetched)
    }

    private companion object {
        /** How much [serveHeld] sends before it waits. */
        const val HELD_AFTER = 100
    }
}
