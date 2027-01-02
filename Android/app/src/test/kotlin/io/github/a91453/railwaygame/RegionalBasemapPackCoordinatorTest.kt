package io.github.a91453.railwaygame

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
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
 * Decision 2005: base maps are fetched by the 3D packs' transport, a map and its
 * prefectures are followed, cancelled and tried again as one download, and
 * base maps and 3D packs leave each other room on the disk. As in
 * [RegionalM3daPackCoordinatorTest], the app's own transport is run and only the
 * address it connects to is changed: each host is a folder of one server on this
 * machine, so every address here is an `https` one and is checked as a player's is.
 */
class RegionalBasemapPackCoordinatorTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val managedRoot: File by lazy { RegionalBasemapPackLocator.packRoot(tempDir.root) }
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

    /** [at] is a host and a path: `cdn.example/kansai`. */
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

    private fun HttpExchange.give(bytes: ByteArray) {
        sendResponseHeaders(200, bytes.size.toLong())
        responseBody.write(bytes)
    }

    private fun serve(at: String, bytes: ByteArray) = serve(at) { it.give(bytes) }

    private fun redirect(at: String, location: String?, status: Int = 302) = serve(at) {
        location?.let { to -> it.responseHeaders.add("Location", to) }
        it.sendResponseHeaders(status, -1)
    }

    /** Sends the first bytes of [bytes], and the rest once the second latch is let go; the first tells it is waiting. */
    private fun serveHeld(at: String, bytes: ByteArray): Pair<CountDownLatch, CountDownLatch> {
        val waiting = CountDownLatch(1)
        val hold = CountDownLatch(1).also { holds += it }
        serve(at) {
            it.sendResponseHeaders(200, bytes.size.toLong())
            it.responseBody.write(bytes, 0, HELD_AFTER)
            it.responseBody.flush()
            waiting.countDown()
            hold.await(20, TimeUnit.SECONDS)
            it.responseBody.write(bytes, HELD_AFTER, bytes.size - HELD_AFTER)
        }
        return waiting to hold
    }

    private fun CountDownLatch.reached() = assertTrue(await(20, TimeUnit.SECONDS))

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    /** A PMTiles v3 header, then bytes told apart by [seed]. */
    private fun archive(seed: Int, size: Int): ByteArray = ByteArray(size) { (it * 31 + seed).toByte() }.also {
        "PMTiles".toByteArray(Charsets.US_ASCII).copyInto(it)
        it[7] = 3
    }

    private val kansai = RegionalBasemapMap.KANSAI
    private val main = kansai.main!!
    private val hyogo = BasemapPackFolder("kansai-hyogo")
    private val kyoto = BasemapPackFolder("kansai-kyoto")
    private val nara = BasemapPackFolder("kansai-nara")
    private val hongKong = RegionalBasemapMap.HONG_KONG

    /** More than one buffer. */
    private val basemapBytes = archive(1, size = 150_000)
    private val terrainBytes = archive(2, size = 3_000)
    private val hyogoBytes = archive(3, size = 5_000)
    private val kyotoBytes = archive(4, size = 6_000)
    private val mainBytes = (basemapBytes.size + terrainBytes.size).toLong()

    private fun remote(at: String, bytes: ByteArray, byteCount: Long? = bytes.size.toLong()) =
        RegionalBasemapRemoteFile("https://$at", sha256(bytes), byteCount)

    private fun file(folder: BasemapPackFolder, name: String) = File(File(managedRoot, folder.directory), name)
    private fun basemapOf(folder: BasemapPackFolder) = file(folder, "basemap.pmtiles")
    private fun terrainOf(folder: BasemapPackFolder) = file(folder, "terrain.pmtiles")

    /** Every file under the pack root, by its path from there. */
    private fun filesThere(): List<String> =
        managedRoot.walkTopDown().filter { it.isFile }.map { it.relativeTo(managedRoot).invariantSeparatorsPath }.sorted().toList()

    private val oldBasemap = archive(8, size = 700)
    private val oldTerrain = archive(9, size = 600)

    /** An older base map and hills of Kansai's, whole. */
    private fun installOld() {
        basemapOf(main).apply { parentFile!!.mkdirs() }.writeBytes(oldBasemap)
        terrainOf(main).writeBytes(oldTerrain)
    }

    private fun assertOldIsWhole(why: String) {
        assertEquals(why, listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
        assertArrayEquals(why, oldBasemap, basemapOf(main).readBytes())
        assertArrayEquals(why, oldTerrain, terrainOf(main).readBytes())
    }

    // MARK: The shared transport

    private fun installer(transport: PackHttpTransport = RegionalPackTransport(hop)) = RegionalBasemapPackInstaller(managedRoot, transport)

    /** Kansai's main folder with its base map, and then with its hills, from [at]; the other of the two is right. */
    private fun eitherFrom(at: String): List<RegionalBasemapFolderEntry> = listOf(
        RegionalBasemapFolderEntry(main, remote(at, terrainBytes), remote("cdn.example/hills", terrainBytes)),
        RegionalBasemapFolderEntry(main, remote("cdn.example/hills", terrainBytes), remote(at, terrainBytes)),
    )

    /** Refused with nothing installed, and again over an older map, which stays as it was; [addresses] are all that was asked for. */
    private fun assertRefused(
        problem: RegionalBasemapInstallProblem,
        status: Int?,
        at: String,
        addresses: List<String>,
        transport: PackHttpTransport = RegionalPackTransport(hop),
    ) {
        for (entry in eitherFrom(at)) {
            val expected = RegionalBasemapFolderResult.Failed(main, problem, status)
            for (isOldThere in listOf(false, true)) {
                if (isOldThere) installOld()
                asked.clear()
                assertEquals(at, expected, installer(transport).installFolder(entry))
                assertEquals(at, addresses, asked - "https://cdn.example/hills")
                if (isOldThere) assertOldIsWhole(at) else assertEquals(at, emptyList<String>(), filesThere())
            }
            managedRoot.deleteRecursively()
        }
    }

    private fun assertInstalledFrom(at: String, addresses: List<String>) {
        for (entry in eitherFrom(at)) {
            installOld()
            asked.clear()
            assertTrue(at, installer().installFolder(entry) is RegionalBasemapFolderResult.Installed)
            assertEquals(at, addresses, asked - "https://cdn.example/hills")
            assertArrayEquals(at, terrainBytes, basemapOf(main).readBytes())
            assertArrayEquals(at, terrainBytes, terrainOf(main).readBytes())
            assertEquals(at, listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
        }
        managedRoot.deleteRecursively()
    }

    @Test
    fun oneToFiveRedirects_ofEveryKind_areFollowed_andTheSixthRefused() {
        serve("cdn.example/hills", terrainBytes)
        serve("cdn.example/end", terrainBytes)
        for (status in listOf(301, 302, 303, 307, 308)) {
            // Each to another host, the last to the file.
            redirect("host1.example/$status/r1", "https://cdn.example/end", status)
            for (left in 2..6) redirect("host$left.example/$status/r$left", "https://host${left - 1}.example/$status/r${left - 1}", status)
            fun hops(count: Int) = (count downTo 1).map { "https://host$it.example/$status/r$it" }
            for (count in 1..5) assertInstalledFrom("host$count.example/$status/r$count", hops(count) + "https://cdn.example/end")
            assertRefused(RegionalBasemapInstallProblem.TOO_MANY_REDIRECTS, status, "host6.example/$status/r6", hops(6))
        }
    }

    @Test
    fun aRedirectLoop_isRefusedAtItsFirstTurn() {
        serve("cdn.example/hills", terrainBytes)
        redirect("maps.example/a", "https://cdn.example/b", 307)
        redirect("cdn.example/b", "https://maps.example/a", 301)
        assertRefused(RegionalBasemapInstallProblem.REDIRECT_LOOP, 301, "maps.example/a", listOf("https://maps.example/a", "https://cdn.example/b"))
        redirect("maps.example/self", "https://MAPS.example/self")
        assertRefused(RegionalBasemapInstallProblem.REDIRECT_LOOP, 302, "maps.example/self", listOf("https://maps.example/self"))
    }

    @Test
    fun aRedirectToAnythingButHttps_isRefused_andNeverAsked() {
        serve("cdn.example/hills", terrainBytes)
        serve("cdn.example/map", terrainBytes)
        listOf(
            "http://cdn.example/map", "HTTP://cdn.example/map", "http://cdn.example:443/map", "file:///etc/hosts", "javascript:alert(1)",
            "ftp://cdn.example/map", "content://cdn.example/map", "jar:https://cdn.example/a.jar!/b", "https://", "https:///map",
            "https://user:word@cdn.example/map", "//user@cdn.example/map", "https://cdn.example/map#x", "https://cdn.example/../map",
            "%2e%2e/map", "https://cdn.example:0/map", "https://cdn.example/a b", "", null,
        ).forEachIndexed { index, location ->
            redirect("maps.example/v$index/x", location)
            assertRefused(RegionalBasemapInstallProblem.REDIRECT_NOT_ALLOWED, 302, "maps.example/v$index/x", listOf("https://maps.example/v$index/x"))
        }
        // At the second redirect as at the first.
        redirect("maps.example/first", "https://cdn.example/second", 303)
        redirect("cdn.example/second", "http://cdn.example/map", 308)
        assertRefused(
            RegionalBasemapInstallProblem.REDIRECT_NOT_ALLOWED, 308, "maps.example/first",
            listOf("https://maps.example/first", "https://cdn.example/second"),
        )
    }

    @Test
    fun withRedirectsOff_oneIsAnAnswerOtherThan200() {
        serve("cdn.example/hills", terrainBytes)
        serve("cdn.example/map", terrainBytes)
        redirect("maps.example/moved", "https://cdn.example/map")
        val off = RegionalPackTransport(hop, followRedirects = false)
        assertRefused(RegionalBasemapInstallProblem.HTTP_STATUS, 302, "maps.example/moved", listOf("https://maps.example/moved"), off)
        assertInstalledFrom("maps.example/moved", listOf("https://maps.example/moved", "https://cdn.example/map"))
    }

    @Test
    fun everyProblemOfAFetch_hasItsNameHere() {
        val own = setOf(RegionalPackInstallProblem.BAD_PACK, RegionalPackInstallProblem.BAD_ANCHORS)
        for (problem in RegionalPackInstallProblem.entries - own) assertEquals(problem.name, problem.forBasemap().name)
        for (problem in own) assertEquals(RegionalBasemapInstallProblem.BAD_ARCHIVE, problem.forBasemap())
    }

    @Test
    fun verifying_isToldOnce_whenEveryByteIsHere_andNothingIsInItsPlace() {
        serve("cdn.example/basemap", basemapBytes)
        serve("cdn.example/hills", terrainBytes)
        installOld()
        val whole = RegionalBasemapFolderEntry(main, remote("cdn.example/basemap", basemapBytes), remote("cdn.example/hills", terrainBytes))
        for ((entry, bytes) in listOf(whole to mainBytes, whole.copy(terrain = null) to basemapBytes.size.toLong())) {
            installOld()
            val told = ArrayList<Long>()
            var last = 0L
            val result = installer().installFolder(entry, onVerifying = {
                told += last
                assertArrayEquals(oldBasemap, basemapOf(main).readBytes())
                assertArrayEquals(oldTerrain, terrainOf(main).readBytes())
            }) { now, _ -> last = now }
            assertTrue(result is RegionalBasemapFolderResult.Installed)
            assertEquals(listOf(bytes), told)
        }
        // Cut short, there is nothing to verify.
        val short = whole.copy(terrain = remote("cdn.example/none", terrainBytes))
        assertTrue(installer().installFolder(short, onVerifying = { error("told") }) is RegionalBasemapFolderResult.Failed)
    }

    // MARK: The manifest

    private fun record(folder: BasemapPackFolder, basemap: RegionalBasemapRemoteFile, terrain: RegionalBasemapRemoteFile? = null): String {
        fun fields(remote: RegionalBasemapRemoteFile) =
            """{"url":"${remote.url}","sha256":"${remote.sha256}"${remote.byteCount?.let { ""","byteCount":$it""" }.orEmpty()}}"""
        return """{"directory":"${folder.directory}","basemap":${fields(basemap)}${terrain?.let { ""","terrain":${fields(it)}""" }.orEmpty()}}"""
    }

    private fun manifestOf(vararg records: String) = """{"version":1,"folders":[${records.joinToString(",")}]}"""

    /** The device's free space, as a test says. */
    private class FakeSpace(@Volatile var available: Long = 1L shl 40) : StorageSpaceProbe {
        override fun availableBytes(): Long = available
        override fun totalBytes(): Long = 1L shl 40
    }

    private val space = FakeSpace()
    private val told = CopyOnWriteArrayList<RegionalBasemapMapResult>()

    /** What [offering] has the host give. */
    @Volatile
    private var offered: ByteArray? = null

    private fun coordinator(
        url: String = "https://maps.example/manifest.json",
        probe: StorageSpaceProbe = space,
        scope: CoroutineScope = this.scope,
        ledger: PackSpaceReservationLedger = PackSpaceReservationLedger(),
        onMapInstalled: ((RegionalBasemapMap, RegionalBasemapMapResult) -> Unit)? = { _, result -> told += result },
    ) = RegionalBasemapPackCoordinator(url, managedRoot, scope, probe, RegionalPackTransport(hop), ledger = ledger, onMapInstalled = onMapInstalled)

    /** With a manifest of [records] loaded, in place of any before, and nothing asked for since. */
    private fun RegionalBasemapPackCoordinator.offering(vararg records: String): RegionalBasemapPackCoordinator {
        if (offered == null) serve("maps.example/manifest.json") { it.give(offered!!) }
        offered = manifestOf(*records).toByteArray()
        assertTrue(runBlocking { loadManifest() } is RegionalBasemapManifestResult.Loaded)
        asked.clear()
        return this
    }

    /** Kansai's main folder, served. */
    private val mainRecord: String by lazy {
        serve("cdn.example/kansai", basemapBytes)
        serve("cdn.example/kansai_terrain", terrainBytes)
        record(main, remote("cdn.example/kansai", basemapBytes), remote("cdn.example/kansai_terrain", terrainBytes))
    }
    private val hyogoRecord: String by lazy { serve("cdn.example/hyogo", hyogoBytes); record(hyogo, remote("cdn.example/hyogo", hyogoBytes)) }
    private val kyotoRecord: String by lazy { serve("cdn.example/kyoto", kyotoBytes); record(kyoto, remote("cdn.example/kyoto", kyotoBytes)) }

    private fun RegionalBasemapDownloadState.isOver() = when (this) {
        is RegionalBasemapDownloadState.Installed, is RegionalBasemapDownloadState.PartiallyInstalled,
        is RegionalBasemapDownloadState.Failed, RegionalBasemapDownloadState.Cancelled,
        -> true
        else -> false
    }

    private fun RegionalBasemapPackCoordinator.await(
        map: RegionalBasemapMap = kansai,
        wanted: (RegionalBasemapDownloadState) -> Boolean = { it.isOver() },
    ): RegionalBasemapDownloadState = runBlocking { withTimeout(20_000) { state(map).first(wanted) } }

    /** Until some of [map]'s bytes are here. */
    private fun RegionalBasemapPackCoordinator.awaitBytes(map: RegionalBasemapMap = kansai) =
        await(map) { it is RegionalBasemapDownloadState.Downloading && it.bytesDownloaded >= HELD_AFTER } as RegionalBasemapDownloadState.Downloading

    private fun RegionalBasemapPackCoordinator.installAndAwait(
        parts: List<BasemapPackFolder> = listOf(main, hyogo, kyoto),
        map: RegionalBasemapMap = kansai,
    ): RegionalBasemapDownloadState {
        assertTrue(startInstall(map, parts))
        return await(map)
    }

    /** Every state of Kansai's from now on, told on the thread that sets it, so that none is passed over. */
    private fun RegionalBasemapPackCoordinator.states(): List<RegionalBasemapDownloadState> {
        val seen = CopyOnWriteArrayList<RegionalBasemapDownloadState>()
        scope.launch(Dispatchers.Unconfined) { state(kansai).collect { seen += it } }
        return seen
    }

    /** What [isSo] comes to say within a moment: a state is there to be read before all who follow it are told. */
    private fun eventually(isSo: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20)
        while (!isSo() && System.nanoTime() < deadline) Thread.sleep(1)
        assertTrue(isSo())
    }

    @Test
    fun aManifestThatCannotBeRead_leavesTheOneLoadedBefore() {
        redirect("maps.example/manifest.json", "https://cdn.example/m1")
        val good = manifestOf(mainRecord, hyogoRecord)
        var answer: (HttpExchange) -> Unit = { it.sendResponseHeaders(404, -1) }
        serve("cdn.example/m1") { answer(it) }
        val coordinator = coordinator()
        fun load() = runBlocking { coordinator.loadManifest() }
        fun failed(problem: RegionalBasemapInstallProblem, status: Int? = null) = RegionalBasemapManifestResult.Failed(problem, status)

        assertEquals(failed(RegionalBasemapInstallProblem.HTTP_STATUS, 404), load())
        assertNull(coordinator.manifest.value)

        // Through a redirect, as large as one may be.
        val limit = 1 shl 20
        answer = { it.give(good.padEnd(limit).toByteArray()) }
        val loaded = (load() as RegionalBasemapManifestResult.Loaded).manifest
        assertEquals(listOf("https://maps.example/manifest.json", "https://cdn.example/m1"), asked.takeLast(2))
        assertEquals(RegionalBasemapManifest.parse(good), loaded)
        assertEquals(listOf(main, hyogo), loaded.entries.map { it.folder })
        assertEquals(loaded, coordinator.manifest.value)

        val tooLong = good.padEnd(limit + 1).toByteArray()
        for ((expected, bad) in listOf<Pair<RegionalBasemapManifestResult, (HttpExchange) -> Unit>>(
            failed(RegionalBasemapInstallProblem.HTTP_STATUS, 503) to { it.sendResponseHeaders(503, -1) },
            failed(RegionalBasemapInstallProblem.BAD_MANIFEST) to { it.give("<html>sign in</html>".toByteArray()) },
            failed(RegionalBasemapInstallProblem.BAD_MANIFEST) to { it.give(good.replace("\"version\":1", "\"version\":2").toByteArray()) },
            failed(RegionalBasemapInstallProblem.TOO_LARGE) to { it.give(tooLong) },
            failed(RegionalBasemapInstallProblem.TOO_LARGE) to { it.sendResponseHeaders(200, 0); it.responseBody.write(tooLong) },
            failed(RegionalBasemapInstallProblem.REDIRECT_NOT_ALLOWED, 302) to {
                it.responseHeaders.add("Location", "http://cdn.example/m2")
                it.sendResponseHeaders(302, -1)
            },
            failed(RegionalBasemapInstallProblem.REDIRECT_LOOP, 302) to {
                it.responseHeaders.add("Location", "https://maps.example/manifest.json")
                it.sendResponseHeaders(302, -1)
            },
        )) {
            answer = bad
            assertEquals(expected, load())
            assertEquals(loaded, coordinator.manifest.value)
        }
        // And a newer one takes its place.
        answer = { it.give(manifestOf().toByteArray()) }
        assertEquals(RegionalBasemapManifestResult.Loaded(RegionalBasemapManifest(emptyList())), load())
        assertEquals(RegionalBasemapManifest(emptyList()), coordinator.manifest.value)

        asked.clear()
        val plain = runBlocking { coordinator(url = "http://maps.example/manifest.json").loadManifest() }
        assertEquals(failed(RegionalBasemapInstallProblem.URL_NOT_ALLOWED), plain)
        assertEquals(emptyList<String>(), asked)
    }

    // MARK: A whole run

    @Test
    fun aMapAndItsPrefectures_everyStateInItsOrder() {
        val calls = CopyOnWriteArrayList<String>()
        lateinit var coordinator: RegionalBasemapPackCoordinator
        coordinator = coordinator(onMapInstalled = { map, result ->
            // Already so when it is told: the files, the state, and that it may be begun again.
            val status = RegionalBasemapStorage.inspect(map, managedRoot).status
            calls += "$map $status ${coordinator.state(map).value.isOver()} ${coordinator.cancel(map)} ${result.isComplete}"
        })
        // The main base map by two redirects.
        mainRecord
        redirect("maps.example/k", "https://files.example/k")
        redirect("files.example/k", "https://cdn.example/kansai", 307)
        val redirected = record(main, remote("maps.example/k", basemapBytes), remote("cdn.example/kansai_terrain", terrainBytes))
        coordinator.offering(kyotoRecord, hyogoRecord, redirected)

        val seen = coordinator.states()
        // Asked for in neither the map's order nor the manifest's.
        val installed = RegionalBasemapDownloadState.Installed(listOf(main, hyogo, kyoto), mainBytes + hyogoBytes.size + kyotoBytes.size)
        assertEquals(installed, coordinator.installAndAwait(listOf(kyoto, main, hyogo)))
        eventually { seen.last() == installed && calls.isNotEmpty() }
        assertEquals(
            listOf("https://maps.example/k", "https://files.example/k", "https://cdn.example/kansai") +
                listOf("kansai_terrain", "hyogo", "kyoto").map { "https://cdn.example/$it" },
            asked,
        )
        assertEquals(listOf("KANSAI INSTALLED true false true"), calls)

        assertEquals(listOf(RegionalBasemapDownloadState.Idle, RegionalBasemapDownloadState.CheckingSpace), seen.take(2))
        var rest = seen.drop(2)
        for ((index, item) in listOf(main to mainBytes, hyogo to hyogoBytes.size.toLong(), kyoto to kyotoBytes.size.toLong()).withIndex()) {
            val (folder, bytes) = item
            val downloading = rest.takeWhile { it is RegionalBasemapDownloadState.Downloading }.map { it as RegionalBasemapDownloadState.Downloading }
            assertTrue("$downloading", downloading.all { it == RegionalBasemapDownloadState.Downloading(folder, index, 3, it.bytesDownloaded, bytes) })
            assertEquals(0L, downloading.first().bytesDownloaded)
            assertEquals(bytes, downloading.last().bytesDownloaded)
            assertTrue(downloading.zipWithNext().all { (a, b) -> a.bytesDownloaded < b.bytesDownloaded })
            rest = rest.drop(downloading.size)
            assertEquals(RegionalBasemapDownloadState.Verifying(folder), rest.first())
            rest = rest.drop(1)
        }
        assertEquals(listOf<RegionalBasemapDownloadState>(installed), rest)

        assertEquals(
            listOf("kansai-hyogo/basemap.pmtiles", "kansai-kyoto/basemap.pmtiles", "kansai/basemap.pmtiles", "kansai/terrain.pmtiles"),
            filesThere(),
        )
        assertEquals(2, RegionalBasemapPackLocator.resolve("jp-kansai", managedRoot).partUrls.size)
        assertEquals(RegionalBasemapDownloadState.Idle, coordinator.state(hongKong).value)
    }

    @Test
    fun aPartThatFails_isTriedAgainAlone() {
        var isUp = false
        serve("cdn.example/flaky") { if (isUp) it.give(hyogoBytes) else it.sendResponseHeaders(503, -1) }
        val coordinator = coordinator().offering(mainRecord, record(hyogo, remote("cdn.example/flaky", hyogoBytes)), kyotoRecord)
        val hyogoFailed = RegionalBasemapFolderResult.Failed(hyogo, RegionalBasemapInstallProblem.HTTP_STATUS, 503)
        val seen = coordinator.states()

        // By default the main folder and every prefecture: those not offered fail too.
        assertTrue(coordinator.startInstall(kansai))
        val all = coordinator.await() as RegionalBasemapDownloadState.PartiallyInstalled
        assertEquals(listOf(main, kyoto), all.installedFolders)
        assertEquals(kansai.parts - kyoto, all.toRetry)
        assertEquals(hyogoFailed, all.failedFolders.first())
        assertEquals(RegionalBasemapInstallProblem.NOT_IN_MANIFEST, all.failedFolders.last().problem)
        // The one that failed is over with, too.
        assertTrue(seen.contains(RegionalBasemapDownloadState.Verifying(kyoto)))
        assertTrue(seen.filterIsInstance<RegionalBasemapDownloadState.Downloading>().filter { it.folder == kyoto }.all { it.completedFolders == 2 && it.totalFolders == 6 })

        // Alone, and still down: nothing new, and the map stands.
        asked.clear()
        val again = coordinator.installAndAwait(listOf(hyogo))
        assertEquals(RegionalBasemapDownloadState.PartiallyInstalled(emptyList(), listOf(hyogoFailed)), again)
        isUp = true
        val retried = coordinator.installAndAwait((again as RegionalBasemapDownloadState.PartiallyInstalled).toRetry)
        assertEquals(RegionalBasemapDownloadState.Installed(listOf(hyogo), hyogoBytes.size.toLong()), retried)
        // The main folder and Kyoto are not fetched again.
        assertEquals(listOf("https://cdn.example/flaky", "https://cdn.example/flaky"), asked)
        assertEquals(2, RegionalBasemapPackLocator.resolve("kansai", managedRoot).partUrls.size)

        // Told of the first and the last; the one between changed nothing on the disk.
        eventually { told.size == 2 }
        assertEquals(listOf(listOf(main, kyoto), listOf(hyogo)), told.map { result -> result.installed.map { it.folder } })
        assertTrue(told.all { it.isMainInstalled })
    }

    @Test
    fun withoutTheMainFolder_aPartBringsIt_andNoneIsTriedWhenItFails() {
        val coordinator = coordinator().offering(mainRecord, hyogoRecord)
        // Not named, and not on the disk; a damaged one is none.
        basemapOf(main).apply { parentFile!!.mkdirs() }.writeText("damaged")
        val both = coordinator.installAndAwait(listOf(hyogo)) as RegionalBasemapDownloadState.Installed
        assertEquals(listOf(main, hyogo), both.installedFolders)
        // Named, it is fetched anew.
        assertEquals(RegionalBasemapDownloadState.Installed(listOf(main), mainBytes), coordinator.installAndAwait(listOf(main)))
        assertEquals(listOf("kansai", "kansai_terrain", "hyogo", "kansai", "kansai_terrain").map { "https://cdn.example/$it" }, asked)

        managedRoot.deleteRecursively()
        serve("cdn.example/page", "<html>".toByteArray())
        coordinator.offering(record(main, remote("cdn.example/page", "<html>".toByteArray())), hyogoRecord)
        val bad = RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.BAD_ARCHIVE, headerProblem = PmtilesHeaderProblem.TOO_SHORT)
        assertEquals(bad, coordinator.installAndAwait())
        assertEquals(listOf("https://cdn.example/page"), asked)
        assertEquals(emptyList<String>(), filesThere())
    }

    @Test
    fun whatIsNotOffered_isRefused_andAsksNoHost() {
        // Too little room is not what is wrong.
        space.available = 0L
        val coordinator = coordinator()
        val notOffered = RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NOT_IN_MANIFEST)
        assertEquals(notOffered, coordinator.installAndAwait())
        coordinator.offering(hyogoRecord)
        assertEquals(notOffered, coordinator.installAndAwait())
        assertTrue(coordinator.startInstall(RegionalBasemapMap.TAIWAN))
        assertEquals(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.BUNDLED_IN_APK), coordinator.await(RegionalBasemapMap.TAIWAN))
        assertFalse(managedRoot.exists())

        // Another map's prefecture, though it is offered.
        installOld()
        val saga = BasemapPackFolder("fukuoka-saga")
        coordinator.offering(record(saga, remote("cdn.example/saga", hyogoBytes)))
        assertEquals(
            listOf(nara to RegionalBasemapInstallProblem.NOT_IN_MANIFEST, saga to RegionalBasemapInstallProblem.UNKNOWN_FOLDER),
            (coordinator.installAndAwait(listOf(saga, nara)) as RegionalBasemapDownloadState.PartiallyInstalled).failedFolders.map { it.folder to it.problem },
        )
        assertOldIsWhole("not offered")
        assertEquals(emptyList<String>(), asked)
        assertEquals(emptyList<RegionalBasemapMapResult>(), told)
    }

    // MARK: Room

    private val headroom = 64L shl 20

    @Test
    fun withoutRoomForEveryFolder_itIsNotBegun_andNothingIsTouched() {
        val coordinator = coordinator().offering(mainRecord, hyogoRecord, kyotoRecord)
        val required = headroom + mainBytes + hyogoBytes.size + kyotoBytes.size
        for (available in listOf(0L, headroom + mainBytes, required - 1)) {
            space.available = available
            val short = RegionalBasemapDownloadState.Failed(
                RegionalBasemapInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = available,
            )
            assertEquals(short, coordinator.installAndAwait())
            // Not even the folder is made.
            assertFalse(managedRoot.exists())
            installOld()
            // A cut-short download is not taken away either.
            val part = file(main, "basemap.pmtiles.part").apply { writeBytes(ByteArray(9)) }
            assertEquals(short, coordinator.installAndAwait())
            assertEquals(9L, part.length())
            assertTrue(part.delete())
            assertOldIsWhole("$available")
            managedRoot.deleteRecursively()
        }
        assertEquals(emptyList<String>(), asked)
        // With just enough, it is; and then a part alone needs only its own.
        space.available = required
        assertTrue(coordinator.installAndAwait() is RegionalBasemapDownloadState.Installed)
        space.available = headroom + hyogoBytes.size
        assertTrue(coordinator.installAndAwait(listOf(hyogo)) is RegionalBasemapDownloadState.Installed)
        space.available -= 1
        assertEquals(headroom + hyogoBytes.size, (coordinator.installAndAwait(listOf(hyogo)) as RegionalBasemapDownloadState.Failed).requiredBytes)
    }

    @Test
    fun whenTheDeviceDoesNotSay_itIsTried() {
        space.available = -1L
        assertTrue(coordinator().offering(mainRecord).installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Installed)
        val broken = object : StorageSpaceProbe {
            override fun availableBytes(): Long = error("no answer")
            override fun totalBytes(): Long = error("no answer")
        }
        assertTrue(coordinator(probe = broken).offering(mainRecord).installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Installed)
        // A disk that is full after all is told by the installer.
        managedRoot.deleteRecursively()
        managedRoot.parentFile!!.mkdirs()
        managedRoot.writeText("in the way")
        assertEquals(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.STORAGE), coordinator(probe = broken).offering(mainRecord).installAndAwait(listOf(main)))
    }

    @Test
    fun aSizeNotTold_countsAsTheLargestThereMayBe_andOnePastItIsTooLarge() {
        mainRecord
        val limit = RegionalBasemapPackInstaller.MAX_FILE_BYTES
        val untold = record(main, remote("cdn.example/kansai", basemapBytes, byteCount = null), remote("cdn.example/kansai_terrain", terrainBytes))
        val coordinator = coordinator().offering(untold)
        space.available = headroom + limit + terrainBytes.size - 1
        val short = coordinator.installAndAwait(listOf(main)) as RegionalBasemapDownloadState.Failed
        assertEquals(headroom + limit + terrainBytes.size, short.requiredBytes)
        space.available += 1
        val seen = coordinator.states()
        assertTrue(coordinator.installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Installed)
        // Not known until the host tells it.
        val totals = seen.filterIsInstance<RegionalBasemapDownloadState.Downloading>().map { it.totalBytes }
        assertEquals(-1L, totals.first())
        assertTrue(totals.drop(1).all { it == mainBytes })

        space.available = 1L shl 40
        for (size in listOf(limit + 1, Long.MAX_VALUE)) {
            coordinator.offering(record(main, remote("cdn.example/kansai", basemapBytes, size), remote("cdn.example/kansai_terrain", terrainBytes)))
            assertEquals(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.TOO_LARGE), coordinator.installAndAwait(listOf(main)))
        }
        assertEquals(emptyList<String>(), asked)
    }

    @Test
    fun onceTheHostTellsASize_onlyThatIsKeptFree() {
        val (waiting, hold) = serveHeld("cdn.example/slow", basemapBytes)
        val coordinator = coordinator()
            .offering(record(main, remote("cdn.example/slow", basemapBytes, byteCount = null)), record(hongKong.main!!, remote("cdn.example/hk", hyogoBytes)))
        assertTrue(coordinator.startInstall(kansai, listOf(main)))
        waiting.reached()
        val written = coordinator.awaitBytes().bytesDownloaded
        space.available = 0L
        assertEquals(
            headroom + hyogoBytes.size + basemapBytes.size - written,
            (coordinator.installAndAwait(emptyList(), hongKong) as RegionalBasemapDownloadState.Failed).requiredBytes,
        )
        hold.countDown()
        assertTrue(coordinator.await() is RegionalBasemapDownloadState.Installed)
    }

    // MARK: Room beside the 3D packs

    private val packBytes = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 9_000, 60)))

    /** The 3D packs' own coordinator, offering Kansai's from [at]. */
    private fun packs(at: String, ledger: PackSpaceReservationLedger, probe: StorageSpaceProbe = space): RegionalM3daPackCoordinator {
        serve("packs.example/$at.json") {
            it.give("""{"version":1,"packs":[{"regionKey":"kansai","url":"https://cdn.example/$at","sha256":"${sha256(packBytes)}","byteCount":${packBytes.size}}]}""".toByteArray())
        }
        val packRoot = RegionalM3daPackLocator.packRoot(tempDir.root)
        val packs = RegionalM3daPackCoordinator("https://packs.example/$at.json", packRoot, scope, probe, RegionalPackTransport(hop), ledger = ledger)
        assertTrue(runBlocking { packs.loadManifest() } is RegionalManifestResult.Loaded)
        return packs
    }

    private fun RegionalM3daPackCoordinator.awaitPack(wanted: (RegionalPackState) -> Boolean): RegionalPackState =
        runBlocking { withTimeout(20_000) { state(RegionalM3daPack.KANSAI).first(wanted) } }

    @Test
    fun aBaseMap_leavesRoomForA3dPackUnderWay_toTheByte() {
        val (waiting, hold) = serveHeld("cdn.example/pack", packBytes)
        val ledger = PackSpaceReservationLedger()
        val packs = packs("pack", ledger)
        val coordinator = coordinator(ledger = ledger).offering(mainRecord, hyogoRecord)
        assertTrue(packs.startInstall(RegionalM3daPack.KANSAI))
        waiting.reached()
        val written = (packs.awaitPack { it is RegionalPackState.Downloading && it.downloadedBytes >= HELD_AFTER } as RegionalPackState.Downloading).downloadedBytes
        assertTrue(written < packBytes.size)

        val alone = headroom + mainBytes + hyogoBytes.size
        val required = alone + packBytes.size - written
        space.available = required - 1
        assertEquals(
            RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = required - 1),
            coordinator.installAndAwait(listOf(main, hyogo)),
        )
        assertFalse(managedRoot.exists())
        // With a ledger of its own it would not know.
        assertTrue(coordinator().offering(mainRecord, hyogoRecord).installAndAwait(listOf(main, hyogo)) is RegionalBasemapDownloadState.Installed)
        // One byte more, and there is room for both.
        space.available = required
        assertTrue(coordinator.installAndAwait(listOf(main, hyogo)) is RegionalBasemapDownloadState.Installed)
        assertTrue(packs.state(RegionalM3daPack.KANSAI).value is RegionalPackState.Downloading)

        // Once the pack is there, its bytes are asked for no more.
        hold.countDown()
        assertTrue(packs.awaitPack { it is RegionalPackState.Installed || it is RegionalPackState.Failed } is RegionalPackState.Installed)
        space.available = alone
        assertTrue(coordinator.installAndAwait(listOf(main, hyogo)) is RegionalBasemapDownloadState.Installed)
    }

    @Test
    fun a3dPackCancelledHalfway_keepsNoRoomFromABaseMap() {
        val (waiting, hold) = serveHeld("cdn.example/pack", packBytes)
        val ledger = PackSpaceReservationLedger()
        val packs = packs("pack", ledger)
        val coordinator = coordinator(ledger = ledger).offering(mainRecord)
        assertTrue(packs.startInstall(RegionalM3daPack.KANSAI))
        waiting.reached()
        packs.awaitPack { it is RegionalPackState.Downloading && it.downloadedBytes >= HELD_AFTER }
        space.available = headroom + mainBytes
        assertTrue(coordinator.installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Failed)
        assertTrue(packs.cancel(RegionalM3daPack.KANSAI))
        hold.countDown()
        // The room is back as soon as the state says it is over.
        packs.awaitPack { it == RegionalPackState.Cancelled }
        assertTrue(coordinator.installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Installed)
    }

    @Test
    fun a3dPack_leavesRoomForEveryFolderStillToCome_andForNoneOnceTheMapIsCancelled() {
        serve("cdn.example/pack", packBytes)
        mainRecord
        val (waiting, hold) = serveHeld("cdn.example/slow", hyogoBytes)
        val ledger = PackSpaceReservationLedger()
        val packs = packs("pack", ledger)
        val coordinator = coordinator(ledger = ledger).offering(mainRecord, record(hyogo, remote("cdn.example/slow", hyogoBytes)), kyotoRecord)
        assertTrue(coordinator.startInstall(kansai, listOf(main, hyogo, kyoto)))
        waiting.reached()
        val written = (coordinator.await { it is RegionalBasemapDownloadState.Downloading && it.folder == hyogo && it.bytesDownloaded >= HELD_AFTER }
            as RegionalBasemapDownloadState.Downloading).bytesDownloaded

        // The main folder is written; the rest of Hyogo and the whole of Kyoto are not.
        val required = headroom + packBytes.size + hyogoBytes.size - written + kyotoBytes.size
        space.available = required - 1
        assertTrue(packs.startInstall(RegionalM3daPack.KANSAI))
        assertEquals(
            RegionalPackState.Failed(RegionalPackInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = required - 1),
            packs.awaitPack { it is RegionalPackState.Installed || it is RegionalPackState.Failed },
        )

        assertTrue(coordinator.cancel(kansai))
        hold.countDown()
        assertEquals(RegionalBasemapDownloadState.Cancelled, coordinator.await())
        space.available = headroom + packBytes.size
        assertTrue(packs.startInstall(RegionalM3daPack.KANSAI))
        assertTrue(packs.awaitPack { it is RegionalPackState.Installed || it is RegionalPackState.Failed } is RegionalPackState.Installed)
    }

    @Test
    fun aSlowLookAtTheDisk_holdsUpNoOtherDownloadsEnd() {
        val asking = CountDownLatch(1)
        val release = CountDownLatch(1).also { holds += it }
        val slowProbe = object : StorageSpaceProbe {
            override fun availableBytes(): Long = (1L shl 40).also { asking.countDown(); release.await(20, TimeUnit.SECONDS) }
            override fun totalBytes(): Long = 1L shl 40
        }
        serve("cdn.example/pack", packBytes)
        val (waiting, hold) = serveHeld("cdn.example/slow", hyogoBytes)
        val ledger = PackSpaceReservationLedger()
        val packs = packs("pack", ledger, slowProbe)
        installOld()
        val coordinator = coordinator(ledger = ledger).offering(record(hyogo, remote("cdn.example/slow", hyogoBytes)))
        assertTrue(coordinator.startInstall(kansai, listOf(hyogo)))
        waiting.reached()
        assertTrue(packs.startInstall(RegionalM3daPack.KANSAI))
        asking.reached()
        hold.countDown()
        assertTrue(coordinator.await() is RegionalBasemapDownloadState.Installed)
        assertEquals(RegionalPackState.CheckingSpace, packs.state(RegionalM3daPack.KANSAI).value)
    }

    @Test
    fun theSameRoom_isNeverGivenTwice() {
        val ledger = PackSpaceReservationLedger()
        // Room for three of the eight, who would all have looked by the time one is answered.
        val probe = object : StorageSpaceProbe {
            override fun availableBytes(): Long = 1_300L.also { Thread.sleep(20) }
            override fun totalBytes(): Long = 1L shl 40
        }
        val barrier = CyclicBarrier(8)
        val shares = List(8) { ledger.Share() }
        val shortages = shares.map { share -> serverThreads.submit<PackSpaceShortage?> { barrier.await(); share.setAside(100, 1_000, probe) } }
            .map { it.get(20, TimeUnit.SECONDS) }
        assertEquals(List(5) { PackSpaceShortage(1_400, 1_300) }, shortages.filterNotNull())
        val waiting = shares[shortages.indexOfFirst { it != null }]
        assertEquals(PackSpaceShortage(1_400, 1_300), waiting.setAside(100, 1_000, probe))
        // One ends, however it ended, and its room is another's.
        shares[shortages.indexOf(null)].release()
        assertNull(waiting.setAside(100, 1_000, probe))
    }

    // MARK: Once at a time, and cancelled

    @Test
    fun startedAgainWhileUnderWay_isPassedOver() {
        val (waiting, hold) = serveHeld("cdn.example/slow", hyogoBytes)
        installOld()
        val coordinator = coordinator().offering(record(hyogo, remote("cdn.example/slow", hyogoBytes)), mainRecord)
        val seen = coordinator.states()
        // Eight at once, and one gets it.
        val barrier = CyclicBarrier(8)
        val begun = (1..8).map { serverThreads.submit<Boolean> { barrier.await(); coordinator.startInstall(kansai, listOf(hyogo)) } }.map { it.get(20, TimeUnit.SECONDS) }
        assertEquals(1, begun.count { it })
        waiting.reached()
        val before = coordinator.awaitBytes()
        // Not for other folders of the map either.
        assertFalse(coordinator.startInstall(kansai))
        assertEquals(before, coordinator.state(kansai).value)
        hold.countDown()
        assertTrue(coordinator.await() is RegionalBasemapDownloadState.Installed)
        assertEquals(listOf("https://cdn.example/slow"), asked)
        assertEquals(1, seen.count { it == RegionalBasemapDownloadState.CheckingSpace })
        // Once it is over it may be begun anew.
        assertTrue(coordinator.installAndAwait(listOf(hyogo)) is RegionalBasemapDownloadState.Installed)
        assertEquals(2, asked.size)
    }

    @Test
    fun oneMapIsCancelled_andTheOtherGoesOn() {
        installOld()
        val (kansaiWaiting, kansaiHold) = serveHeld("cdn.example/slow1", basemapBytes)
        val (hongKongWaiting, hongKongHold) = serveHeld("cdn.example/slow2", basemapBytes)
        val hongKongMain = checkNotNull(hongKong.main)
        val coordinator = coordinator()
            .offering(record(main, remote("cdn.example/slow1", basemapBytes)), record(hongKongMain, remote("cdn.example/slow2", basemapBytes)))
        assertFalse(coordinator.cancel(kansai))
        assertTrue(coordinator.startInstall(kansai, listOf(main)))
        assertTrue(coordinator.startInstall(hongKong))
        kansaiWaiting.reached()
        hongKongWaiting.reached()
        coordinator.awaitBytes(kansai)
        coordinator.awaitBytes(hongKong)

        assertTrue(coordinator.cancel(kansai))
        kansaiHold.countDown()
        assertEquals(RegionalBasemapDownloadState.Cancelled, coordinator.await(kansai))
        // Its .part is gone, its older map whole, and the other's download where it was.
        assertEquals(listOf("hongkong/basemap.pmtiles.part", "kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
        assertArrayEquals(oldBasemap, basemapOf(main).readBytes())
        assertTrue(coordinator.state(hongKong).value is RegionalBasemapDownloadState.Downloading)
        assertFalse(coordinator.cancel(kansai))

        hongKongHold.countDown()
        assertTrue(coordinator.await(hongKong) is RegionalBasemapDownloadState.Installed)
        assertArrayEquals(basemapBytes, basemapOf(hongKongMain).readBytes())
        // And the one cancelled may be begun again.
        assertTrue(coordinator.installAndAwait(listOf(main)) is RegionalBasemapDownloadState.Installed)
        assertArrayEquals(basemapBytes, basemapOf(main).readBytes())
        eventually { told.size == 2 }
        assertEquals(listOf(hongKong, kansai), told.map { it.map })
    }

    @Test
    fun cancelledAtAnyMoment_nothingIsLeftHalf_andTheFoldersInPlaceStay() {
        val coordinator = coordinator().offering(mainRecord, hyogoRecord, kyotoRecord)
        val old = listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles")
        fun downloading(folder: BasemapPackFolder, wanted: (Long) -> Boolean): (RegionalBasemapDownloadState) -> Boolean =
            { it is RegionalBasemapDownloadState.Downloading && it.folder == folder && wanted(it.bytesDownloaded) }
        val moments = listOf<Pair<Int, (RegionalBasemapDownloadState) -> Boolean>>(
            0 to { it == RegionalBasemapDownloadState.CheckingSpace },
            0 to downloading(main) { it == 0L },
            0 to downloading(main) { it > 0L },
            0 to { it == RegionalBasemapDownloadState.Verifying(main) },
            // Kansai's own is in its place by now.
            1 to downloading(hyogo) { it == 0L },
            1 to { it == RegionalBasemapDownloadState.Verifying(hyogo) },
            2 to downloading(kyoto) { it > 0L },
        )
        for ((index, item) in moments.withIndex()) {
            val (placed, moment) = item
            managedRoot.deleteRecursively()
            installOld()
            told.clear()
            val watching = CoroutineScope(SupervisorJob())
            watching.launch(Dispatchers.Unconfined) { coordinator.state(kansai).collect { if (moment(it)) coordinator.cancel(kansai) } }
            assertEquals("$index", RegionalBasemapDownloadState.Cancelled, coordinator.installAndAwait())
            watching.cancel()
            if (placed == 0) {
                assertOldIsWhole("$index")
            } else {
                assertEquals("$index", (if (placed == 2) listOf("kansai-hyogo/basemap.pmtiles") else emptyList()) + old, filesThere())
                assertArrayEquals("$index", basemapBytes, basemapOf(main).readBytes())
                // What was put in place is told of all the same: the map on the screen has to be read anew.
                eventually { told.size == 1 }
                assertEquals("$index", listOf(main, hyogo).take(placed), told.single().installed.map { it.folder })
                assertEquals("$index", kyoto, told.single().toRetry.last())
            }
        }
        assertTrue(coordinator.installAndAwait() is RegionalBasemapDownloadState.Installed)
    }

    @Test
    fun aFailureAfterACancel_isACancel() {
        val asking = CountDownLatch(1)
        val hold = CountDownLatch(1).also { holds += it }
        val slowProbe = object : StorageSpaceProbe {
            override fun availableBytes(): Long = 0L.also { asking.countDown(); hold.await(20, TimeUnit.SECONDS) }
            override fun totalBytes(): Long = 0L
        }
        val coordinator = coordinator(probe = slowProbe).offering(mainRecord)
        assertTrue(coordinator.startInstall(kansai))
        asking.reached()
        assertTrue(coordinator.cancel(kansai))
        // Still under way until it has let go.
        assertFalse(coordinator.startInstall(kansai))
        hold.countDown()
        assertEquals(RegionalBasemapDownloadState.Cancelled, coordinator.await())
        assertFalse(managedRoot.exists())
    }

    @Test
    fun whenTheScopeIsOver_noDownloadIsLeftUnderWay() {
        val (waiting, hold) = serveHeld("cdn.example/slow", basemapBytes)
        val own = CoroutineScope(SupervisorJob())
        val coordinator = coordinator(scope = own).offering(record(main, remote("cdn.example/slow", basemapBytes)))
        assertTrue(coordinator.startInstall(kansai))
        waiting.reached()
        own.cancel()
        hold.countDown()
        assertEquals(RegionalBasemapDownloadState.Cancelled, coordinator.await())
        assertEquals(emptyList<String>(), filesThere())
        // One begun after it never runs, and does not stand as if it did.
        assertTrue(coordinator.startInstall(kansai))
        assertEquals(RegionalBasemapDownloadState.Cancelled, coordinator.state(kansai).value)
        assertFalse(coordinator.cancel(kansai))
    }

    /** Held by their source: no Android, no library but coroutines, no way past `https`, one download loop, and redirects followed as the app makes them. */
    @Test
    fun theyArePlainKotlin_andShareOneTransport() {
        for (name in listOf("RegionalBasemapPackCoordinator.kt", "PackSpaceReservationLedger.kt", "RegionalBasemapPackInstaller.kt")) {
            val source = StringsAndWiringTestSources.source(name)
            assertFalse(name, Regex("""^import (android|okhttp|com\.|java\.net)""", RegexOption.MULTILINE).containsMatchIn(source))
            assertFalse(name, source.contains("http://"))
        }
        for (name in listOf("RegionalBasemapPackInstaller.kt", "RegionalBasemapPackCoordinator.kt")) {
            assertTrue(name, StringsAndWiringTestSources.source(name).contains("transport: PackHttpTransport = RegionalPackTransport(),"))
        }
    }

    // MARK: Decision 2609: room for a map that Play brings

    private fun RegionalBasemapPackCoordinator.awaitEnd(map: RegionalBasemapMap): RegionalBasemapDownloadState {
        assertTrue(startInstall(map))
        return runBlocking { withTimeout(20_000) { state(map).first { it is RegionalBasemapDownloadState.Failed } } }
    }

    @Test
    fun withoutRoomForPlaysPack_playIsNotAsked() {
        for (regional in PlayRegionalAssetPack.entries) {
            val play = FakePlayDelivery()
            val coordinator = RegionalBasemapPackCoordinator(managedRoot = managedRoot, scope = scope, space = space, playAssetDelivery = play)
            val required = estimatedRegionBytes(regional) * 2 + (256L shl 20)
            space.available = required - 1
            assertEquals(
                RegionalBasemapDownloadState.Failed(
                    RegionalBasemapInstallProblem.INSUFFICIENT_SPACE, requiredBytes = required, availableBytes = required - 1,
                ),
                coordinator.awaitEnd(regional.basemapMap),
            )
            assertEquals(emptyList<PlayRegionalAssetPack>(), play.fetched)
            play.onFetch = PlayAssetPackStatus.Failed(PlayAssetPackError.NETWORK_UNAVAILABLE)
            for (available in listOf(required, -1L)) {
                space.available = available
                assertEquals(RegionalBasemapDownloadState.Failed(RegionalBasemapInstallProblem.NETWORK), coordinator.awaitEnd(regional.basemapMap))
            }
            assertEquals(listOf(regional, regional), play.fetched)
        }
    }

    @Test
    fun whenPlayHasNoRoom_thatIsWhatIsSaid_whateverIsKnown() {
        val play = FakePlayDelivery()
        val coordinator = RegionalBasemapPackCoordinator(managedRoot = managedRoot, scope = scope, space = space, playAssetDelivery = play)
        val plenty = 1L shl 33
        for ((available, told) in listOf(plenty to plenty, -1L to null)) {
            space.available = available
            for (total in listOf(null, 120L shl 20, 1L shl 34)) {
                play.onFetch = PlayAssetPackStatus.Failed(PlayAssetPackError.INSUFFICIENT_STORAGE, errorCode = -10, totalBytes = total)
                assertEquals(
                    RegionalBasemapDownloadState.Failed(
                        RegionalBasemapInstallProblem.INSUFFICIENT_SPACE,
                        requiredBytes = total ?: estimatedRegionBytes(PlayRegionalAssetPack.KANSAI),
                        availableBytes = told,
                    ),
                    coordinator.awaitEnd(RegionalBasemapMap.KANSAI),
                )
            }
        }
    }

    private companion object {
        /** How much [serveHeld] sends before it waits. */
        const val HELD_AFTER = 100
    }
}
