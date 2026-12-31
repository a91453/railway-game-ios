package io.github.a91453.railwaygame

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Decision 1992: a region's pack and its anchors are fetched over HTTPS, checked,
 * and put in place whole or not at all. The app's own transport is run against a
 * server on this machine: only the address it connects to is changed, so every
 * entry here is an `https` one, as a player's is.
 */
class RegionalM3daPackInstallerTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private val packRoot: File by lazy { RegionalM3daPackLocator.packRoot(tempDir.root) }
    private val server = HttpServer.create(InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0)
    private val serverThreads = Executors.newCachedThreadPool()

    /** What was asked for: the path, and the headers that matter. */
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

    private val transport = HttpsPackTransport { url ->
        assertEquals("https", url.protocol)
        URL("http", "127.0.0.1", server.address.port, url.file).openConnection()
    }

    private fun installer(maxPackBytes: Long = RegionalM3daPackInstaller.MAX_PACK_BYTES) =
        RegionalM3daPackInstaller(packRoot, transport, maxPackBytes)

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun remote(path: String, bytes: ByteArray, byteCount: Long? = bytes.size.toLong()) =
        RegionalM3daRemoteFile("https://packs.example$path", sha256(bytes), byteCount)

    private val kansai = RegionalM3daPack.KANSAI
    private val packBytes = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 40, 60), M3daTestPacks.Mesh("set-n700s-head", 3, 3)))
    private val anchorsBytes = anchorsOf("osaka-castle")

    private fun anchorsOf(vararg names: String): ByteArray =
        names.joinToString(",", "[", "]") { """{"baseHeight":0,"latitude":34.6873729,"longitude":135.5258584,"name":"$it"}""" }.toByteArray()

    private fun entry(pack: ByteArray = packBytes, anchors: ByteArray? = anchorsBytes): RegionalM3daPackEntry {
        serve("/pack", pack)
        anchors?.let { serve("/anchors", it) }
        return RegionalM3daPackEntry(kansai, remote("/pack", pack), anchors?.let { remote("/anchors", it) })
    }

    private fun filesThere(): List<String> = packRoot.list().orEmpty().sorted()

    private fun failure(result: RegionalPackInstallResult) = result as RegionalPackInstallResult.Failed

    /** An older pack and anchors of Kansai's, whole. */
    private val oldPack = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 4, 6)))
    private val oldAnchors = anchorsOf("osaka-castle", "old-tower")

    private fun installOld() {
        packRoot.mkdirs()
        File(packRoot, "kansai_pack.m3da").writeBytes(oldPack)
        File(packRoot, "kansai_anchors.json").writeBytes(oldAnchors)
    }

    private fun assertOldIsWhole(why: String) {
        assertEquals(why, listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())
        assertArrayEquals(why, oldPack, File(packRoot, "kansai_pack.m3da").readBytes())
        assertArrayEquals(why, oldAnchors, File(packRoot, "kansai_anchors.json").readBytes())
        assertEquals(why, RegionalPackStatus.INSTALLED, RegionalM3daPackLocator.inspect(kansai, packRoot).status)
    }

    /** [entry] fails for [problem] with nothing installed, and again over an older pack, which stays as it was. */
    private fun assertRefused(
        problem: RegionalPackInstallProblem,
        entry: RegionalM3daPackEntry,
        installer: RegionalM3daPackInstaller = installer(),
    ): RegionalPackInstallResult.Failed {
        val first = failure(installer.install(entry))
        assertEquals(problem, first.problem)
        assertEquals(kansai, first.pack)
        assertEquals("$problem", emptyList<String>(), filesThere())
        installOld()
        assertEquals(first, installer.install(entry))
        assertOldIsWhole("$problem")
        packRoot.deleteRecursively()
        return first
    }

    // MARK: The manifest

    private val hash = "ab".repeat(32)

    private fun record(
        regionKey: String = "\"kyushu\"",
        url: String = "\"https://packs.example/kyushu.m3da\"",
        sha256: String = "\"$hash\"",
        more: String = "",
    ) = """{"regionKey":$regionKey,"url":$url,"sha256":$sha256$more}"""

    private fun parse(vararg records: String) = RegionalM3daManifest.parse("""{"version":1,"packs":[${records.joinToString(",")}]}""")!!.entries

    @Test
    fun aManifest_isRead() {
        val text = """
            {
              "version": 1,
              "generated": "2026-12-25",
              "packs": [
                {
                  "regionKey": "kyushu",
                  "url": "https:\/\/packs.example\/v3\/kyushu_pack.m3da",
                  "sha256": "${hash.uppercase()}",
                  "byteCount": 38197504,
                  "anchors": { "url": "https://packs.example/v3/kyushu_anchors.json?v=3", "sha256": "$hash", "byteCount": 15000 }
                },
                { "regionKey": "rovaniemi", "url": "https://packs.example:8443/r.m3da", "sha256": "$hash", "byteCount": null, "anchors": null }
              ]
            }
        """.trimIndent()
        val manifest = RegionalM3daManifest.parse(text)!!
        assertEquals(
            listOf(
                RegionalM3daPackEntry(
                    RegionalM3daPack.KYUSHU,
                    RegionalM3daRemoteFile("https://packs.example/v3/kyushu_pack.m3da", hash, 38_197_504),
                    RegionalM3daRemoteFile("https://packs.example/v3/kyushu_anchors.json?v=3", hash, 15_000),
                ),
                RegionalM3daPackEntry(RegionalM3daPack.ROVANIEMI, RegionalM3daRemoteFile("https://packs.example:8443/r.m3da", hash)),
            ),
            manifest.entries,
        )
        assertEquals(manifest.entries[1], manifest.entryFor(RegionalM3daPack.ROVANIEMI))
        assertNull(manifest.entryFor(kansai))
        assertEquals(emptyList<RegionalM3daPackEntry>(), parse())
    }

    @Test
    fun anEntryThatIsNotWhole_orOfARegionNotKnown_isLeftOut_andTheOthersKept() {
        val anchors = """"url":"https://packs.example/a.json","sha256":"$hash""""
        val bad = listOf(
            record(regionKey = "\"tokyo\""), record(regionKey = "\"Kyushu\""), record(regionKey = "\"../kyushu\""),
            record(regionKey = "\"\""), record(regionKey = "null"), record(regionKey = "7"),
            record(url = "null"), record(url = "5"), record(url = "\"\""),
            record(sha256 = "null"), record(sha256 = "\"\""), record(sha256 = "\"${hash.drop(1)}\""),
            record(sha256 = "\"${hash}00\""), record(sha256 = "\"${"zz".repeat(32)}\""), record(sha256 = "7"),
            record(more = ""","byteCount":0"""), record(more = ""","byteCount":-1"""), record(more = ""","byteCount":1.5"""),
            record(more = ""","byteCount":"9""""), record(more = ""","byteCount":99999999999999999999"""),
            record(more = ""","anchors":{}"""), record(more = ""","anchors":[]"""), record(more = ""","anchors":"x""""),
            record(more = ""","anchors":{"url":"https://packs.example/a.json"}"""),
            record(more = ""","anchors":{${anchors.replace("https", "http")}}"""),
            record(more = ""","anchors":{$anchors,"byteCount":0}"""),
            """{"url":"https://packs.example/k","sha256":"$hash"}""",
            """{"regionKey":"kyushu","sha256":"$hash"}""",
            """{"regionKey":"kyushu","url":"https://packs.example/k"}""",
            "null", "[]", "3", "\"kyushu\"",
        )
        for (item in bad) {
            assertEquals(item, listOf(RegionalM3daPack.HONG_KONG), parse(item, record(regionKey = "\"hongKong\"")).map { it.pack })
        }
        assertEquals(1, parse(record(more = ""","anchors":{$anchors}""")).size)
        // Of two for one region, the first.
        val twice = parse(record(), record(url = "\"https://packs.example/second.m3da\"")).single()
        assertEquals("https://packs.example/kyushu.m3da", twice.file.url)
    }

    @Test
    fun onlyAPlainHttpsAddress_isAllowed() {
        for (url in listOf(
            "https://packs.example/a.m3da",
            "HTTPS://packs.example/a.m3da",
            "https://packs.example:8443/x/a..b/a.m3da?v=1&n=..",
            "https://github.com/a91453/railway-game-ios/releases/download/v1/a.m3da",
            "https://objects.githubusercontent.com/github-production-release-asset/a.m3da",
            "https://release-assets.githubusercontent.com/a.m3da",
            "https://www.alongthelinegame.com/packs/a.m3da",
        )) {
            assertTrue(url, isAllowedPackUrl(url))
            assertEquals(url, 1, parse(record(url = "\"$url\"")).size)
        }
        for (url in listOf(
            "http://packs.example/a.m3da", "HTTP://packs.example/a.m3da", "file:///data/a.m3da", "ftp://packs.example/a", "content://a/b",
            "jar:https://packs.example/a.jar!/a", "//packs.example/a.m3da", "/a.m3da", "a.m3da", "", " ", "https:", "https://", "https:///a.m3da",
            "https:packs.example/a", "https://user:word@packs.example/a.m3da", "https://user@packs.example/a.m3da", "https://packs.example/a#b",
            "https://packs.example/../a.m3da", "https://packs.example/x/..", "https://packs.example/%2e%2e/a.m3da",
            "https://packs.example/x%2F..%2Fa.m3da", "https://packs.example/./a.m3da", "https://packs.example/a b", " https://packs.example/a",
            "https://packs.example/a\n", "https://packs.example\\a", "https://packs.example/圖", "https://packs.example:99999/a", "https://packs.example:0/a",
            "https://[2001:db8::1]/a.m3da",
        )) {
            assertFalse(url, isAllowedPackUrl(url))
            val escaped = StyleJson.write(url)
            assertEquals(url, 0, parse(record(url = escaped)).size)
        }
    }

    @Test
    fun privateLoopbackUntrustedAndSpoofedHosts_areRefused() {
        val malicious = listOf(
            // Localhost and reserved local domains.
            "https://localhost/a.m3da",
            "https://LOCALHOST/a.m3da",
            "https://localhost./a.m3da",
            "https://sub.localhost/a.m3da",
            "https://device.local/a.m3da",
            "https://metadata.google.internal/a.m3da",
            "https://router.home.arpa/a.m3da",
            // Loopback, private RFC 1918, link-local, unspecified, and obfuscated IPv4 literals.
            "https://127.0.0.1/a.m3da",
            "https://127.0.0.2/a.m3da",
            "https://127.255.255.254/a.m3da",
            "https://127.1/a.m3da",
            "https://0177.0.0.1/a.m3da",
            "https://0x7f.0.0.1/a.m3da",
            "https://0x7f000001/a.m3da",
            "https://2130706433/a.m3da",
            "https://0.0.0.0/a.m3da",
            "https://10.0.0.1/a.m3da",
            "https://10.255.255.254/a.m3da",
            "https://172.16.0.1/a.m3da",
            "https://172.31.255.254/a.m3da",
            "https://192.168.0.1/a.m3da",
            "https://192.168.1.100/a.m3da",
            "https://169.254.169.254/latest/meta-data/",
            "https://169.254.0.1/a.m3da",
            // IPv6 loopback, unspecified, ULA (fc00::/7), link-local (fe80::/10), IPv4-mapped, and raw public IPs.
            "https://[::1]/a.m3da",
            "https://[0:0:0:0:0:0:0:1]/a.m3da",
            "https://[::]/a.m3da",
            "https://[fc00::1]/a.m3da",
            "https://[fd12:3456:789a::1]/a.m3da",
            "https://[fe80::1]/a.m3da",
            "https://[fe80::1%25eth0]/a.m3da",
            "https://[febf::1]/a.m3da",
            "https://[::ffff:127.0.0.1]/a.m3da",
            "https://[::ffff:10.0.0.1]/a.m3da",
            "https://[::ffff:169.254.169.254]/a.m3da",
            "https://[::ffff:7f00:1]/a.m3da",
            "https://[2001:db8::1]/a.m3da",
            "https://8.8.8.8/a.m3da",
            // Userinfo `@` spoofing and percent-encoded authority tricks.
            "https://github.com@127.0.0.1/a.m3da",
            "https://github.com:443@evil.com/a.m3da",
            "https://@github.com/a.m3da",
            "https://github.com%40127.0.0.1/a.m3da",
            // Untrusted or lookalike domains outside the allowlist.
            "https://evil.com/a.m3da",
            "https://evil.example/a.m3da",
            "https://evilgithub.com/a.m3da",
            "https://github.com.evil.com/a.m3da",
            "https://objects.githubusercontent.com.evil.com/a.m3da",
            "https://github.com./a.m3da",
            "https://.github.com/a.m3da",
        )
        for (url in malicious) {
            assertFalse(url, isAllowedPackUrl(url))
            assertEquals(url, 0, parse(record(url = StyleJson.write(url))).size)
        }
        // Custom allowlist: permits its own public domains and still refuses private/loopback/IP hosts.
        val custom = setOf("trusted.org", "localhost", "127.0.0.1", "169.254.169.254", "[::1]")
        assertTrue(isAllowedPackUrl("https://trusted.org/a.m3da", custom))
        assertTrue(isAllowedPackUrl("https://cdn.trusted.org/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://eviltrusted.org/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://github.com/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://localhost/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://127.0.0.1/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://169.254.169.254/a.m3da", custom))
        assertFalse(isAllowedPackUrl("https://[::1]/a.m3da", custom))
    }

    @Test
    fun textThatIsNotAManifest_isNone_andNeverThrows() {
        for (text in listOf(
            "", "  ", "null", "[]", "3", "{}", "{", "not json", """{"version":1}""", """{"packs":[]}""", """{"version":1,"packs":{}}""",
            """{"version":2,"packs":[]}""", """{"version":"1","packs":[]}""", """{"version":1,"packs":[]} x""",
            "[".repeat(200_000), """{"version":1,"packs":""" + "[".repeat(200_000), "{\"packs\":".repeat(100_000),
            """{"version":1,"packs":[]}""" + " ".repeat(1 shl 20),
        )) {
            assertNull(text.take(40), RegionalM3daManifest.parse(text))
        }
    }

    // MARK: A whole install

    @Test
    fun aPackAndItsAnchors_areInstalled_andTheMapReadsThem() {
        val served = entry()
        val manifest = RegionalM3daManifest.parse(
            """{"version":1,"packs":[{"regionKey":"kansai","url":"${served.file.url}","sha256":"${served.file.sha256.uppercase()}","byteCount":${packBytes.size},
                "anchors":{"url":"${served.anchors!!.url}","sha256":"${served.anchors.sha256}"}}]}""",
        )!!
        assertEquals(RegionalPackStatus.NOT_INSTALLED, RegionalM3daPackLocator.inspect(kansai, packRoot).status)

        val file = File(packRoot, "kansai_pack.m3da")
        assertEquals(RegionalPackInstallResult.Installed(kansai, file, 1), installer().install(manifest.entryFor(kansai)!!))
        assertEquals(listOf("/pack", "/anchors"), asked)
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())
        assertArrayEquals(packBytes, file.readBytes())

        val inspection = RegionalM3daPackLocator.inspect(packRoot).single { it.pack == kansai }
        assertEquals(RegionalPackInspection(kansai, RegionalPackStatus.INSTALLED, packBytes.size.toLong(), 0L), inspection)
        assertEquals(file, RegionalM3daPackLocator.resolveReadablePackFile(kansai, packRoot))
        val source = RegionalM3daRuntimeResolver.sourceFor(kansai, packRoot)
        val landmarks = loadRegionalLandmarkPack(source)!!
        assertEquals(listOf("osaka-castle"), landmarks.anchors.map { it.name })
        assertEquals(20, landmarks.meshTriangles["osaka-castle"])
        assertEquals(60, landmarks.loadMeshes(setOf("osaka-castle")).getValue("osaka-castle").indexCount)
        assertNotNull(RegionalM3daRuntimeResolver.loadTrainMeshes(source))
        // Nothing is left for a cleanup.
        assertEquals(CleanupResult(0, 0L, 0), MapPackStorageAdvisor.cleanupRemnants(packRoot))
    }

    @Test
    fun aNewerPack_takesTheOldOnesPlace_andOneWithoutAnchorsTakesThemAway() {
        installOld()
        val served = entry()
        assertEquals(1, (installer().install(served) as RegionalPackInstallResult.Installed).landmarkCount)
        assertArrayEquals(packBytes, File(packRoot, "kansai_pack.m3da").readBytes())
        assertArrayEquals(anchorsBytes, File(packRoot, "kansai_anchors.json").readBytes())
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())

        // As on a first install: its trains, and no landmark of the pack before it.
        val file = File(packRoot, "kansai_pack.m3da")
        assertEquals(RegionalPackInstallResult.Installed(kansai, file, 0), installer().install(served.copy(anchors = null)))
        assertEquals(listOf("kansai_pack.m3da"), filesThere())
        assertNull(loadRegionalLandmarkPack(RegionalM3daRuntimeResolver.sourceFor(kansai, packRoot)))
    }

    @Test
    fun whatOtherRegionsHave_isNotTouched() {
        installOld()
        val hongKong = File(packRoot, "hongKong_pack.m3da").apply { writeBytes(packBytes) }
        val halfRovaniemi = File(packRoot, "rovaniemi_pack.m3da.part").apply { writeBytes(ByteArray(9)) }
        val beside = File(packRoot, "notes.txt").apply { writeText("x") }
        assertTrue(installer().install(entry()) is RegionalPackInstallResult.Installed)
        assertArrayEquals(packBytes, hongKong.readBytes())
        assertEquals(9L, halfRovaniemi.length())
        assertEquals("x", beside.readText())
    }

    @Test
    fun progress_isOfBothFilesTogether_andOnlyGrows() {
        // More than one buffer.
        val large = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 9_000, 60)))
        val served = entry(large)
        val total = (large.size + anchorsBytes.size).toLong()
        val told = ArrayList<Pair<Long, Long>>()
        assertTrue(installer().install(served, onProgress = { bytes, all -> told += bytes to all }) is RegionalPackInstallResult.Installed)
        assertTrue("${told.size}", told.size > 2)
        assertEquals(total to total, told.last())
        assertTrue(told.all { it.second == total })
        assertTrue(told.zipWithNext().all { (a, b) -> a.first < b.first })

        // Neither the manifest nor the host says how large the pack is.
        serveUntold("/untold", large)
        told.clear()
        val untold = served.copy(file = remote("/untold", large, byteCount = null))
        assertTrue(installer().install(untold, onProgress = { bytes, all -> told += bytes to all }) is RegionalPackInstallResult.Installed)
        assertTrue(told.first().second < 0L)
        assertEquals(total to total, told.last())
    }

    @Test
    fun theHostIsAskedForTheFilesOwnBytes_andNotToldTheDevice() {
        val headers = CopyOnWriteArrayList<String?>()
        serve("/pack") {
            headers += it.requestMethod
            headers += it.requestHeaders.getFirst("Accept-Encoding")
            headers += it.requestHeaders.getFirst("User-Agent")
            it.sendResponseHeaders(200, packBytes.size.toLong())
            it.responseBody.write(packBytes)
        }
        assertTrue(installer().install(RegionalM3daPackEntry(kansai, remote("/pack", packBytes))) is RegionalPackInstallResult.Installed)
        assertEquals(listOf("GET", "identity", "AlongTheLine"), headers)
    }

    // MARK: What is refused

    @Test
    fun wrongBytes_areRefused_andTheOldPackStays() {
        val served = entry()
        val other = sha256(oldPack)
        assertRefused(RegionalPackInstallProblem.WRONG_SHA256, served.copy(file = served.file.copy(sha256 = other)))
        assertRefused(RegionalPackInstallProblem.WRONG_SHA256, served.copy(anchors = served.anchors!!.copy(sha256 = other)))
    }

    @Test
    fun aBrokenPack_isRefused_thoughItsSha256IsRight() {
        val broken = listOf(
            M3daHeaderProblem.BAD_MAGIC to "<html>not found</html>".toByteArray(),
            M3daHeaderProblem.TOO_SHORT to packBytes.copyOf(8),
            M3daHeaderProblem.BAD_VERSION to M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), version = 3),
            M3daHeaderProblem.NO_MESHES to M3daTestPacks.encode(emptyList()),
            M3daHeaderProblem.TRUNCATED to packBytes.copyOf(packBytes.size - 1),
            M3daHeaderProblem.TRAILING_BYTES to packBytes + ByteArray(4),
        )
        for ((problem, bytes) in broken) {
            serve("/$problem", bytes)
            val failed = assertRefused(RegionalPackInstallProblem.BAD_PACK, RegionalM3daPackEntry(kansai, remote("/$problem", bytes)))
            assertEquals(problem, failed.headerProblem)
        }
    }

    @Test
    fun anchorsWithNoLandmark_areRefused_andThePackWithThem() {
        val served = entry()
        for ((index, text) in listOf("[]", "{}", "[", """[{"name":"x"}]""", "[".repeat(200_000)).withIndex()) {
            serve("/bad$index", text.toByteArray())
            assertRefused(RegionalPackInstallProblem.BAD_ANCHORS, served.copy(anchors = remote("/bad$index", text.toByteArray())))
        }
    }

    @Test
    fun anAnswerOtherThan200_isRefused_aRedirectToo() {
        val served = entry()
        serve("/moved") {
            it.responseHeaders.add("Location", "http://127.0.0.1:${server.address.port}/pack")
            it.sendResponseHeaders(302, -1)
        }
        serve("/half") { it.sendResponseHeaders(206, packBytes.size.toLong()); it.responseBody.write(packBytes) }
        serve("/busy") { it.sendResponseHeaders(503, -1) }
        for ((path, status) in listOf("/none" to 404, "/moved" to 302, "/half" to 206, "/busy" to 503)) {
            val file = remote(path, packBytes)
            assertEquals(status, assertRefused(RegionalPackInstallProblem.HTTP_STATUS, served.copy(file = file)).httpStatus)
            assertEquals(status, assertRefused(RegionalPackInstallProblem.HTTP_STATUS, served.copy(anchors = file)).httpStatus)
        }
    }

    @Test
    fun aHostThatCannotBeReached_orBreaksOff_isTheNetworksFault() {
        val none = RegionalM3daPackInstaller(packRoot, { throw IOException("no route") })
        assertRefused(RegionalPackInstallProblem.NETWORK, entry(), none)
        val breaksOff = RegionalM3daPackInstaller(packRoot, {
            val start = packBytes.copyOf(100).inputStream()
            val body = object : InputStream() {
                override fun read(): Int = start.read().also { if (it < 0) throw IOException("reset") }
            }
            PackHttpResponse(200, packBytes.size.toLong(), body)
        })
        assertRefused(RegionalPackInstallProblem.NETWORK, RegionalM3daPackEntry(kansai, remote("/pack", packBytes)), breaksOff)
    }

    @Test
    fun notAsManyBytesAsTold_isRefused() {
        val size = packBytes.size.toLong()
        // The host's own count already differs: its bytes are not read.
        val served = entry()
        assertRefused(RegionalPackInstallProblem.WRONG_SIZE, served.copy(file = served.file.copy(byteCount = size + 1)))
        assertRefused(RegionalPackInstallProblem.WRONG_SIZE, served.copy(anchors = served.anchors!!.copy(byteCount = 1)))
        // The host tells none: found out as they come, and at the end.
        serveUntold("/untold", packBytes)
        for (told in listOf(size - 1, size + 1)) {
            assertRefused(RegionalPackInstallProblem.WRONG_SIZE, served.copy(file = remote("/untold", packBytes, told)))
        }
    }

    @Test
    fun pastTheLimit_itStopsEarly() {
        val limited = installer(maxPackBytes = 1_000)
        assertTrue(packBytes.size > 1_000)
        // Told by the manifest: the host is not asked at all.
        assertRefused(RegionalPackInstallProblem.TOO_LARGE, entry(), limited)
        assertEquals(emptyList<String>(), asked)
        // Told by the host.
        assertRefused(RegionalPackInstallProblem.TOO_LARGE, RegionalM3daPackEntry(kansai, remote("/pack", packBytes, byteCount = null)), limited)
        // Told by neither: a host that never ends is left soon after the limit.
        serve("/endless") {
            it.sendResponseHeaders(200, 0)
            while (true) it.responseBody.write(ByteArray(8_192))
        }
        val told = ArrayList<Long>()
        val endless = RegionalM3daPackEntry(kansai, remote("/endless", packBytes, byteCount = null))
        val result = installer(maxPackBytes = 200_000).install(endless, onProgress = { bytes, _ -> told += bytes })
        assertEquals(RegionalPackInstallProblem.TOO_LARGE, failure(result).problem)
        assertTrue(told.isNotEmpty() && told.all { it <= 200_000 })
        assertEquals(emptyList<String>(), filesThere())
        // And an anchors file is held to what the map reads of one.
        val long = " ".repeat(MAX_ANCHORS_FILE_BYTES.toInt()).toByteArray() + anchorsBytes
        serve("/long", long)
        val anchors = RegionalM3daPackEntry(kansai, remote("/pack", packBytes), remote("/long", long, byteCount = null))
        assertRefused(RegionalPackInstallProblem.TOO_LARGE, anchors)
    }

    /** A whole pack of [byteCount] bytes, one mesh of zeros, which is never all in memory. */
    private class LargePack(val byteCount: Long) {
        private val head: ByteArray
        private val rest: Long

        init {
            val empty = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 0, 0)))
            rest = byteCount - empty.size
            require(rest > 0 && rest % 4 == 0L)
            // The last two numbers are how many vertices (36 bytes each) and indices (4) there are.
            head = ByteBuffer.wrap(empty).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(empty.size - 8, (rest / 36).toInt()).putInt(empty.size - 4, (rest % 36 / 4).toInt()).array()
        }

        fun write(piece: (ByteArray, Int) -> Unit) {
            piece(head, head.size)
            val zeros = ByteArray(1 shl 16)
            var left = rest
            while (left > 0) {
                val count = minOf(left, zeros.size.toLong()).toInt()
                piece(zeros, count)
                left -= count
            }
        }

        val sha256: String
            get() = MessageDigest.getInstance("SHA-256").also { digest -> write { bytes, count -> digest.update(bytes, 0, count) } }
                .digest().joinToString("") { "%02x".format(it) }
    }

    /** Decision 2406: the packs as large as the real ones were refused while the limit was 50 MiB. */
    @Test
    fun packsAsLargeAsTheRealOnes_areInstalled() {
        val mebibyte = 1L shl 20
        assertEquals(128 * mebibyte, RegionalM3daPackInstaller.MAX_PACK_BYTES)
        assertTrue("Play's most for one asset pack", RegionalM3daPackInstaller.MAX_PACK_BYTES < 512_000_000L)
        // The encoder's own budget, read from the Swift test: whatever it lets out can be installed.
        val swift = StringsAndWiringTestSources.repositoryFile("Tests/GamePresentationStandaloneTests/AndroidScene3DRegionalPacksTests.swift").readText()
        val budget = Regex("budgetBytes = (\\d+) \\* 1024 \\* 1024").find(swift)!!.groupValues[1].toLong() * mebibyte
        assertTrue(budget < RegionalM3daPackInstaller.MAX_PACK_BYTES)

        for ((pack, tenths) in listOf(RegionalM3daPack.HONG_KONG to 515L, RegionalM3daPack.KANSAI to 579L, RegionalM3daPack.KYUSHU to 696L)) {
            val large = LargePack(tenths * mebibyte / 10 / 4 * 4)
            assertTrue(large.byteCount > 50 * mebibyte)
            val path = "/large-${pack.regionKey}"
            serve(path) {
                it.sendResponseHeaders(200, large.byteCount)
                large.write { bytes, count -> it.responseBody.write(bytes, 0, count) }
            }
            var told = 0L
            // As the app makes it: with the limit it has when none is given.
            val result = RegionalM3daPackInstaller(packRoot, transport).install(
                RegionalM3daPackEntry(pack, RegionalM3daRemoteFile("https://packs.example$path", large.sha256, large.byteCount)),
                onProgress = { bytes, _ -> told = bytes },
            )
            assertTrue("$result", result is RegionalPackInstallResult.Installed)
            assertEquals(large.byteCount, told)
            assertEquals(large.byteCount, File(packRoot, pack.fileName).length())
            assertEquals(RegionalPackStatus.INSTALLED, RegionalM3daPackLocator.inspect(pack, packRoot).status)
            assertTrue(File(packRoot, pack.fileName).delete())
        }
        // One byte past the limit is still refused, and its host not asked.
        asked.clear()
        val past = RegionalM3daRemoteFile("https://packs.example/past", sha256(packBytes), RegionalM3daPackInstaller.MAX_PACK_BYTES + 1)
        assertRefused(RegionalPackInstallProblem.TOO_LARGE, RegionalM3daPackEntry(kansai, past))
        assertEquals(emptyList<String>(), asked)
    }

    @Test
    fun taipeisPack_andAnEntryNotAllowed_writeNothing_andAskNoHost() {
        val served = entry()
        val plain = served.file.copy(url = "http://packs.example/pack")
        val refused = listOf(
            RegionalPackInstallProblem.BUNDLED_IN_APK to served.copy(pack = RegionalM3daPack.TAIPEI),
            RegionalPackInstallProblem.URL_NOT_ALLOWED to served.copy(file = plain),
            RegionalPackInstallProblem.URL_NOT_ALLOWED to served.copy(anchors = plain),
            RegionalPackInstallProblem.URL_NOT_ALLOWED to served.copy(file = served.file.copy(url = "file:///etc/hosts")),
            RegionalPackInstallProblem.URL_NOT_ALLOWED to served.copy(file = served.file.copy(url = "https://packs.example/../pack")),
            RegionalPackInstallProblem.BAD_ENTRY to served.copy(file = served.file.copy(sha256 = "")),
            RegionalPackInstallProblem.BAD_ENTRY to served.copy(anchors = served.anchors!!.copy(sha256 = "x".repeat(64))),
            RegionalPackInstallProblem.BAD_ENTRY to served.copy(file = served.file.copy(byteCount = 0)),
        )
        for ((problem, entry) in refused) {
            // Also as the app makes it, with nothing given but the folder.
            for (installer in listOf(installer(), RegionalM3daPackInstaller(packRoot))) {
                assertEquals(problem, failure(installer.install(entry)).problem)
                assertFalse("$problem", packRoot.exists())
            }
        }
        assertEquals(emptyList<String>(), asked)
    }

    // MARK: Cancelled, killed, and two at once

    @Test
    fun cancelled_itStops_andLeavesNoPart() {
        installOld()
        val large = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("osaka-castle", 9_000, 60)))
        val served = entry(large)
        var bytesSoFar = 0L
        var partBytes = 0L
        val midway = installer().install(served, isCancelled = { bytesSoFar > 0L }, onProgress = { bytes, _ ->
            bytesSoFar = bytes
            partBytes = File(packRoot, kansai.partFileName).length()
        })
        assertEquals(RegionalPackInstallProblem.CANCELLED, failure(midway).problem)
        // It was under way, and in the .part the storage tab knows.
        assertTrue(bytesSoFar in 1L until large.size)
        assertEquals(bytesSoFar, partBytes)
        assertOldIsWhole("midway")
        assertEquals(listOf("/pack"), asked)

        // Before it begins, and after both files are there but not yet in place.
        assertEquals(RegionalPackInstallProblem.CANCELLED, failure(installer().install(served, isCancelled = { true })).problem)
        val all = (large.size + anchorsBytes.size).toLong()
        var last = 0L
        val atTheEnd = installer().install(served, isCancelled = { last == all }, onProgress = { bytes, _ -> last = bytes })
        assertEquals(RegionalPackInstallProblem.CANCELLED, failure(atTheEnd).problem)
        assertOldIsWhole("at the end")
        // And once more, not cancelled.
        assertTrue(installer().install(served) is RegionalPackInstallResult.Installed)
        assertArrayEquals(large, File(packRoot, "kansai_pack.m3da").readBytes())
    }

    @Test
    fun aCallerThatThrows_leavesNoPart_andMayInstallAgain() {
        val served = entry()
        val thrown = runCatching { installer().install(served, onProgress = { _, _ -> error("closed") }) }.exceptionOrNull()
        assertEquals("closed", thrown?.message)
        assertEquals(emptyList<String>(), filesThere())
        assertTrue(installer().install(served) is RegionalPackInstallResult.Installed)
    }

    @Test
    fun whatAKilledDownloadLeft_isNotInstalled_andIsGoneAfterTheNext() {
        packRoot.mkdirs()
        val left = listOf("kansai_pack.m3da.part", "kansai_anchors.json.part", "kansai_anchors.json.old.part").map { File(packRoot, it) }
        left.forEach { it.writeBytes(ByteArray(500_000)) }
        assertEquals(RegionalPackStatus.PARTIAL, RegionalM3daPackLocator.inspect(kansai, packRoot).status)
        // The storage tab's cleanup takes them all...
        assertEquals(CleanupResult(3, 1_500_000L, 0), MapPackStorageAdvisor.cleanupRemnants(packRoot))
        // ...and so does the next install, whatever its end.
        left.forEach { it.writeBytes(ByteArray(500_000)) }
        val served = entry()
        assertTrue(installer().install(served) is RegionalPackInstallResult.Installed)
        assertArrayEquals(packBytes, File(packRoot, "kansai_pack.m3da").readBytes())
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())
    }

    @Test
    fun aCleanupDuringADownload_failsIt_andTheOldPackStays() {
        installOld()
        val result = installer().install(entry(anchors = null), onProgress = { _, _ -> MapPackStorageAdvisor.cleanupRemnants(packRoot) })
        assertEquals(RegionalPackInstallProblem.BAD_PACK, failure(result).problem)
        assertEquals(M3daHeaderProblem.MISSING, failure(result).headerProblem)
        assertOldIsWhole("cleaned up")
    }

    @Test
    fun oneRegion_isInstalledOnceAtATime_andAnotherMayBeBeside() {
        val held = CountDownLatch(1)
        val begun = CountDownLatch(1)
        serve("/slow") {
            it.sendResponseHeaders(200, packBytes.size.toLong())
            it.responseBody.write(packBytes, 0, 100)
            it.responseBody.flush()
            begun.countDown()
            held.await(20, TimeUnit.SECONDS)
            it.responseBody.write(packBytes, 100, packBytes.size - 100)
        }
        val quick = entry()
        val slow = quick.copy(file = remote("/slow", packBytes))
        val first = serverThreads.submit<RegionalPackInstallResult> { installer().install(slow) }
        try {
            assertTrue(begun.await(20, TimeUnit.SECONDS))
            // Another installer, and the folder by another path.
            val second = RegionalM3daPackInstaller(File(packRoot, "../scene3d"), transport).install(quick)
            assertEquals(RegionalPackInstallProblem.ALREADY_INSTALLING, failure(second).problem)
            assertTrue(installer().install(quick.copy(pack = RegionalM3daPack.HONG_KONG)) is RegionalPackInstallResult.Installed)
        } finally {
            held.countDown()
        }
        // The second did not take the first's files away.
        assertTrue(first.get(20, TimeUnit.SECONDS) is RegionalPackInstallResult.Installed)
        assertTrue(installer().install(quick) is RegionalPackInstallResult.Installed)
        assertEquals(
            listOf("hongKong_anchors.json", "hongKong_pack.m3da", "kansai_anchors.json", "kansai_pack.m3da"),
            filesThere(),
        )
    }

    // MARK: The disk

    @Test
    fun whenThePackCannotTakeItsPlace_theOldAnchorsAreBack() {
        val served = entry()
        // A folder where the pack goes: the rename after the anchors' fails.
        val inTheWay = File(packRoot, "kansai_pack.m3da/x").apply { parentFile!!.mkdirs(); writeText("x") }
        assertEquals(RegionalPackInstallProblem.STORAGE, failure(installer().install(served)).problem)
        assertEquals(listOf("kansai_pack.m3da"), filesThere())
        File(packRoot, "kansai_anchors.json").writeBytes(oldAnchors)
        assertEquals(RegionalPackInstallProblem.STORAGE, failure(installer().install(served)).problem)
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())
        assertArrayEquals(oldAnchors, File(packRoot, "kansai_anchors.json").readBytes())
        assertTrue(inTheWay.isFile)
    }

    @Test
    fun whenTheAnchorsCannotTakeTheirPlace_orThereIsNoFolder_theOldPackStays() {
        val served = entry()
        installOld()
        assertTrue(File(packRoot, "kansai_anchors.json").delete())
        File(packRoot, "kansai_anchors.json/x").mkdirs()
        assertEquals(RegionalPackInstallProblem.STORAGE, failure(installer().install(served)).problem)
        assertArrayEquals(oldPack, File(packRoot, "kansai_pack.m3da").readBytes())
        assertEquals(listOf("kansai_anchors.json", "kansai_pack.m3da"), filesThere())

        val notAFolder = tempDir.newFile("file")
        assertEquals(RegionalPackInstallProblem.STORAGE, failure(RegionalM3daPackInstaller(notAFolder, transport).install(served)).problem)
        assertEquals(0L, notAFolder.length())
    }

    @Test
    fun aLinkWhereAPartGoes_isNotWrittenThrough() {
        packRoot.mkdirs()
        val elsewhere = tempDir.newFile("elsewhere").apply { writeText("a save") }
        Files.createSymbolicLink(File(packRoot, kansai.partFileName).toPath(), elsewhere.toPath())
        assertTrue(installer().install(entry()) is RegionalPackInstallResult.Installed)
        assertEquals("a save", elsewhere.readText())
        assertFalse(Files.isSymbolicLink(File(packRoot, "kansai_pack.m3da").toPath()))
    }

    /** Held by its source: it needs nothing of Android, and has no way past `https`. */
    @Test
    fun theInstaller_isPlainKotlin() {
        val source = StringsAndWiringTestSources.source("RegionalM3daPackInstaller.kt")
        assertFalse(Regex("""^import (android|kotlinx|okhttp|com\.)""", RegexOption.MULTILINE).containsMatchIn(source))
        assertFalse(source.contains("http://"))
    }
}
