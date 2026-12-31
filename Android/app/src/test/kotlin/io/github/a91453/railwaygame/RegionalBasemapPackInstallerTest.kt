package io.github.a91453.railwaygame

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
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
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.InetSocketAddress
import java.net.URL
import java.nio.file.Files
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Decision 1995: a map's 2D base map, hills and prefecture parts are fetched
 * over HTTPS, checked, and put in place whole or not at all. The app's own
 * transport is run against a server on this machine: only the address it
 * connects to is changed, so every entry here is an `https` one, as a player's is.
 */
class RegionalBasemapPackInstallerTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val managedRoot: File by lazy { RegionalBasemapPackLocator.packRoot(tempDir.root) }
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    private val serverThreads = Executors.newCachedThreadPool()

    /** The paths asked for, in order. */
    private val asked = CopyOnWriteArrayList<String>()

    @Before
    fun startServer() {
        server.executor = serverThreads
        server.start()
    }

    @After
    fun stopServer() {
        server.stop(0)
        serverThreads.shutdownNow()
    }

    private fun serve(path: String, answer: (HttpExchange) -> Unit) {
        server.createContext(path) { exchange ->
            asked += path
            try {
                answer(exchange)
            } catch (_: IOException) {
                // The app has left: cancelled, or past its limit.
            } finally {
                exchange.close()
            }
        }
    }

    private fun serve(path: String, bytes: ByteArray) = serve(path) { it.sendResponseHeaders(200, bytes.size.toLong()); it.responseBody.write(bytes) }

    /** No `Content-Length`: sent in chunks. */
    private fun serveUntold(path: String, bytes: ByteArray) = serve(path) { it.sendResponseHeaders(200, 0); it.responseBody.write(bytes) }

    private val transport = RegionalBasemapHttpsTransport { url ->
        assertEquals("https", url.protocol)
        URL("http", "127.0.0.1", server.address.port, url.file).openConnection()
    }

    private fun installer(maxFileBytes: Long = RegionalBasemapPackInstaller.MAX_FILE_BYTES) =
        RegionalBasemapPackInstaller(managedRoot, transport, maxFileBytes)

    /** A PMTiles header, then bytes told apart by [seed]. */
    private fun archive(seed: Int, size: Int = 5_000, version: Int = 3, magic: String = "PMTiles"): ByteArray =
        ByteArray(size) { (it * 31 + seed).toByte() }.also {
            magic.toByteArray(Charsets.US_ASCII).copyInto(it)
            it[magic.length] = version.toByte()
        }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun remote(path: String, bytes: ByteArray, byteCount: Long? = bytes.size.toLong()) =
        RegionalBasemapRemoteFile("https://maps.example$path", sha256(bytes), byteCount)

    private val kansai = RegionalBasemapMap.KANSAI
    private val main = kansai.main!!
    private val hyogo = BasemapPackFolder("kansai-hyogo")
    private val kyoto = BasemapPackFolder("kansai-kyoto")
    private val basemapBytes = archive(1)
    private val terrainBytes = archive(2, size = 3_000)

    /** Kansai's main folder, served whole. */
    private fun mainEntry(): RegionalBasemapFolderEntry {
        serve("/kansai/basemap", basemapBytes)
        serve("/kansai/terrain", terrainBytes)
        return RegionalBasemapFolderEntry(main, remote("/kansai/basemap", basemapBytes), remote("/kansai/terrain", terrainBytes))
    }

    /** A prefecture part, served whole. */
    private fun partEntry(folder: BasemapPackFolder, bytes: ByteArray): RegionalBasemapFolderEntry {
        serve("/${folder.directory}/basemap", bytes)
        return RegionalBasemapFolderEntry(folder, remote("/${folder.directory}/basemap", bytes))
    }

    private fun file(folder: BasemapPackFolder, name: String) = File(File(managedRoot, folder.directory), name)
    private fun basemapOf(folder: BasemapPackFolder) = file(folder, "basemap.pmtiles")
    private fun terrainOf(folder: BasemapPackFolder) = file(folder, "terrain.pmtiles")

    /** Every file under the pack root, by its path from there. */
    private fun filesThere(): List<String> =
        managedRoot.walkTopDown().filter { it.isFile }.map { it.relativeTo(managedRoot).invariantSeparatorsPath }.sorted().toList()

    private fun url(file: File) = "pmtiles://file://" + file.canonicalPath

    private fun failure(result: RegionalBasemapFolderResult) = result as RegionalBasemapFolderResult.Failed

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
        assertEquals(why, RegionalPackStatus.INSTALLED, RegionalBasemapStorage.inspect(kansai, managedRoot).status)
    }

    /** [entry] fails for [problem] with nothing installed, and again over an older base map and hills, which stay as they were. */
    private fun assertRefused(
        problem: RegionalBasemapInstallProblem,
        entry: RegionalBasemapFolderEntry,
        installer: RegionalBasemapPackInstaller = installer(),
    ): RegionalBasemapFolderResult.Failed {
        val first = failure(installer.installFolder(entry))
        assertEquals(problem, first.problem)
        assertEquals(entry.folder, first.folder)
        assertEquals("$problem", emptyList<String>(), filesThere())
        installOld()
        assertEquals(first, installer.installFolder(entry))
        assertOldIsWhole("$problem")
        managedRoot.deleteRecursively()
        return first
    }

    // MARK: The manifest

    private val hash = "ab".repeat(32)

    private fun fileText(url: String = "\"https://maps.example/b.pmtiles\"", sha256: String = "\"$hash\"", more: String = "") =
        """{"url":$url,"sha256":$sha256$more}"""

    private fun record(directory: String = "\"kansai\"", basemap: String = fileText(), more: String = "") =
        """{"directory":$directory,"basemap":$basemap$more}"""

    private fun parse(vararg records: String) =
        RegionalBasemapManifest.parse("""{"version":1,"folders":[${records.joinToString(",")}]}""")!!.entries

    @Test
    fun aManifestOfEveryFolder_isRead() {
        val all = RegionalBasemapMap.entries.flatMap { listOfNotNull(it.main) + it.parts }
        assertEquals(16, all.size)
        assertEquals(all, parse(*all.map { record(directory = "\"${it.directory}\"") }.toTypedArray()).map { it.folder })

        val manifest = RegionalBasemapManifest.parse(
            """
            {
              "version": 1,
              "generated": "2026-12-25",
              "folders": [
                {
                  "directory": "kansai",
                  "basemap": { "url": "https:\/\/maps.example\/v3\/kansai.pmtiles", "sha256": "${hash.uppercase()}", "byteCount": 8393168 },
                  "terrain": { "url": "https://maps.example/v3/kansai_terrain.pmtiles?v=3", "sha256": "$hash", "byteCount": 2104466 }
                },
                { "directory": "kansai-kyoto", "basemap": { "url": "https://maps.example:8443/k.pmtiles", "sha256": "$hash", "byteCount": null }, "terrain": null }
              ]
            }
            """.trimIndent(),
        )!!
        assertEquals(
            listOf(
                RegionalBasemapFolderEntry(
                    main,
                    RegionalBasemapRemoteFile("https://maps.example/v3/kansai.pmtiles", hash, 8_393_168),
                    RegionalBasemapRemoteFile("https://maps.example/v3/kansai_terrain.pmtiles?v=3", hash, 2_104_466),
                ),
                RegionalBasemapFolderEntry(kyoto, RegionalBasemapRemoteFile("https://maps.example:8443/k.pmtiles", hash)),
            ),
            manifest.entries,
        )
        assertEquals(manifest.entries[1], manifest.entryFor(kyoto))
        assertNull(manifest.entryFor(hyogo))
        assertEquals(emptyList<RegionalBasemapFolderEntry>(), parse())
    }

    @Test
    fun anEntryThatIsNotWhole_orOfAFolderNotKnown_isLeftOut_andTheOthersKept() {
        val bad = listOf(
            // Folders: built in, not known, or a way out of the pack root.
            "\"taiwan\"", "\"tokyo\"", "\"Kansai\"", "\"kansai \"", "\"mappack_kansai\"", "\"\"", "null", "7", "[\"kansai\"]",
            "\"..\"", "\"../kansai\"", "\"kansai/../../saves\"", "\"kansai/\"", "\"/kansai\"", "\"kansai\\\\..\"", "\"%2e%2e\"", "\"kansai\\u0000\"",
        ).map { record(directory = it) } + listOf(
            "null", "7", "\"x\"", "[]", "{}", fileText(url = "null"), fileText(url = "5"), fileText(url = "\"\""),
            fileText(url = "\"http://maps.example/b.pmtiles\""),
            fileText(sha256 = "null"), fileText(sha256 = "\"\""), fileText(sha256 = "\"${hash.drop(1)}\""), fileText(sha256 = "\"${hash}00\""),
            fileText(sha256 = "\"${"zz".repeat(32)}\""), fileText(sha256 = "\"${"+1".repeat(32)}\""), fileText(sha256 = "7"),
            fileText(more = ""","byteCount":0"""), fileText(more = ""","byteCount":-1"""), fileText(more = ""","byteCount":1.5"""),
            fileText(more = ""","byteCount":"9""""), fileText(more = ""","byteCount":99999999999999999999"""),
        ).flatMap { listOf(record(basemap = it), record(more = ""","terrain":$it""")) }.filter { it != record(more = ""","terrain":null""") } + listOf(
            // A prefecture part has no hills.
            record(directory = "\"kansai-kyoto\"", more = ""","terrain":${fileText()}"""),
            """{"basemap":${fileText()}}""", """{"directory":"kansai"}""", """{"directory":"kansai","basemap":{"sha256":"$hash"}}""",
            """{"directory":"kansai","basemap":{"url":"https://maps.example/b"}}""", "null", "[]", "3", "\"kansai\"",
        )
        val good = record(directory = "\"hongkong\"")
        for (item in bad) assertEquals(item, listOf("hongkong"), parse(item, good).map { it.folder.directory })
        assertEquals(1, parse(record(more = ""","terrain":${fileText()}""")).size)
        // Of two for one folder, the first.
        val twice = parse(record(), record(basemap = fileText(url = "\"https://maps.example/second\""))).single()
        assertEquals("https://maps.example/b.pmtiles", twice.basemap.url)
    }

    @Test
    fun textThatIsNotAManifest_isNone_andNeverThrows() {
        for (text in listOf(
            "", "  ", "null", "[]", "3", "{}", "{", "not json", """{"version":1}""", """{"folders":[]}""", """{"version":1,"folders":{}}""",
            """{"version":2,"folders":[]}""", """{"version":"1","folders":[]}""", """{"version":1,"folders":[]} x""",
            "[".repeat(200_000), """{"version":1,"folders":""" + "[".repeat(200_000), "{\"folders\":".repeat(100_000),
            """{"version":1,"folders":[]}""" + " ".repeat(1 shl 20),
        )) {
            assertNull(text.take(40), RegionalBasemapManifest.parse(text))
        }
        // Nested deep but closed, where nothing is read: no harm.
        val deep = "[".repeat(300) + "]".repeat(300)
        assertEquals(listOf(main), parse(record(more = ""","note":$deep"""), deep).map { it.folder })
    }

    @Test
    fun onlyAPlainHttpsAddress_isAllowed() {
        for (url in listOf(
            "https://maps.example/a.pmtiles",
            "HTTPS://maps.example/a",
            "https://maps.example:8443/x/a..b/a?v=1&n=..",
            "https://github.com/a91453/railway-game-ios/releases/download/v1/a.pmtiles",
            "https://objects.githubusercontent.com/a.pmtiles",
            "https://www.alongthelinegame.com/maps/a.pmtiles",
        )) {
            assertTrue(url, RegionalBasemapPackInstaller.isAllowedUrl(url))
        }
        for (url in listOf(
            "http://maps.example/a", "HTTP://maps.example/a", "file:///data/a", "ftp://maps.example/a", "content://a/b", "jar:https://maps.example/a.jar!/a",
            "//maps.example/a", "/a", "a", "", " ", "https:", "https://", "https:///a", "https:maps.example/a", "https://user:word@maps.example/a",
            "https://user@maps.example/a", "https://maps.example/a#b", "https://maps.example/../a", "https://maps.example/x/..",
            "https://maps.example/%2e%2e/a", "https://maps.example/x%2F..%2Fa", "https://maps.example/./a", "https://maps.example/a b",
            " https://maps.example/a", "https://maps.example/a\n", "https://maps.example\\a", "https://maps.example/圖", "https://maps.example:99999/a",
            "https://maps.example:0/a",
            "https://[2001:db8::1]/a", "https://localhost/a", "https://127.0.0.1/a", "https://10.0.0.1/a", "https://172.16.0.1/a",
            "https://192.168.1.1/a", "https://169.254.169.254/latest/meta-data/", "https://[::1]/a", "https://[fc00::1]/a", "https://[fe80::1]/a",
            "https://github.com@127.0.0.1/a", "https://evil.com/a",
        )) {
            assertFalse(url, RegionalBasemapPackInstaller.isAllowedUrl(url))
            assertEquals(url, 0, parse(record(basemap = fileText(url = StyleJson.write(url)))).size)
        }
    }

    // MARK: A whole install

    @Test
    fun aBaseMapAndItsHills_areInstalled_andTheMapDrawsThem() {
        val served = mainEntry()
        val manifest = RegionalBasemapManifest.parse(
            """{"version":1,"folders":[{"directory":"kansai",
                "basemap":{"url":"${served.basemap.url}","sha256":"${served.basemap.sha256.uppercase()}","byteCount":${basemapBytes.size}},
                "terrain":{"url":"${served.terrain!!.url}","sha256":"${served.terrain.sha256}"}}]}""",
        )!!
        assertEquals(RegionalPackStatus.NOT_INSTALLED, RegionalBasemapStorage.inspect(kansai, managedRoot).status)
        assertTrue(RegionalBasemapPackLocator.resolve("jp-kansai", managedRoot).isBundledTaiwan)

        val result = installer().installFolder(manifest.entryFor(main)!!)
        assertEquals(RegionalBasemapFolderResult.Installed(main, basemapOf(main), terrainOf(main)), result)
        assertEquals(listOf("/kansai/basemap", "/kansai/terrain"), asked)
        assertEquals(File(tempDir.root, "assetpacks/mappacks/kansai/basemap.pmtiles"), basemapOf(main))
        assertEquals(listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
        assertArrayEquals(basemapBytes, basemapOf(main).readBytes())
        assertArrayEquals(terrainBytes, terrainOf(main).readBytes())

        assertEquals(
            ResolvedBasemapSources("jp-kansai", url(basemapOf(main)), url(terrainOf(main)), emptyList()),
            RegionalBasemapPackLocator.resolve("jp-kansai", managedRoot),
        )
        val inspection = RegionalBasemapStorage.inspect(kansai, managedRoot)
        assertEquals(RegionalPackStatus.INSTALLED, inspection.status)
        assertEquals((basemapBytes.size + terrainBytes.size).toLong(), inspection.bytes)
        assertEquals(listOf(basemapOf(main), terrainOf(main)), inspection.localInstalledFiles)
        // Nothing is left for a cleanup.
        assertEquals(CleanupResult(0, 0L, 0), MapPackStorageAdvisor.cleanupBasemapRemnants(managedRoot))
    }

    @Test
    fun aMapAndItsPrefectures_areInstalled_inTheMapsOrder() {
        val hyogoBytes = archive(3)
        val kyotoBytes = archive(4)
        // The manifest and the player's choice are in neither the map's order nor each other's.
        val manifest = RegionalBasemapManifest(listOf(partEntry(kyoto, kyotoBytes), partEntry(hyogo, hyogoBytes), mainEntry()))
        val told = LinkedHashMap<String, Pair<Long, Long>>()
        val result = installer().installMap(kansai, manifest, setOf(kyoto, hyogo)) { folder, bytes, total -> told[folder.directory] = bytes to total }

        assertTrue(result.isComplete)
        assertTrue(result.isMainInstalled)
        assertEquals(listOf(main, hyogo, kyoto), result.installed.map { it.folder })
        assertEquals(emptyList<BasemapPackFolder>(), result.toRetry)
        assertEquals(listOf("/kansai/basemap", "/kansai/terrain", "/kansai-hyogo/basemap", "/kansai-kyoto/basemap"), asked)
        assertEquals(
            linkedMapOf("kansai" to (8_000L to 8_000L), "kansai-hyogo" to (5_000L to 5_000L), "kansai-kyoto" to (5_000L to 5_000L)).toList(),
            told.toList(),
        )
        for (id in kansai.regionIds) {
            val sources = RegionalBasemapPackLocator.resolve(id, managedRoot)
            assertEquals(url(basemapOf(main)), sources.basemapUrl)
            assertEquals(url(terrainOf(main)), sources.terrainUrl)
            assertEquals(listOf(url(basemapOf(hyogo)), url(basemapOf(kyoto))), sources.partUrls)
        }
        assertArrayEquals(hyogoBytes, basemapOf(hyogo).readBytes())
        assertArrayEquals(kyotoBytes, basemapOf(kyoto).readBytes())
        val inspection = RegionalBasemapStorage.inspect(kansai, managedRoot)
        assertEquals(RegionalPackStatus.INSTALLED, inspection.status)
        assertEquals(18_000L, inspection.bytes)
        assertEquals(listOf("kansai", "kansai-hyogo", "kansai-kyoto"), inspection.folders.filter { it.hasBasemap }.map { it.folder.directory })
    }

    @Test
    fun everyMapsFolders_canBeInstalled() {
        val maps = RegionalBasemapMap.entries.filter { !it.isBundledInApk }
        assertEquals(4, maps.size)
        for (map in maps) {
            val entries = (listOf(map.main!!) + map.parts).mapIndexed { index, folder ->
                val bytes = archive(20 + index, size = 200)
                serve("/all/${folder.directory}/", bytes)
                RegionalBasemapFolderEntry(folder, remote("/all/${folder.directory}/", bytes))
            }
            val result = installer().installMap(map, RegionalBasemapManifest(entries))
            assertTrue("$map", result.isComplete)
            assertEquals("$map", RegionalPackStatus.INSTALLED, RegionalBasemapStorage.inspect(map, managedRoot).status)
            val sources = RegionalBasemapPackLocator.resolve(map.regionIds.first(), managedRoot)
            assertEquals(map.parts.map { url(basemapOf(it)) }, sources.partUrls)
            assertNull(sources.terrainUrl)
        }
    }

    /** The archives iOS ships, as they are: a real one is taken, and none is near the limit. */
    @Test
    fun theShippedArchives_areTaken() {
        val packs = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks")
        if (!packs.isDirectory) return
        for (folder in RegionalBasemapMap.entries.flatMap { listOfNotNull(it.main) + it.parts }) {
            for (name in listOf("basemap.pmtiles", "terrain.pmtiles")) {
                assertTrue("$folder $name", File(File(packs, folder.directory), name).length() * 2 < RegionalBasemapPackInstaller.MAX_FILE_BYTES)
            }
        }
        val hongKong = RegionalBasemapMap.HONG_KONG
        val basemap = File(packs, "hongkong/basemap.pmtiles").readBytes()
        val terrain = File(packs, "hongkong/terrain.pmtiles").readBytes()
        serve("/hk/basemap", basemap)
        serve("/hk/terrain", terrain)
        val entry = RegionalBasemapFolderEntry(hongKong.main!!, remote("/hk/basemap", basemap), remote("/hk/terrain", terrain))
        assertTrue(installer().installMap(hongKong, RegionalBasemapManifest(listOf(entry))).isComplete)
        val inspection = RegionalBasemapStorage.inspect(hongKong, managedRoot)
        assertEquals(RegionalPackStatus.INSTALLED, inspection.status)
        assertEquals((basemap.size + terrain.size).toLong(), inspection.bytes)
        assertFalse(RegionalBasemapPackLocator.resolve("hongKong", managedRoot).isBundledTaiwan)
    }

    @Test
    fun newerFiles_takeTheOldOnesPlace_andAnEntryWithoutHillsLeavesThoseThere() {
        installOld()
        val served = mainEntry()
        val before = ArrayList<Boolean>()
        val result = installer().installFolder(served, onProgress = { _, _ ->
            before += basemapOf(main).readBytes().contentEquals(oldBasemap) && terrainOf(main).readBytes().contentEquals(oldTerrain)
        })
        assertTrue(result is RegionalBasemapFolderResult.Installed)
        // All the while it was fetched, the old ones were there to draw.
        assertTrue(before.isNotEmpty() && before.all { it })
        assertArrayEquals(basemapBytes, basemapOf(main).readBytes())
        assertArrayEquals(terrainBytes, terrainOf(main).readBytes())

        installOld()
        assertEquals(
            RegionalBasemapFolderResult.Installed(main, basemapOf(main), terrain = null),
            installer().installFolder(served.copy(terrain = null)),
        )
        assertArrayEquals(basemapBytes, basemapOf(main).readBytes())
        assertArrayEquals(oldTerrain, terrainOf(main).readBytes())
        assertEquals(listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
    }

    @Test
    fun progress_isOfAFoldersFilesTogether_andOnlyGrows() {
        // More than one buffer each.
        val basemap = archive(5, size = 300_000)
        val terrain = archive(6, size = 150_000)
        serve("/big/basemap", basemap)
        serve("/big/terrain", terrain)
        fun told(basemapCount: Long?, terrainCount: Long?): List<Pair<Long, Long>> {
            val told = ArrayList<Pair<Long, Long>>()
            val entry = RegionalBasemapFolderEntry(main, remote("/big/basemap", basemap, basemapCount), remote("/big/terrain", terrain, terrainCount))
            assertTrue(installer().installFolder(entry, onProgress = { bytes, total -> told += bytes to total }) is RegionalBasemapFolderResult.Installed)
            assertTrue(told.size > 4)
            assertEquals(told.map { it.first }.distinct().sorted(), told.map { it.first })
            assertEquals(450_000L to 450_000L, told.last())
            return told
        }
        assertTrue(told(300_000, 150_000).all { it.second == 450_000L })
        // The base map's count comes from its host; the hills' is not known until they are asked for.
        assertTrue(told(null, 150_000).all { it.second == 450_000L })
        assertTrue(told(300_000, null).all { (bytes, total) -> total == if (bytes <= 300_000L) -1L else 450_000L })
    }

    @Test
    fun whatIsAskedOfAHost_namesNoDevice() {
        val headers = CopyOnWriteArrayList<String?>()
        serve("/headers") {
            headers += it.requestMethod
            headers += it.requestHeaders.getFirst("Accept-Encoding")
            headers += it.requestHeaders.getFirst("User-Agent")
            it.sendResponseHeaders(200, basemapBytes.size.toLong())
            it.responseBody.write(basemapBytes)
        }
        assertTrue(installer().installFolder(RegionalBasemapFolderEntry(main, remote("/headers", basemapBytes))) is RegionalBasemapFolderResult.Installed)
        assertEquals(listOf("GET", "identity", "AlongTheLine"), headers)
    }

    // MARK: A map only partly installed

    @Test
    fun aPartThatFails_leavesTheMainMapAndTheOtherParts_andCanBeTriedAlone() {
        val hyogoEntry = partEntry(hyogo, archive(3))
        val kyotoEntry = partEntry(kyoto, archive(4))
        val nara = BasemapPackFolder("kansai-nara")
        val broken = RegionalBasemapManifest(listOf(mainEntry(), hyogoEntry.copy(basemap = hyogoEntry.basemap.copy(sha256 = hash)), kyotoEntry))
        val result = installer().installMap(kansai, broken, setOf(hyogo, kyoto, nara))
        assertTrue(result.isMainInstalled)
        assertFalse(result.isComplete)
        assertEquals(listOf(main, kyoto), result.installed.map { it.folder })
        assertEquals(
            listOf(
                RegionalBasemapFolderResult.Failed(hyogo, RegionalBasemapInstallProblem.WRONG_SHA256),
                RegionalBasemapFolderResult.Failed(nara, RegionalBasemapInstallProblem.NOT_IN_MANIFEST),
            ),
            result.failed,
        )
        assertEquals(listOf(hyogo, nara), result.toRetry)
        assertEquals(emptyList<BasemapPackFolder>(), result.notTried)
        assertEquals(RegionalPackStatus.INSTALLED, RegionalBasemapStorage.inspect(kansai, managedRoot).status)
        assertEquals(listOf(url(basemapOf(kyoto))), RegionalBasemapPackLocator.resolve("kansai", managedRoot).partUrls)

        asked.clear()
        assertTrue(installer().installFolder(hyogoEntry) is RegionalBasemapFolderResult.Installed)
        // The others are not fetched again.
        assertEquals(listOf("/kansai-hyogo/basemap"), asked)
        assertEquals(listOf(url(basemapOf(hyogo)), url(basemapOf(kyoto))), RegionalBasemapPackLocator.resolve("kansai", managedRoot).partUrls)
    }

    @Test
    fun withoutTheMainFolder_noPartIsTried() {
        val served = mainEntry()
        val parts = listOf(partEntry(hyogo, archive(3)), partEntry(kyoto, archive(4)))
        val bad = served.copy(terrain = served.terrain!!.copy(sha256 = hash))
        for ((manifest, problem) in listOf(
            RegionalBasemapManifest(parts + bad) to RegionalBasemapInstallProblem.WRONG_SHA256,
            RegionalBasemapManifest(parts) to RegionalBasemapInstallProblem.NOT_IN_MANIFEST,
        )) {
            installOld()
            val result = installer().installMap(kansai, manifest, setOf(hyogo, kyoto))
            assertEquals(listOf(RegionalBasemapFolderResult.Failed(main, problem)), result.folders)
            assertFalse(result.isMainInstalled)
            assertEquals(listOf(hyogo, kyoto), result.notTried)
            assertEquals(listOf(main, hyogo, kyoto), result.toRetry)
            assertOldIsWhole("$problem")
        }
        assertFalse(asked.any { "hyogo" in it || "kyoto" in it })
    }

    @Test
    fun aFolderOfAnotherMap_isNotThisOnesPart() {
        val saga = BasemapPackFolder("fukuoka-saga")
        val manifest = RegionalBasemapManifest(listOf(mainEntry(), partEntry(saga, archive(3))))
        val result = installer().installMap(kansai, manifest, setOf(saga, main))
        assertEquals(listOf(RegionalBasemapFolderResult.Failed(saga, RegionalBasemapInstallProblem.UNKNOWN_FOLDER)), result.failed)
        assertEquals(listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
    }

    @Test
    fun cancellingAMap_keepsTheFoldersAlreadyThere_andTriesNoMore() {
        val manifest = RegionalBasemapManifest(listOf(mainEntry(), partEntry(hyogo, archive(3)), partEntry(kyoto, archive(4))))
        var cancelled = false
        val result = installer().installMap(kansai, manifest, setOf(hyogo, kyoto), { cancelled }) { folder, _, _ -> cancelled = folder == hyogo }
        assertTrue(result.isMainInstalled)
        assertEquals(listOf(RegionalBasemapFolderResult.Failed(hyogo, RegionalBasemapInstallProblem.CANCELLED)), result.failed)
        assertEquals(listOf(kyoto), result.notTried)
        assertEquals(listOf(hyogo, kyoto), result.toRetry)
        assertFalse(asked.any { "kyoto" in it })
        assertEquals(listOf("kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
    }

    // MARK: What is refused

    @Test
    fun wrongBytes_areRefused_andTheOldMapStays() {
        val served = mainEntry()
        assertRefused(RegionalBasemapInstallProblem.WRONG_SHA256, served.copy(basemap = served.basemap.copy(sha256 = sha256(oldBasemap))))
        // The base map was right, and still does not take the old one's place without its hills.
        assertRefused(RegionalBasemapInstallProblem.WRONG_SHA256, served.copy(terrain = served.terrain!!.copy(sha256 = sha256(oldTerrain))))
    }

    @Test
    fun aFileThatIsNoPmtilesV3_isRefused_thoughItsSha256IsRight() {
        val served = mainEntry()
        val broken = listOf(
            PmtilesHeaderProblem.BAD_VERSION to archive(1, version = 2),
            PmtilesHeaderProblem.BAD_VERSION to archive(1, version = 4),
            PmtilesHeaderProblem.BAD_MAGIC to archive(1, magic = "PMTilez"),
            PmtilesHeaderProblem.BAD_MAGIC to ByteArray(4_000) { (it * 7).toByte() },
            PmtilesHeaderProblem.TOO_SHORT to archive(1, size = 126),
            PmtilesHeaderProblem.TOO_SHORT to "<html>not found</html>".toByteArray(),
            PmtilesHeaderProblem.TOO_SHORT to ByteArray(0),
        )
        for ((index, item) in broken.withIndex()) {
            val (problem, bytes) = item
            // An empty body's length cannot be told apart from an untold one by this server.
            if (bytes.isEmpty()) serveUntold("/broken$index", bytes) else serve("/broken$index", bytes)
            val file = remote("/broken$index", bytes, byteCount = null)
            assertEquals(problem, assertRefused(RegionalBasemapInstallProblem.BAD_ARCHIVE, served.copy(basemap = file)).headerProblem)
            assertEquals(problem, assertRefused(RegionalBasemapInstallProblem.BAD_ARCHIVE, served.copy(terrain = file)).headerProblem)
        }
    }

    @Test
    fun anAnswerOtherThan200_isRefused_aRedirectToo() {
        val served = mainEntry()
        serve("/elsewhere", basemapBytes)
        serve("/moved") {
            it.responseHeaders.add("Location", "http://127.0.0.1:${server.address.port}/elsewhere")
            it.sendResponseHeaders(302, -1)
        }
        serve("/half") { it.sendResponseHeaders(206, basemapBytes.size.toLong()); it.responseBody.write(basemapBytes) }
        serve("/busy") { it.sendResponseHeaders(503, -1) }
        for ((path, status) in listOf("/none" to 404, "/moved" to 302, "/half" to 206, "/busy" to 503)) {
            val file = remote(path, basemapBytes)
            assertEquals(status, assertRefused(RegionalBasemapInstallProblem.HTTP_STATUS, served.copy(basemap = file)).httpStatus)
            assertEquals(status, assertRefused(RegionalBasemapInstallProblem.HTTP_STATUS, served.copy(terrain = file)).httpStatus)
        }
        assertFalse("/elsewhere" in asked)
    }

    @Test
    fun aHostThatCannotBeReached_orBreaksOff_isTheNetworksFault() {
        val entry = RegionalBasemapFolderEntry(main, remote("/basemap", basemapBytes))
        assertRefused(RegionalBasemapInstallProblem.NETWORK, entry, RegionalBasemapPackInstaller(managedRoot, { throw IOException("no route") }))
        val breaksOff = RegionalBasemapPackInstaller(managedRoot, {
            val start = basemapBytes.copyOf(100).inputStream()
            val body = object : InputStream() {
                override fun read(): Int = start.read().also { if (it < 0) throw IOException("reset") }
            }
            RegionalBasemapResponse(200, basemapBytes.size.toLong(), body)
        })
        assertRefused(RegionalBasemapInstallProblem.NETWORK, entry, breaksOff)
    }

    @Test
    fun notAsManyBytesAsTold_isRefused() {
        val size = basemapBytes.size.toLong()
        val served = mainEntry()
        assertRefused(RegionalBasemapInstallProblem.WRONG_SIZE, served.copy(basemap = served.basemap.copy(byteCount = size + 1)))
        assertRefused(RegionalBasemapInstallProblem.WRONG_SIZE, served.copy(terrain = served.terrain!!.copy(byteCount = 1)))
        // The host tells none: found out as they come, and at the end.
        serveUntold("/untold", basemapBytes)
        for (told in listOf(size - 1, size + 1)) {
            assertRefused(RegionalBasemapInstallProblem.WRONG_SIZE, served.copy(basemap = remote("/untold", basemapBytes, told)))
        }
    }

    @Test
    fun pastTheLimit_itStopsEarly() {
        val limited = installer(maxFileBytes = 4_000)
        val served = mainEntry()
        // Told by the manifest, for either file: the host is not asked at all.
        assertRefused(RegionalBasemapInstallProblem.TOO_LARGE, served, limited)
        assertRefused(RegionalBasemapInstallProblem.TOO_LARGE, served.copy(basemap = served.terrain!!, terrain = served.basemap), limited)
        assertEquals(emptyList<String>(), asked)
        // Told by the host.
        assertRefused(RegionalBasemapInstallProblem.TOO_LARGE, served.copy(basemap = served.basemap.copy(byteCount = null)), limited)
        // Told by neither: a host that never ends is left soon after the limit.
        serve("/endless") {
            it.sendResponseHeaders(200, 0)
            while (true) it.responseBody.write(ByteArray(8_192))
        }
        installOld()
        val told = ArrayList<Long>()
        val onDisk = ArrayList<Long>()
        val endless = served.copy(basemap = remote("/endless", basemapBytes, byteCount = null))
        val result = installer(maxFileBytes = 200_000).installFolder(endless, onProgress = { bytes, _ ->
            told += bytes
            onDisk += file(main, "basemap.pmtiles.part").length()
        })
        assertEquals(RegionalBasemapInstallProblem.TOO_LARGE, failure(result).problem)
        assertTrue(told.isNotEmpty() && told.all { it <= 200_000 })
        assertEquals(told, onDisk)
        assertOldIsWhole("endless")
    }

    @Test
    fun taiwan_isRefused() {
        val manifest = RegionalBasemapManifest(listOf(mainEntry()))
        for (installer in listOf(installer(), RegionalBasemapPackInstaller(managedRoot))) {
            val result = installer.installMap(RegionalBasemapMap.TAIWAN, manifest, setOf(main))
            assertEquals(RegionalBasemapInstallProblem.BUNDLED_IN_APK, result.refusal)
            assertEquals(emptyList<RegionalBasemapFolderResult>(), result.folders)
            assertFalse(result.isMainInstalled)
            assertFalse(result.isComplete)
        }
        assertEquals(emptyList<String>(), asked)
        assertFalse(managedRoot.exists())
        assertEquals(RegionalPackStatus.BUNDLED, RegionalBasemapStorage.inspect(RegionalBasemapMap.TAIWAN, managedRoot).status)
    }

    @Test
    fun anEntryNotAllowed_writesNothing_andAsksNoHost() {
        val served = mainEntry()
        val plain = served.basemap.copy(url = "http://127.0.0.1:${server.address.port}/kansai/basemap")
        val refused = listOf("taiwan", "", ".", "..", "../kansai", "kansai/../../saves", "/kansai", "kansai/", "Kansai", "tokyo")
            .map { RegionalBasemapInstallProblem.UNKNOWN_FOLDER to served.copy(folder = BasemapPackFolder(it)) } + listOf(
            RegionalBasemapInstallProblem.URL_NOT_ALLOWED to served.copy(basemap = plain),
            RegionalBasemapInstallProblem.URL_NOT_ALLOWED to served.copy(terrain = plain),
            RegionalBasemapInstallProblem.URL_NOT_ALLOWED to served.copy(basemap = plain.copy(url = "file:///etc/hosts")),
            RegionalBasemapInstallProblem.URL_NOT_ALLOWED to served.copy(basemap = plain.copy(url = "https://maps.example/../basemap")),
            RegionalBasemapInstallProblem.BAD_ENTRY to served.copy(basemap = served.basemap.copy(sha256 = "")),
            RegionalBasemapInstallProblem.BAD_ENTRY to served.copy(terrain = served.terrain!!.copy(sha256 = "x".repeat(64))),
            RegionalBasemapInstallProblem.BAD_ENTRY to served.copy(basemap = served.basemap.copy(byteCount = 0)),
            RegionalBasemapInstallProblem.BAD_ENTRY to served.copy(folder = kyoto),
        )
        for ((problem, entry) in refused) {
            // Also as the app makes it, with nothing given but the folder.
            for (installer in listOf(installer(), RegionalBasemapPackInstaller(managedRoot))) {
                assertEquals("$entry", RegionalBasemapFolderResult.Failed(entry.folder, problem), installer.installFolder(entry))
            }
        }
        assertEquals(emptyList<String>(), asked)
        assertFalse(managedRoot.exists())
    }

    // MARK: Cancelled, and at once

    @Test
    fun cancelled_atAnyMoment_leavesTheOldMap_andNoUnfinishedFile() {
        val served = mainEntry()
        assertRefused(RegionalBasemapInstallProblem.CANCELLED, served, installer()) { true }
        assertEquals(emptyList<String>(), asked)
        // How often a whole install asks; then stopped at each of those moments.
        var moments = 0
        assertTrue(installer().installFolder(served, isCancelled = { moments++; false }) is RegionalBasemapFolderResult.Installed)
        managedRoot.deleteRecursively()
        assertTrue(moments >= 7)
        for (moment in 1..moments) {
            installOld()
            var count = 0
            val result = installer().installFolder(served, isCancelled = { ++count >= moment })
            assertEquals("$moment", RegionalBasemapFolderResult.Failed(main, RegionalBasemapInstallProblem.CANCELLED), result)
            assertOldIsWhole("$moment")
        }
    }

    private fun assertRefused(
        problem: RegionalBasemapInstallProblem,
        entry: RegionalBasemapFolderEntry,
        installer: RegionalBasemapPackInstaller,
        isCancelled: () -> Boolean,
    ) {
        assertEquals(problem, failure(installer.installFolder(entry, isCancelled)).problem)
        assertEquals(emptyList<String>(), filesThere())
    }

    @Test
    fun cancelledHalfway_thePartIsThere_andThenGone() {
        installOld()
        val large = archive(5, size = 1_000_000)
        serve("/large", large)
        var bytes = 0L
        var partWasThere = false
        val result = installer().installFolder(
            RegionalBasemapFolderEntry(main, remote("/large", large)),
            isCancelled = { bytes > 0L },
            onProgress = { now, _ ->
                bytes = now
                partWasThere = file(main, "basemap.pmtiles.part").length() == now
            },
        )
        assertEquals(RegionalBasemapInstallProblem.CANCELLED, failure(result).problem)
        assertTrue(partWasThere)
        assertTrue(bytes in 1L until large.size)
        assertOldIsWhole("halfway")
    }

    @Test
    fun oneFolder_isInstalledOnceAtATime_andAnotherMayBeBeside() {
        val held = CountDownLatch(1)
        val begun = CountDownLatch(1)
        serve("/slow") {
            it.sendResponseHeaders(200, basemapBytes.size.toLong())
            it.responseBody.write(basemapBytes, 0, 100)
            it.responseBody.flush()
            begun.countDown()
            held.await(20, TimeUnit.SECONDS)
            it.responseBody.write(basemapBytes, 100, basemapBytes.size - 100)
        }
        val quick = mainEntry()
        val slow = quick.copy(basemap = remote("/slow", basemapBytes))
        val first = serverThreads.submit<RegionalBasemapFolderResult> { installer().installFolder(slow) }
        try {
            assertTrue(begun.await(20, TimeUnit.SECONDS))
            // Another installer, and the folder by another path.
            val second = RegionalBasemapPackInstaller(File(managedRoot, "../mappacks"), transport).installFolder(quick)
            assertEquals(RegionalBasemapInstallProblem.ALREADY_INSTALLING, failure(second).problem)
            assertTrue(installer().installFolder(partEntry(kyoto, archive(4))) is RegionalBasemapFolderResult.Installed)
        } finally {
            held.countDown()
        }
        // The second did not take the first's files away.
        assertTrue(first.get(20, TimeUnit.SECONDS) is RegionalBasemapFolderResult.Installed)
        assertTrue(installer().installFolder(quick) is RegionalBasemapFolderResult.Installed)
        assertEquals(listOf("kansai-kyoto/basemap.pmtiles", "kansai/basemap.pmtiles", "kansai/terrain.pmtiles"), filesThere())
    }

    // MARK: The disk

    @Test
    fun whenTheBaseMapCannotTakeItsPlace_theOldHillsAreBack() {
        val served = mainEntry()
        // A folder where the base map goes: the rename after the hills' fails.
        val inTheWay = File(basemapOf(main), "x").apply { parentFile!!.mkdirs(); writeText("x") }
        assertEquals(RegionalBasemapInstallProblem.STORAGE, failure(installer().installFolder(served)).problem)
        assertEquals(listOf("kansai/basemap.pmtiles/x"), filesThere())
        terrainOf(main).writeBytes(oldTerrain)
        assertEquals(RegionalBasemapInstallProblem.STORAGE, failure(installer().installFolder(served)).problem)
        assertEquals(listOf("kansai/basemap.pmtiles/x", "kansai/terrain.pmtiles"), filesThere())
        assertArrayEquals(oldTerrain, terrainOf(main).readBytes())
        assertTrue(inTheWay.isFile)
    }

    @Test
    fun whenTheHillsCannotTakeTheirPlace_orThereIsNoFolder_theOldBaseMapStays() {
        val served = mainEntry()
        installOld()
        assertTrue(terrainOf(main).delete())
        File(terrainOf(main), "x").mkdirs()
        assertEquals(RegionalBasemapInstallProblem.STORAGE, failure(installer().installFolder(served)).problem)
        assertArrayEquals(oldBasemap, basemapOf(main).readBytes())
        assertEquals(listOf("kansai/basemap.pmtiles"), filesThere())

        val notAFolder = tempDir.newFile("file")
        assertEquals(
            RegionalBasemapInstallProblem.STORAGE,
            failure(RegionalBasemapPackInstaller(notAFolder, transport).installFolder(served)).problem,
        )
        assertEquals(0L, notAFolder.length())
    }

    @Test
    fun whatAKilledInstallLeft_isRemoved_andOtherFoldersAreNotTouched() {
        installOld()
        for (name in listOf("basemap.pmtiles.part", "terrain.pmtiles.part", "terrain.pmtiles.old.part", "checking.pmtiles")) {
            file(main, name).writeBytes(archive(7))
        }
        val beside = file(main, "notes.txt").apply { writeText("x") }
        val halfKyoto = file(kyoto, "basemap.pmtiles.part").apply { parentFile!!.mkdirs(); writeBytes(ByteArray(9)) }
        assertTrue(installer().installFolder(mainEntry()) is RegionalBasemapFolderResult.Installed)
        assertArrayEquals(basemapBytes, basemapOf(main).readBytes())
        assertEquals(
            listOf("kansai-kyoto/basemap.pmtiles.part", "kansai/basemap.pmtiles", "kansai/notes.txt", "kansai/terrain.pmtiles"),
            filesThere(),
        )
        assertEquals("x", beside.readText())
        assertEquals(9L, halfKyoto.length())
    }

    @Test
    fun aCleanupDuringADownload_failsIt_andTheOldMapStays() {
        installOld()
        val result = installer().installFolder(mainEntry(), onProgress = { _, _ -> MapPackStorageAdvisor.cleanupBasemapRemnants(managedRoot) })
        assertEquals(RegionalBasemapInstallProblem.STORAGE, failure(result).problem)
        assertOldIsWhole("cleaned up")
    }

    @Test
    fun aLinkWhereAPartGoes_isNotWrittenThrough() {
        val elsewhere = tempDir.newFile("elsewhere").apply { writeText("a save") }
        val part = file(main, "basemap.pmtiles.part").apply { parentFile!!.mkdirs() }
        Files.createSymbolicLink(part.toPath(), elsewhere.toPath())
        assertTrue(installer().installFolder(mainEntry()) is RegionalBasemapFolderResult.Installed)
        assertEquals("a save", elsewhere.readText())
        assertFalse(Files.isSymbolicLink(basemapOf(main).toPath()))
    }

    /** Held by its source: it needs nothing of Android, and has no way past `https`. */
    @Test
    fun theInstaller_isPlainKotlin() {
        val source = StringsAndWiringTestSources.source("RegionalBasemapPackInstaller.kt")
        assertFalse(Regex("""^import (android|kotlinx|okhttp|com\.)""", RegexOption.MULTILINE).containsMatchIn(source))
        assertFalse(source.contains("http://"))
    }
}
