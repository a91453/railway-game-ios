package io.github.a91453.railwaygame

import java.io.File
import java.net.URLDecoder
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Decision 2012: an open 2D map follows the base maps that come to the disk
 * and leave it. Its style's key is [RegionalBasemapPackLocator.resolveLive]'s
 * answer: an equal one draws nothing again. That a download moves the token
 * itself is [MapPackDownloadHubTest]'s.
 */
class BasemapLiveReloadTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val root: File by lazy { temp.newFolder("map packs") }

    private fun put(path: String, seed: Int = 0, size: Int = 200, time: Long = 1_766_000_000_000): File = File(root, path).also { file ->
        file.parentFile!!.mkdirs()
        file.writeBytes(ByteArray(size) { seed.toByte() }.also { "PMTiles".toByteArray().copyInto(it); it[7] = 3 })
        assertTrue(file.setLastModified(time))
    }

    private fun live(regionId: String? = "jp-kansai") = RegionalBasemapPackLocator.resolveLive(regionId, root)

    /** The path MapLibre reads: it percent-decodes the address. */
    private fun pathOf(url: String) = URLDecoder.decode(url.removePrefix("pmtiles://file://").replace("+", "%2B"), "UTF-8")

    @Test
    fun whatComesAndGoes_changesTheKey() {
        assertTrue(live().isBundledTaiwan)
        val main = put("kansai/basemap.pmtiles")
        val installed = live()
        assertFalse(installed.isBundledTaiwan)
        assertEquals(main.canonicalPath, pathOf(installed.basemapUrl))
        // A prefecture more, then the hills, then the prefecture gone again.
        val kyoto = put("kansai-kyoto/basemap.pmtiles")
        val withPart = live()
        assertNotEquals(installed, withPart)
        assertEquals(listOf(kyoto.canonicalPath), withPart.partUrls.map(::pathOf))
        put("kansai/terrain.pmtiles")
        assertNotEquals(withPart, live())
        assertTrue(File(root, "kansai/terrain.pmtiles").delete() && kyoto.delete())
        assertEquals(installed, live())
        // The map itself gone, or damaged: the tiles in the app.
        main.writeBytes(ByteArray(300))
        assertEquals(ResolvedBasemapSources("jp-kansai"), live())
        assertTrue(main.delete())
        assertEquals(ResolvedBasemapSources("jp-kansai"), live())
    }

    @Test
    fun anotherMapsFiles_andFilesNotWhole_changeNothing() {
        put("kansai/basemap.pmtiles")
        val before = live()
        val taiwan = live("taiwan")
        put("hongkong/basemap.pmtiles")
        put("fukuoka-saga/basemap.pmtiles")
        put("kansai-nara/basemap.pmtiles.part")
        put("kansai-shiga/basemap.pmtiles").writeBytes(ByteArray(300))
        assertEquals(before, live())
        assertEquals(taiwan, live("taiwan"))
        assertTrue(live("taiwan").isBundledTaiwan && live(null).isBundledTaiwan)
        assertTrue(RegionalBasemapPackLocator.resolveLive("jp-kansai", null).isBundledTaiwan)
    }

    @Test
    fun aFilePutInAnothersPlace_hasAnotherAddress_ofTheSamePath() {
        val file = put("kansai/basemap.pmtiles")
        val first = live().basemapUrl
        assertEquals(first, live().basemapUrl)
        val seen = mutableSetOf(first)
        // Newer, larger, and both: MapLibre keeps an index by its address for good.
        for ((time, size) in listOf(1_766_000_000_001 to 200, 1_766_000_000_000 to 201, 1_766_000_009_000 to 5_000)) {
            put("kansai/basemap.pmtiles", seed = 1, size = size, time = time)
            val url = live().basemapUrl
            assertTrue("$time $size", seen.add(url))
            assertEquals(file.canonicalPath, pathOf(url))
            assertTrue(url, url.startsWith("pmtiles://file:///"))
            assertFalse(url, url.contains(' '))
        }
        // Many versions of a file have as many addresses, whatever its path is written with.
        val odd = put("香港 100%/a b.pmtiles")
        val addresses = (0 until 2_000).map {
            assertTrue(odd.setLastModified(1_766_000_000_000 + it * 1_000L))
            RegionalBasemapPackLocator.pmtilesVersionUrl(odd)
        }
        assertEquals(2_000, addresses.toSet().size)
        assertTrue(addresses.all { pathOf(it) == odd.canonicalPath })
        // A file that is not there still has one.
        assertEquals(File(root, "none.pmtiles").canonicalPath, pathOf(RegionalBasemapPackLocator.pmtilesVersionUrl(File(root, "none.pmtiles"))))
    }

    @Test
    fun theOverviewsFiles_areTheMapsOwn_mainFirst() {
        fun files(id: String?) = RegionalBasemapPackLocator.basemapFiles(id, root).map { it.relativeTo(root).invariantSeparatorsPath }
        put("kansai-kyoto/basemap.pmtiles")
        put("kansai-hyogo/basemap.pmtiles")
        assertEquals("parts alone are most of the map missing", emptyList<String>(), files("jp-kansai"))
        put("kansai/basemap.pmtiles")
        put("kansai-nara/basemap.pmtiles").writeBytes(ByteArray(300))
        assertEquals(listOf("kansai/basemap.pmtiles", "kansai-hyogo/basemap.pmtiles", "kansai-kyoto/basemap.pmtiles"), files("jp-kansai"))
        for (id in listOf("taiwan", "hongKong", "elsewhere", null)) assertEquals("$id", emptyList<String>(), files(id))
        assertEquals(emptyList<File>(), RegionalBasemapPackLocator.basemapFiles("jp-kansai", null))
    }

    @Test
    fun aCleanup_movesTheMapsAndTheStorageTabsTokens_andNotThe3DMaps() {
        val scope = CoroutineScope(SupervisorJob())
        try {
            // Even where nothing can be downloaded.
            val hub = MapPackDownloadHub(temp.newFolder(), root, scope)
            fun tokens() = Triple(hub.scene3DReloadToken.value, hub.basemapReloadToken.value, hub.storageRefreshToken.value)
            assertEquals(Triple(0, 0, 0), tokens())
            hub.basemapFilesRemoved()
            hub.basemapFilesRemoved()
            assertEquals(Triple(0, 2, 2), tokens())
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun theMapIsFramedOnceForARegion_andAStyleSetAgainLeavesTheCamera() {
        val framing = TrainMapFraming()
        assertTrue("a map of no region is framed too", framing.isDue(null))
        assertFalse(framing.isDue(null))
        assertTrue(framing.isDue("jp-kansai"))
        repeat(3) { assertFalse(framing.isDue("jp-kansai")) }
        assertTrue(framing.isDue("taiwan"))
        assertTrue(framing.isDue("jp-kansai"))
    }

    @Test
    fun theTokenReachesTheOpenMap() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("val basemapReloadToken = packDownloadHub?.basemapReloadToken?."))
        val call = screen.substring(screen.indexOf("                    TrainMap(\n"), screen.indexOf("CurrentPlace2DHudSlot(currentPlace, hudSecondRowWidth, activePanel"))
        assertTrue(call.contains("basemapReloadToken = basemapReloadToken,"))
        // The cleanup says so only when a file is gone, and whether or not anything can be downloaded.
        val cleanup = screen.substring(screen.indexOf("val onCleanup: () -> Unit"), screen.indexOf("content(SettingsStorageState("))
        val told = cleanup.indexOf("if (basemapResult != null && basemapResult.deletedCount > 0) packDownloadHub?.basemapFilesRemoved()")
        assertTrue(told > cleanup.indexOf("cleanupBasemapRemnants("))

        val map = StringsAndWiringTestSources.source("TrainMap.kt")
        assertTrue(map.contains("basemapReloadToken: Int = 0,"))
        assertTrue(map.contains("produceState<ResolvedBasemapSources?>(null, regionId, basemapPackRoot, basemapExternalRoots, basemapReloadToken) {"))
        assertTrue(map.contains("RegionalBasemapPackLocator.resolveLive(regionId, basemapPackRoot, basemapExternalRoots)"))
        // The style follows the files, never the token itself; and the camera is framed only when it is due.
        assertTrue(map.contains("LaunchedEffect(view, dark, basemapSources) {"))
        assertEquals("the token is a key of the files alone", 1, Regex("basemapReloadToken\\) \\{").findAll(map).count())
        assertTrue(map.indexOf("if (framing.isDue(styleKey.regionId)) {") in 1 until map.indexOf("CameraUpdateFactory.newLatLngBounds(it, 96)"))
        assertEquals(1, Regex("newLatLngBounds\\(").findAll(map).count())
    }
}
