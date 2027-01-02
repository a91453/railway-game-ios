package io.github.a91453.railwaygame

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import javax.xml.parsers.DocumentBuilderFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2007: the storage tab's downloads, 2D and 3D, as one. As in
 * [RegionalM3daPackCoordinatorTest], the app's own transport is run against a
 * server on this machine and only the address it connects to is changed.
 */
class MapPackDownloadHubTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val sceneRoot: File by lazy { RegionalM3daPackLocator.packRoot(tempDir.root) }
    private val basemapRoot: File by lazy { RegionalBasemapPackLocator.packRoot(tempDir.root) }
    private val server = HttpServer.create(InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0)
    private val serverThreads = Executors.newCachedThreadPool()
    private val scope = CoroutineScope(SupervisorJob())

    /** Every address connected to, in order. */
    private val asked = CopyOnWriteArrayList<String>()

    /** What each host and path answers with. */
    private val answers = ConcurrentHashMap<String, (HttpExchange) -> Unit>()

    /** Lets every answer held back by a test go on, so none outlives it. */
    private val holds = CopyOnWriteArrayList<CountDownLatch>()

    @Before
    fun startServer() {
        server.executor = serverThreads
        server.createContext("/") { exchange ->
            try {
                val answer = answers[exchange.requestURI.path.removePrefix("/")]
                if (answer == null) exchange.sendResponseHeaders(404, -1) else answer(exchange)
            } catch (_: IOException) {
                // The app has left.
            } finally {
                exchange.close()
            }
        }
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
        PackListRequest.track(URL("http", "127.0.0.1", server.address.port, "/${url.host}${url.file}").openConnection())
    }

    private fun HttpExchange.give(bytes: ByteArray) {
        sendResponseHeaders(200, bytes.size.toLong())
        responseBody.write(bytes)
    }

    private fun serve(at: String, bytes: ByteArray) {
        answers[at] = { it.give(bytes) }
    }

    private fun answerWith(at: String, status: Int) {
        answers[at] = { it.sendResponseHeaders(status, -1) }
    }

    /** Sends the first [sent] bytes of [bytes], and the rest once the second latch is let go; the first tells it is waiting. */
    private fun serveHeld(at: String, bytes: ByteArray, sent: Int = HELD_AFTER): Pair<CountDownLatch, CountDownLatch> {
        val waiting = CountDownLatch(1)
        val hold = CountDownLatch(1).also { holds += it }
        answers[at] = {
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

    /** A PMTiles v3 header, then bytes told apart by [seed]. */
    private fun archive(seed: Int, size: Int): ByteArray = ByteArray(size) { (it * 31 + seed).toByte() }.also {
        "PMTiles".toByteArray(Charsets.US_ASCII).copyInto(it)
        it[7] = 3
    }

    private fun pack(name: String, vertexCount: Int = 9_000): ByteArray =
        M3daTestPacks.encode(listOf(M3daTestPacks.Mesh(name, vertexCount, 60)))

    private fun fields(at: String, bytes: ByteArray) = """"url":"https://$at","sha256":"${sha256(bytes)}","byteCount":${bytes.size}"""

    /** The 3D packs the host offers, each served at `cdn.example/<its key>`. */
    private fun offerScenes(vararg packs: Pair<RegionalM3daPack, ByteArray>) {
        for ((pack, bytes) in packs) serve("cdn.example/${pack.regionKey}", bytes)
        val entries = packs.joinToString(",") { (pack, bytes) ->
            """{"regionKey":"${pack.regionKey}",${fields("cdn.example/${pack.regionKey}", bytes)}}"""
        }
        serve("packs.example/scenes", """{"version":1,"packs":[$entries]}""".toByteArray())
    }

    /** The 2D folders the host offers, each served at `cdn.example/<its name>`. */
    private fun offerBasemaps(vararg folders: Pair<String, ByteArray>) {
        for ((folder, bytes) in folders) serve("cdn.example/$folder", bytes)
        val entries = folders.joinToString(",") { (folder, bytes) -> """{"directory":"$folder","basemap":{${fields("cdn.example/$folder", bytes)}}}""" }
        serve("packs.example/basemaps", """{"version":1,"folders":[$entries]}""".toByteArray())
    }

    /** The device's free space, as a test says. */
    private class FakeSpace(@Volatile var available: Long = 1L shl 40) : StorageSpaceProbe {
        override fun availableBytes(): Long = available
        override fun totalBytes(): Long = 1L shl 40
    }

    private val space = FakeSpace()

    private fun hub(
        sceneUrl: String? = SCENES,
        basemapUrl: String? = BASEMAPS,
        scope: CoroutineScope = this.scope,
    ) = MapPackDownloadHub(sceneRoot, basemapRoot, scope, sceneUrl, basemapUrl, space, RegionalPackTransport(hop))

    private fun MapPackDownloadHub.await(
        region: LaunchStorageRegion,
        layer: MapPackLayer,
        wanted: (RegionDownloadUiState) -> Boolean = { !it.isUnderWay },
    ): RegionDownloadUiState = runBlocking { withTimeout(20_000) { states.first { wanted(it.getValue(region)[layer]) }.getValue(region)[layer] } }

    private fun MapPackDownloadHub.startAndAwait(region: LaunchStorageRegion, layer: MapPackLayer): RegionDownloadUiState {
        assertTrue(start(region, layer))
        return await(region, layer)
    }

    /**
     * The states of [layer] of [region] from now on, in their order. A short one may be
     * passed over, as on the screen: what a test must see, it holds the host's answer for.
     */
    private fun MapPackDownloadHub.statesOf(region: LaunchStorageRegion, layer: MapPackLayer): List<RegionDownloadUiState> {
        val seen = CopyOnWriteArrayList<RegionDownloadUiState>()
        scope.launch(Dispatchers.Unconfined) {
            states.collect { all -> all.getValue(region)[layer].let { if (seen.lastOrNull() != it) seen += it } }
        }
        return seen
    }

    /** What [isSo] comes to say within a moment: a state is there to be read before all who follow it are told. */
    private fun eventually(isSo: () -> Boolean) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(20)
        while (!isSo() && System.nanoTime() < deadline) Thread.sleep(1)
        assertTrue(isSo())
    }

    /** The 3D map's, the 2D map's and the storage tab's tokens. */
    private fun MapPackDownloadHub.tokens() = Triple(scene3DReloadToken.value, basemapReloadToken.value, storageRefreshToken.value)

    private fun filesThere(root: File): List<String> =
        root.walkTopDown().filter { it.isFile }.map { it.relativeTo(root).invariantSeparatorsPath }.sorted().toList()

    private val taiwan = LaunchStorageRegion.TAIWAN
    private val hongKong = LaunchStorageRegion.HONG_KONG
    private val kansai = LaunchStorageRegion.KANSAI
    private val scene = MapPackLayer.SCENE
    private val basemap = MapPackLayer.BASEMAP
    private val headroom = RegionalM3daPackCoordinator.HEADROOM_BYTES

    private val hongKongPack = pack("bank-tower")
    private val hongKongMap = archive(1, size = 120_000)
    private val northPack = pack("longshan-temple", vertexCount = 4_000)
    private val southPack = pack("dragon-tiger", vertexCount = 5_000)
    private val kansaiFolders = listOf("kansai", "kansai-hyogo", "kansai-kyoto", "kansai-nara", "kansai-shiga", "kansai-wakayama")
    private val kansaiMaps = kansaiFolders.mapIndexed { index, folder -> folder to archive(10 + index, size = 2_000 + index) }.toTypedArray()

    // MARK: With no address

    @Test
    fun withNoAddress_nothingIsOffered_andNothingIsAsked() {
        for (hub in listOf(hub(null, null), hub("http://packs.example/scenes", "file:///basemaps"))) {
            assertFalse(hub.isDownloadEnabled)
            assertTrue(hub.offeredLayers().values.all { it.isEmpty() })
            for (region in LaunchStorageRegion.entries) for (layer in MapPackLayer.entries) {
                assertFalse(hub.start(region, layer))
                assertFalse(hub.cancel(region, layer))
                assertEquals(RegionDownloadUiState.Idle, hub.state(region, layer))
            }
            assertFalse(hub.isWriting)
            assertEquals(Triple(0, 0, 0), hub.tokens())
        }
        assertEquals(emptyList<String>(), asked)
        assertFalse(sceneRoot.exists() || basemapRoot.exists())
    }

    @Test
    fun withOneAddress_onlyItsLayerIsOffered() {
        val scenesOnly = hub(basemapUrl = null)
        assertTrue(scenesOnly.isDownloadEnabled)
        assertTrue(scenesOnly.offeredLayers().values.all { it == setOf(scene) })
        assertFalse(scenesOnly.start(hongKong, basemap))
        val basemapsOnly = hub(sceneUrl = null)
        assertTrue(basemapsOnly.isDownloadEnabled)
        assertEquals(LaunchStorageRegion.entries - taiwan, basemapsOnly.offeredLayers().filterValues { it == setOf(basemap) }.keys.toList())
        assertFalse(basemapsOnly.start(hongKong, scene))
        assertEquals(emptyList<String>(), asked)
    }

    // MARK: A whole run

    @Test
    fun a3DPack_reloadsThe3DMap_andA2DMapDoesNot() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        val hub = hub()
        assertEquals(setOf(basemap, scene), hub.offeredLayers().getValue(hongKong))
        assertEquals(emptyList<String>(), asked)

        val seen = hub.statesOf(hongKong, scene)
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(hongKong, scene))
        eventually { hub.tokens() == Triple(1, 0, 1) && seen.last() == RegionDownloadUiState.Installed }
        assertEquals(listOf(SCENES, "https://cdn.example/hongKong"), asked)
        assertEquals(setOf(basemap), hub.offeredLayers().getValue(hongKong))
        assertEquals(listOf(RegionDownloadUiState.Idle, RegionDownloadUiState.CheckingSpace), seen.take(2))
        val size = hongKongPack.size.toLong()
        val downloading = seen.filterIsInstance<RegionDownloadUiState.Downloading>()
        assertTrue(downloading.all { it.totalBytes == size && it.activePartIndex == 0 && it.totalParts == 1 })
        assertTrue(seen.mapNotNull { it.progress }.zipWithNext().all { (a, b) -> a <= b })

        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(hongKong, basemap))
        eventually { hub.tokens() == Triple(1, 1, 2) }
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(hongKong))
        // What the storage tab then reads.
        val row = MapPackStorageAdvisor.inspectCombined(sceneRoot, basemapRoot, space).rows.first { it.region == hongKong }
        assertEquals(RegionalPackStatus.INSTALLED to RegionalPackStatus.INSTALLED, row.basemapStatus to row.sceneStatus)
        assertEquals(size + hongKongMap.size, row.totalBytes)
        // And the new game, which wants both.
        assertTrue("hongKong" in LaunchRegions.availableIds(basemapRoot, sceneRoot))
    }

    @Test
    fun bothLayers_leaveEachOtherRoom() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        val (waiting, hold) = serveHeld("cdn.example/hongKong", hongKongPack)
        val hub = hub()
        assertTrue(hub.start(hongKong, scene))
        waiting.reached()
        hub.await(hongKong, scene) { it is RegionDownloadUiState.Downloading && it.bytesDownloaded == HELD_AFTER.toLong() }

        // One byte short, for what the 3D pack has still to write.
        val required = hongKongMap.size + (hongKongPack.size - HELD_AFTER) + headroom
        space.available = required - 1
        val short = hub.startAndAwait(hongKong, basemap) as RegionDownloadUiState.Failed
        assertEquals(RegionDownloadUiState.Failed(PackDownloadErrorKind.INSUFFICIENT_SPACE, required, required - 1), short)
        assertTrue(short.requiredBytes!! > short.availableBytes!!)
        assertTrue(short.isRetryable)
        assertFalse("https://cdn.example/hongkong" in asked)

        // Room enough, while both are under way.
        space.available = required
        val (mapWaiting, mapHold) = serveHeld("cdn.example/hongkong", hongKongMap)
        assertTrue(hub.start(hongKong, basemap))
        mapWaiting.reached()
        assertTrue(hub.state(hongKong, scene).isUnderWay && hub.state(hongKong, basemap).isUnderWay)
        // And the 3D packs count what the 2D map has still to write.
        hub.await(hongKong, basemap) { it is RegionDownloadUiState.Downloading && it.bytesDownloaded == HELD_AFTER.toLong() }
        val kansaiPack = pack("osaka-castle", vertexCount = 100)
        offerScenes(RegionalM3daPack.KANSAI to kansaiPack)
        val left = (hongKongPack.size - HELD_AFTER) + (hongKongMap.size - HELD_AFTER)
        space.available = 0
        assertEquals(
            RegionDownloadUiState.Failed(PackDownloadErrorKind.INSUFFICIENT_SPACE, kansaiPack.size + left + headroom, 0),
            hub.startAndAwait(kansai, scene),
        )
        hold.countDown()
        mapHold.countDown()
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, scene))
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, basemap))
    }

    @Test
    fun aMapWithoutAPart_saysHowManyAndWhy_andTriesThatOneAlone() {
        offerBasemaps(*kansaiMaps)
        answerWith("cdn.example/kansai-nara", 503)
        val (waiting, hold) = serveHeld("cdn.example/kansai-kyoto", kansaiMaps[2].second)
        val hub = hub()
        val seen = hub.statesOf(kansai, basemap)
        val busy = RegionDownloadUiState.Failed(PackDownloadErrorKind.SERVER_BUSY)
        val partial = RegionDownloadUiState.PartiallyInstalled(1, busy)
        assertTrue(hub.start(kansai, basemap))
        waiting.reached()
        val third = RegionDownloadUiState.Downloading(HELD_AFTER.toLong(), kansaiMaps[2].second.size.toLong(), activePartIndex = 2, totalParts = 6)
        assertEquals(third, hub.await(kansai, basemap) { it == third })
        hold.countDown()
        assertEquals(partial, hub.await(kansai, basemap))
        assertTrue(partial.isRetryable)
        // It is on the disk: read anew, though a part is missing.
        eventually { hub.tokens() == Triple(0, 1, 1) && seen.last() == partial }
        assertTrue(seen.filterIsInstance<RegionDownloadUiState.Downloading>().all { it.totalParts == 6 })
        assertTrue(seen.mapNotNull { it.progress }.zipWithNext().all { (a, b) -> a <= b })
        // The storage tab's own row calls it installed; it is still offered.
        assertTrue(basemap in hub.offeredLayers().getValue(kansai))

        asked.clear()
        serve("cdn.example/kansai-nara", kansaiMaps[3].second)
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(kansai, basemap))
        assertEquals(listOf(BASEMAPS, "https://cdn.example/kansai-nara"), asked)
        assertFalse(basemap in hub.offeredLayers().getValue(kansai))

        // With nothing missing there is nothing to fetch, and nothing was changed.
        eventually { hub.tokens() == Triple(0, 2, 2) }
        asked.clear()
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(kansai, basemap))
        assertEquals(listOf(BASEMAPS), asked)
        assertEquals(Triple(0, 2, 2), hub.tokens())
    }

    @Test
    fun aDamagedPack_isOfferedAndReplaced() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        sceneRoot.mkdirs()
        File(sceneRoot, "hongKong_pack.m3da").writeBytes(hongKongPack.copyOf(500))
        File(basemapRoot, "hongkong").mkdirs()
        File(basemapRoot, "hongkong/basemap.pmtiles").writeBytes(hongKongMap)
        File(basemapRoot, "hongkong/terrain.pmtiles").writeBytes(ByteArray(300))
        val hub = hub()
        assertEquals(setOf(basemap, scene), hub.offeredLayers().getValue(hongKong))
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(hongKong, scene))
        assertEquals(setOf(basemap), hub.offeredLayers().getValue(hongKong))
    }

    // MARK: Taiwan

    @Test
    fun taiwan_neverDownloadsA2DMap_andItsTwo3DPacksAreOne() {
        offerScenes(RegionalM3daPack.TAIPEI_NORTH to northPack, RegionalM3daPack.TAIWAN_SOUTH to southPack)
        val hub = hub()
        assertFalse(hub.start(taiwan, basemap))
        assertEquals(RegionDownloadUiState.Idle, hub.state(taiwan, basemap))
        assertEquals(emptyList<String>(), asked)
        assertEquals(setOf(scene), hub.offeredLayers().getValue(taiwan))

        val seen = hub.statesOf(taiwan, scene)
        val held = listOf(RegionalM3daPack.TAIPEI_NORTH to northPack, RegionalM3daPack.TAIWAN_SOUTH to southPack)
            .map { (pack, bytes) -> bytes to serveHeld("cdn.example/${pack.regionKey}", bytes) }
        assertTrue(hub.start(taiwan, scene))
        for ((index, item) in held.withIndex()) {
            val (bytes, latches) = item
            latches.first.reached()
            val part = RegionDownloadUiState.Downloading(HELD_AFTER.toLong(), bytes.size.toLong(), index, totalParts = 2)
            assertEquals(part, hub.await(taiwan, scene) { it == part })
            latches.second.countDown()
        }
        assertEquals(RegionDownloadUiState.Installed, hub.await(taiwan, scene))
        eventually { hub.tokens() == Triple(2, 0, 2) && seen.last() == RegionDownloadUiState.Installed }
        assertEquals(listOf(SCENES, "https://cdn.example/taipeiNorth", "https://cdn.example/taiwanSouth"), asked)
        // The second pack does not begin the whole again.
        assertEquals(1, seen.count { it == RegionDownloadUiState.CheckingSpace })
        assertTrue(seen.mapNotNull { it.progress }.zipWithNext().all { (a, b) -> a <= b })
        assertEquals(emptySet<MapPackLayer>(), hub.offeredLayers().getValue(taiwan))
        assertEquals(listOf("taipeiNorth_pack.m3da", "taiwanSouth_pack.m3da"), filesThere(sceneRoot))
    }

    @Test
    fun taiwansPacks_eachStandForThemselves() {
        offerScenes(RegionalM3daPack.TAIPEI_NORTH to northPack, RegionalM3daPack.TAIWAN_SOUTH to southPack)
        val hub = hub()
        // The north's fails: the south's is put in its place all the same.
        serve("cdn.example/taipeiNorth", southPack)
        val wrong = RegionDownloadUiState.Failed(PackDownloadErrorKind.CHECK_FAILED)
        assertEquals(RegionDownloadUiState.PartiallyInstalled(1, wrong), hub.startAndAwait(taiwan, scene))
        assertEquals(listOf("taiwanSouth_pack.m3da"), filesThere(sceneRoot))
        eventually { hub.tokens() == Triple(1, 0, 1) }
        assertTrue(scene in hub.offeredLayers().getValue(taiwan))
        // Alone, it is the whole of what was asked for: failed, and then installed.
        assertEquals(wrong, hub.startAndAwait(taiwan, scene))
        serve("cdn.example/taipeiNorth", northPack)
        asked.clear()
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(taiwan, scene))
        assertEquals(listOf(SCENES, "https://cdn.example/taipeiNorth"), asked)
    }

    // MARK: Cancelling

    @Test
    fun aCancelledLayer_saysSoAtOnce_leavesTheOther_andMayBeginAgain() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        val (waiting, hold) = serveHeld("cdn.example/hongKong", hongKongPack)
        val (mapWaiting, mapHold) = serveHeld("cdn.example/hongkong", hongKongMap)
        val hub = hub()
        assertTrue(hub.start(hongKong, scene))
        assertFalse(hub.start(hongKong, scene))
        assertTrue(hub.start(hongKong, basemap))
        waiting.reached()
        mapWaiting.reached()

        // The host is silent: the file is still being written, and is not to be cleaned away.
        assertTrue(hub.cancel(hongKong, scene))
        assertEquals(RegionDownloadUiState.Cancelled, hub.state(hongKong, scene))
        assertTrue(hub.state(hongKong, scene).isRetryable)
        assertFalse(hub.cancel(hongKong, scene))
        assertTrue(hub.isWriting)
        assertTrue(hub.state(hongKong, basemap).isUnderWay)

        // Begun again at once, it waits for the old one's end.
        serve("cdn.example/hongKong", hongKongPack)
        assertTrue(hub.start(hongKong, scene))
        assertEquals(RegionDownloadUiState.CheckingSpace, hub.state(hongKong, scene))
        hold.countDown()
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, scene))
        mapHold.countDown()
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, basemap))
        runBlocking { withTimeout(20_000) { hub.awaitWritten() } }
        assertFalse(hub.isWriting)
        assertEquals(listOf("hongKong_pack.m3da"), filesThere(sceneRoot))
        eventually { hub.tokens() == Triple(1, 1, 2) }
    }

    @Test
    fun aCancelledDownload_leavesNothingBehind_andReloadsNothing() {
        offerScenes(RegionalM3daPack.TAIPEI_NORTH to northPack, RegionalM3daPack.TAIWAN_SOUTH to southPack)
        val (waiting, hold) = serveHeld("cdn.example/taipeiNorth", northPack)
        val hub = hub()
        assertTrue(hub.start(taiwan, scene))
        waiting.reached()
        assertTrue(hub.cancel(taiwan, scene))
        hold.countDown()
        runBlocking { withTimeout(20_000) { hub.awaitWritten() } }
        // The second pack is not begun either.
        Thread.sleep(100)
        assertEquals(RegionDownloadUiState.Cancelled, hub.state(taiwan, scene))
        assertFalse("https://cdn.example/taiwanSouth" in asked)
        assertEquals(emptyList<String>(), filesThere(sceneRoot))
        assertEquals(Triple(0, 0, 0), hub.tokens())
    }

    @Test
    fun cancelledBeforeTheListIsHere_nothingElseIsAsked() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        val list = """{"version":1,"packs":[{"regionKey":"hongKong",${fields("cdn.example/hongKong", hongKongPack)}}]}""".toByteArray()
        // Nor does a list that then proves to be none say more than that it was cancelled.
        for (given in listOf(list, "<html>sign in, please</html>".toByteArray())) {
            asked.clear()
            val (waiting, hold) = serveHeld("packs.example/scenes", given, sent = 20)
            val hub = hub()
            assertTrue(hub.start(hongKong, scene))
            waiting.reached()
            assertEquals(RegionDownloadUiState.CheckingSpace, hub.state(hongKong, scene))
            assertTrue(hub.cancel(hongKong, scene))
            hold.countDown()
            Thread.sleep(200)
            assertEquals(RegionDownloadUiState.Cancelled, hub.state(hongKong, scene))
            assertEquals(listOf(SCENES), asked)
        }
    }

    /**
     * A 200 whose body never comes, until it is disconnected by another thread, as on Android. The
     * JDK's own [java.net.HttpURLConnection] waits there for the reader, so it cannot stand in.
     */
    private class SilentAnswer(url: URL, private val reading: CountDownLatch) : HttpURLConnection(url) {
        private val gone = CountDownLatch(1)

        override fun getInputStream() = object : InputStream() {
            override fun read(): Int {
                reading.countDown()
                gone.await(20, TimeUnit.SECONDS)
                throw IOException("Socket closed")
            }
        }

        override fun connect() = Unit
        override fun usingProxy() = false
        override fun getResponseCode() = HTTP_OK
        override fun disconnect() = gone.countDown()
    }

    /** Decision 2568: a host that says nothing holds neither the run nor the connection, before its answer or within it. */
    @Test
    fun cancelledWhileTheHostIsSilentOnTheList_theRunAndTheRequestEnd_andItCanBeTriedAgain() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        for ((layer, path) in listOf(scene to "packs.example/scenes", basemap to "packs.example/basemaps")) {
            for (isAnswerBegun in listOf(false, true)) {
                val what = "$layer, answer begun: $isAnswerBegun"
                val good = answers.getValue(path)
                val waiting = CountDownLatch(1)
                val hold = CountDownLatch(1).also { holds += it }
                answers[path] = {
                    waiting.countDown()
                    hold.await(20, TimeUnit.SECONDS)
                }
                val own = CoroutineScope(SupervisorJob())
                val reading = AtomicInteger()
                val silent = AtomicBoolean(isAnswerBegun)
                val host = HttpsPackTransport { url -> PackListRequest.track(SilentAnswer(url, waiting)) }
                val transport = PackHttpTransport { url ->
                    reading.incrementAndGet()
                    try {
                        val response = RegionalPackTransport(if (silent.getAndSet(false)) host else hop).open(url)
                        PackHttpResponse(response.status, response.contentLength, response.body, response.location) {
                            response.close()
                            reading.decrementAndGet()
                        }
                    } catch (e: IOException) {
                        reading.decrementAndGet()
                        throw e
                    }
                }
                val hub = MapPackDownloadHub(sceneRoot, basemapRoot, own, SCENES, BASEMAPS, space, transport)
                assertTrue(what, hub.start(hongKong, layer))
                waiting.reached()
                eventually { reading.get() == 1 }
                assertTrue(what, hub.cancel(hongKong, layer))
                assertEquals(what, RegionDownloadUiState.Cancelled, hub.state(hongKong, layer))
                assertTrue(what, hub.state(hongKong, layer).isRetryable)
                // Nothing of it goes on, though the host has still said nothing: not the wait, and not the request.
                val jobs = own.coroutineContext.job
                assertTrue(what, runBlocking { withTimeoutOrNull(5_000) { while (jobs.children.any()) delay(5); true } } == true)
                assertEquals(what, 0, reading.get())
                assertEquals(what, 1L, hold.count)
                assertEquals(what, RegionDownloadUiState.Cancelled, hub.state(hongKong, layer))

                answers[path] = good
                assertEquals(what, RegionDownloadUiState.Installed, hub.startAndAwait(hongKong, layer))
                own.cancel()
                sceneRoot.deleteRecursively()
                basemapRoot.deleteRecursively()
            }
        }
    }

    /** Decision 2568: one player's word ends one fetch, though both layers ask at the same time. */
    @Test
    fun cancellingOneLayersList_leavesTheOthers() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        offerBasemaps("hongkong" to hongKongMap)
        val list = """{"version":1,"folders":[{"directory":"hongkong","basemap":{${fields("cdn.example/hongkong", hongKongMap)}}}]}""".toByteArray()
        val (sceneWaiting, _) = serveHeld("packs.example/scenes", ByteArray(100), sent = 20)
        val (mapWaiting, mapHold) = serveHeld("packs.example/basemaps", list, sent = 20)
        val hub = hub()
        assertTrue(hub.start(hongKong, scene))
        assertTrue(hub.start(hongKong, basemap))
        sceneWaiting.reached()
        mapWaiting.reached()
        assertTrue(hub.cancel(hongKong, scene))
        mapHold.countDown()
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, basemap))
        assertEquals(RegionDownloadUiState.Cancelled, hub.state(hongKong, scene))
    }

    @Test
    fun whenItsScopeIsOver_noDownloadIsLeftUnderWay() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        val (waiting, hold) = serveHeld("cdn.example/hongKong", hongKongPack)
        val screen = CoroutineScope(SupervisorJob())
        val hub = hub(scope = screen)
        assertTrue(hub.start(hongKong, scene))
        waiting.reached()
        screen.cancel()
        hold.countDown()
        assertEquals(RegionDownloadUiState.Cancelled, hub.await(hongKong, scene))
        assertTrue(hub.start(hongKong, scene))
        assertEquals(RegionDownloadUiState.Cancelled, hub.await(hongKong, scene))
        assertEquals(emptyList<String>(), filesThere(sceneRoot).filter { !it.endsWith(".part") })
    }

    @Test
    fun startedFromManyThreadsAtOnce_itBeginsOnce() {
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        val (_, hold) = serveHeld("cdn.example/hongKong", hongKongPack)
        val hub = hub()
        val barrier = CyclicBarrier(8)
        val begun = (1..8).map { serverThreads.submit<Boolean> { barrier.await(); hub.start(hongKong, scene) } }.count { it.get(20, TimeUnit.SECONDS) }
        assertEquals(1, begun)
        hold.countDown()
        assertEquals(RegionDownloadUiState.Installed, hub.await(hongKong, scene))
        assertEquals(1, asked.count { it == "https://cdn.example/hongKong" })
    }

    // MARK: What went wrong

    @Test
    fun aListThatCannotBeHad_saysWhy_andIsAskedForAnew() {
        val hub = hub()
        fun failed(kind: PackDownloadErrorKind) = RegionDownloadUiState.Failed(kind)
        for ((layer, at) in listOf(scene to "packs.example/scenes", basemap to "packs.example/basemaps")) {
            for ((kind, answer) in listOf<Pair<PackDownloadErrorKind, (HttpExchange) -> Unit>>(
                PackDownloadErrorKind.CONNECTION_LOST to { },
                PackDownloadErrorKind.SERVER_BUSY to { it.sendResponseHeaders(503, -1) },
                PackDownloadErrorKind.LINK_BROKEN to { it.sendResponseHeaders(404, -1) },
                PackDownloadErrorKind.LINK_BROKEN to { it.give("<html>sign in</html>".toByteArray()) },
                PackDownloadErrorKind.LINK_BROKEN to {
                    it.responseHeaders.add("Location", "http://cdn.example/list")
                    it.sendResponseHeaders(302, -1)
                },
            )) {
                answers[at] = answer
                assertEquals(failed(kind), hub.startAndAwait(hongKong, layer))
            }
        }
        // Mended, it offers another map's alone.
        offerScenes(RegionalM3daPack.KANSAI to pack("osaka-castle", 100))
        val notOffered = hub.startAndAwait(hongKong, scene)
        assertEquals(failed(PackDownloadErrorKind.NOT_OFFERED), notOffered)
        assertFalse(notOffered.isRetryable)
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(kansai, scene))
        // The list had before serves while the host is away, and the pack's own answer is what is told.
        offerScenes(RegionalM3daPack.HONG_KONG to hongKongPack)
        answerWith("cdn.example/hongKong", 410)
        assertEquals(failed(PackDownloadErrorKind.LINK_BROKEN), hub.startAndAwait(hongKong, scene))
        answerWith("packs.example/scenes", 503)
        serve("cdn.example/hongKong", hongKongPack)
        assertEquals(RegionDownloadUiState.Installed, hub.startAndAwait(hongKong, scene))
    }

    /** Each kind's problems, by name: those the two installers share, then the 3D packs' own, then the base maps' own. */
    private val problemsOfKind = mapOf(
        PackDownloadErrorKind.INSUFFICIENT_SPACE to setOf("INSUFFICIENT_SPACE"),
        PackDownloadErrorKind.CONNECTION_LOST to setOf("NETWORK"),
        PackDownloadErrorKind.LINK_BROKEN to
            setOf("URL_NOT_ALLOWED", "BAD_ENTRY", "BAD_MANIFEST", "TOO_MANY_REDIRECTS", "REDIRECT_LOOP", "REDIRECT_NOT_ALLOWED"),
        PackDownloadErrorKind.CHECK_FAILED to setOf("TOO_LARGE", "WRONG_SIZE", "WRONG_SHA256", "BAD_PACK", "BAD_ANCHORS", "BAD_ARCHIVE"),
        PackDownloadErrorKind.SERVER_BUSY to setOf("HTTP_STATUS"),
        PackDownloadErrorKind.WRITE_FAILED to setOf("STORAGE"),
        PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE to setOf("CONFIRMATION_UNAVAILABLE"),
        PackDownloadErrorKind.NOT_OFFERED to setOf("NOT_IN_MANIFEST", "UNKNOWN_FOLDER"),
        PackDownloadErrorKind.BUILT_IN to setOf("BUNDLED_IN_APK"),
        PackDownloadErrorKind.ALREADY_RUNNING to setOf("ALREADY_INSTALLING"),
        PackDownloadErrorKind.CANCELLED to setOf("CANCELLED"),
    )

    @Test
    fun everyProblem_isOneOfTheKinds() {
        assertEquals(PackDownloadErrorKind.entries.toSet(), problemsOfKind.keys)
        val kindOf = problemsOfKind.flatMap { (kind, names) -> names.map { it to kind } }.toMap()
        for (problem in RegionalPackInstallProblem.entries) assertEquals(problem.name, kindOf[problem.name], problem.errorKind())
        for (problem in RegionalBasemapInstallProblem.entries) assertEquals(problem.name, kindOf[problem.name], problem.errorKind())
        assertEquals(kindOf.keys, (RegionalPackInstallProblem.entries.map { it.name } + RegionalBasemapInstallProblem.entries.map { it.name }).toSet())

        for ((kind, statuses) in mapOf(
            PackDownloadErrorKind.SERVER_BUSY to listOf(null, 408, 425, 429, 500, 502, 503, 504),
            PackDownloadErrorKind.LINK_BROKEN to listOf(204, 302, 304, 400, 401, 403, 404, 410, 451),
        )) for (status in statuses) {
            assertEquals("$status", kind, RegionalPackInstallProblem.HTTP_STATUS.errorKind(status))
            assertEquals("$status", kind, RegionalBasemapInstallProblem.HTTP_STATUS.errorKind(status))
        }
        // A refused redirect has a status too, and is no busy host.
        assertEquals(PackDownloadErrorKind.LINK_BROKEN, RegionalPackInstallProblem.REDIRECT_LOOP.errorKind(503))
    }

    private fun texts(folder: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
    }

    @Test
    fun everyKind_hasATextOfItsOwn_inEveryLanguage() {
        val names = R.string::class.java.fields.associate { it.getInt(null) to it.name }
        for (folder in listOf("values", "values-zh-rTW", "values-ja")) {
            val table = texts(folder)
            val shown = PackDownloadErrorKind.entries.associateWith { table.getValue(names.getValue(it.messageRes)) }
            assertEquals(folder, shown.size, shown.values.toSet().size)
            for ((kind, text) in shown) {
                assertEquals("$folder/$kind", kind == PackDownloadErrorKind.INSUFFICIENT_SPACE, text.contains('%'))
            }
            // What is needed is said first given, and what is free second.
            val space = shown.getValue(PackDownloadErrorKind.INSUFFICIENT_SPACE).format(formatStorageBytes(120_000_000), formatStorageBytes(35_000_000))
            assertTrue(space, space.indexOf("120 MB") in 0 until space.indexOf("35 MB"))
        }
    }

    @Test
    fun whatMayBeTriedAgain_andHowFarADownloadIs() {
        assertEquals(
            setOf(PackDownloadErrorKind.NOT_OFFERED, PackDownloadErrorKind.BUILT_IN, PackDownloadErrorKind.ALREADY_RUNNING),
            PackDownloadErrorKind.entries.filter { !it.isRetryable }.toSet(),
        )
        for (kind in PackDownloadErrorKind.entries) {
            val failed = RegionDownloadUiState.Failed(kind)
            assertEquals(kind.isRetryable, failed.isRetryable)
            assertEquals(kind.isRetryable, RegionDownloadUiState.PartiallyInstalled(2, failed).isRetryable)
            assertFalse(failed.isUnderWay)
            assertNull(failed.progress)
        }
        val underWay = listOf(RegionDownloadUiState.CheckingSpace, RegionDownloadUiState.Downloading(1, 2), RegionDownloadUiState.Verifying())
        assertTrue(underWay.all { it.isUnderWay && !it.isRetryable })
        assertTrue(listOf(RegionDownloadUiState.Idle, RegionDownloadUiState.Installed).all { !it.isUnderWay && !it.isRetryable && it.progress == null })

        assertEquals(listOf(0f, 0.5f, 1f), underWay.map { it.progress })
        assertEquals(0.375f, RegionDownloadUiState.Downloading(50, 100, activePartIndex = 1, totalParts = 4).progress)
        assertEquals(0.5f, RegionDownloadUiState.Verifying(activePartIndex = 1, totalParts = 4).progress)
        // A size not told: by the parts, where there are several.
        assertEquals(0.25f, RegionDownloadUiState.Downloading(50, -1, activePartIndex = 1, totalParts = 4).progress)
        assertNull(RegionDownloadUiState.Downloading(50, -1).progress)
        // More than was told is no more than all.
        assertEquals(1f, RegionDownloadUiState.Downloading(300, 100).progress)
    }

    // MARK: Decision 2609: both layers in one pack of the store's

    private fun hubOnPlay(play: FakePlayDelivery) =
        MapPackDownloadHub(sceneRoot, basemapRoot, scope, space = space, playAssetDelivery = play)

    private val hongKongOnPlay = PlayRegionalAssetPack.HONG_KONG

    /** Both layers under way, and the store's download at 65 %. */
    private fun bothAt65(play: FakePlayDelivery, hub: MapPackDownloadHub, first: MapPackLayer, second: MapPackLayer) {
        val at65 = RegionDownloadUiState.Downloading(65, 100)
        assertTrue(hub.start(hongKong, first))
        eventually { play.fetched.size == 1 }
        play.tell(hongKongOnPlay, PlayAssetPackStatus.Downloading(65, 100))
        hub.await(hongKong, first) { it == at65 }
        // What came already has taken of the room: the second one needs none of its own.
        space.available = 1L
        assertTrue(hub.start(hongKong, second))
        hub.await(hongKong, second) { it == at65 }
        assertEquals(at65, hub.state(hongKong, first))
        assertEquals(emptyList<PlayRegionalAssetPack>(), play.cancelled)
    }

    @Test
    fun oneLayerCancelled_theOtherGoesOn_andTheLastOneEndsTheDownload() {
        for ((first, second) in listOf(basemap to scene, scene to basemap)) {
            space.available = 1L shl 40
            val play = FakePlayDelivery()
            val hub = hubOnPlay(play)
            bothAt65(play, hub, first, second)

            assertTrue(hub.cancel(hongKong, first))
            assertEquals(RegionDownloadUiState.Cancelled, hub.state(hongKong, first))
            play.tell(hongKongOnPlay, PlayAssetPackStatus.Downloading(80, 100))
            hub.await(hongKong, second) { it == RegionDownloadUiState.Downloading(80, 100) }
            // Asked for again, it joins where the download is now.
            assertTrue(hub.start(hongKong, first))
            hub.await(hongKong, first) { it == RegionDownloadUiState.Downloading(80, 100) }
            assertEquals(emptyList<PlayRegionalAssetPack>(), play.cancelled)

            assertTrue(hub.cancel(hongKong, first))
            assertTrue(hub.cancel(hongKong, second))
            eventually { !hub.isWriting }
            assertEquals(listOf(hongKongOnPlay), play.cancelled)
            assertEquals(RegionDownloads(RegionDownloadUiState.Cancelled, RegionDownloadUiState.Cancelled), hub.states.value.getValue(hongKong))
        }
    }

    @Test
    fun aCancel_doesNotWaitForTheStore_andANewDownloadWaitsForTheCancel() {
        for (next in listOf(basemap, scene)) {
            val play = FakePlayDelivery()
            val hub = hubOnPlay(play)
            val asking = CountDownLatch(1)
            val hold = CountDownLatch(1).also { holds += it }
            val cancelledOn = CopyOnWriteArrayList<Thread>()
            play.beforeCancel = {
                cancelledOn += Thread.currentThread()
                asking.countDown()
                hold.await(20, TimeUnit.SECONDS)
            }
            assertTrue(hub.start(hongKong, basemap))
            eventually { play.fetched.size == 1 }

            // The store does not answer; this thread is back all the same, and nothing is locked.
            assertTrue(hub.cancel(hongKong, basemap))
            asking.reached()
            assertEquals(1L, hold.count)
            assertFalse(Thread.currentThread() in cancelledOn)
            assertEquals(RegionDownloadUiState.Cancelled, hub.state(hongKong, basemap))
            assertFalse(hub.cancel(hongKong, basemap))

            assertTrue(hub.start(hongKong, next))
            Thread.sleep(50)
            assertEquals("not before the cancel is done", 1, play.fetched.size)
            hold.countDown()
            eventually { play.fetched.size == 2 }
            play.tell(hongKongOnPlay, PlayAssetPackStatus.Downloading(1, 2))
            hub.await(hongKong, next) { it == RegionDownloadUiState.Downloading(1, 2) }
            assertEquals(1, play.cancelled.size)
        }
    }

    @Test
    fun theStoresQuestionRefused_orNotOpened_doesNotWaitForTheStoreEither() {
        for (isRefused in listOf(true, false)) {
            val play = FakePlayDelivery()
            val hub = hubOnPlay(play)
            val asking = CountDownLatch(1)
            val hold = CountDownLatch(1).also { holds += it }
            play.beforeCancel = { asking.countDown(); hold.await(20, TimeUnit.SECONDS) }
            play.onFetch = PlayAssetPackStatus.RequiresUserConfirmation
            assertTrue(hub.start(hongKong, scene))
            hub.await(hongKong, scene) { it is RegionDownloadUiState.AwaitingConfirmation }
            if (isRefused) hub.confirmationAnswered(accepted = false) else assertFalse(hub.confirm(hongKong, scene))
            asking.reached()
            assertEquals(1L, hold.count)
            hold.countDown()
            val end = if (isRefused) RegionDownloadUiState.Cancelled else RegionDownloadUiState.Failed(PackDownloadErrorKind.CONFIRMATION_UNAVAILABLE)
            assertEquals(end, hub.await(hongKong, scene))
        }
    }

    private companion object {
        const val SCENES = "https://packs.example/scenes"
        const val BASEMAPS = "https://packs.example/basemaps"

        /** Less than one buffer, and less than any file held back. */
        const val HELD_AFTER = 1_000
    }
}
