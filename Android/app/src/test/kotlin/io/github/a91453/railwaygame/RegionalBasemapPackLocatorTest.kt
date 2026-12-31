package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Decision 1744: the five launch maps' 2D base maps on the disk. */
class RegionalBasemapPackLocatorTest {
    @get:Rule
    val temp = TemporaryFolder()

    private fun pmtiles(file: File, version: Int = 3, size: Int = 127, magic: String = "PMTiles"): File {
        file.parentFile?.mkdirs()
        val bytes = ByteArray(size)
        val head = magic.toByteArray(Charsets.US_ASCII)
        head.copyInto(bytes, 0, 0, minOf(head.size, size))
        if (size > head.size) bytes[head.size] = version.toByte()
        file.writeBytes(bytes)
        return file
    }

    private fun url(file: File) = "pmtiles://file://" + file.canonicalPath

    @Test
    fun header_acceptsV3_andRejectsEverythingElse() {
        val dir = temp.newFolder()
        assertTrue(RegionalBasemapPackLocator.validatePmtilesHeader(pmtiles(File(dir, "ok.pmtiles"))).isValid)
        assertTrue(RegionalBasemapPackLocator.validatePmtilesHeader(pmtiles(File(dir, "big.pmtiles"), size = 4096)).isValid)
        assertEquals(127L, RegionalBasemapPackLocator.validatePmtilesHeader(File(dir, "ok.pmtiles")).byteCount)
        fun problem(file: File) = RegionalBasemapPackLocator.validatePmtilesHeader(file).problem
        assertEquals(PmtilesHeaderProblem.BAD_MAGIC, problem(pmtiles(File(dir, "magic.pmtiles"), magic = "PMTilez")))
        assertEquals(PmtilesHeaderProblem.BAD_VERSION, problem(pmtiles(File(dir, "v2.pmtiles"), version = 2)))
        assertEquals(PmtilesHeaderProblem.TOO_SHORT, problem(pmtiles(File(dir, "short.pmtiles"), size = 126)))
        assertEquals(PmtilesHeaderProblem.TOO_SHORT, problem(File(dir, "empty.pmtiles").apply { writeBytes(ByteArray(0)) }))
        assertEquals(PmtilesHeaderProblem.PARTIAL, problem(pmtiles(File(dir, "basemap.pmtiles.part"))))
        assertEquals(PmtilesHeaderProblem.MISSING, problem(File(dir, "none.pmtiles")))
        assertEquals(PmtilesHeaderProblem.MISSING, problem(dir))
    }

    @Test
    fun taiwan_blank_andOtherRegions_drawTheBundledTiles() {
        val root = temp.newFolder()
        for (id in listOf("taiwan", null, "", "sandbox", "jp-other")) {
            val resolved = RegionalBasemapPackLocator.resolve(id, root)
            assertTrue("$id", resolved.isBundledTaiwan)
            assertEquals(RegionalBasemapPackLocator.BUNDLED_BASEMAP_URL, resolved.basemapUrl)
            assertEquals(RegionalBasemapPackLocator.BUNDLED_TERRAIN_URL, resolved.terrainUrl)
        }
        assertTrue(RegionalBasemapPackLocator.resolve("hongKong", null).isBundledTaiwan)
    }

    @Test
    fun theFiveLaunchMaps_andTheirFolders() {
        assertEquals(
            listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi").map { RegionalBasemapMap.of(it) },
            RegionalBasemapMap.entries.toList(),
        )
        assertEquals(RegionalBasemapMap.KYUSHU, RegionalBasemapMap.of("kyushu"))
        assertEquals(RegionalBasemapMap.KANSAI, RegionalBasemapMap.of("kansai"))
        assertNull(RegionalBasemapMap.of("jp-other"))
        assertTrue(RegionalBasemapMap.TAIWAN.isBundledInApk)
        assertEquals("mappack_hongkong", RegionalBasemapMap.HONG_KONG.main!!.padPackName)
        assertEquals("mappack_rovaniemi", RegionalBasemapMap.ROVANIEMI.main!!.padPackName)
        assertEquals(
            listOf("kagoshima", "kumamoto", "miyazaki", "nagasaki", "oita", "saga", "yamaguchi").map { "fukuoka-$it" },
            RegionalBasemapMap.KYUSHU.parts.map { it.directory },
        )
        assertEquals(
            listOf("hyogo", "kyoto", "nara", "shiga", "wakayama").map { "kansai-$it" },
            RegionalBasemapMap.KANSAI.parts.map { it.directory },
        )
        assertEquals("mappack_kansai_kyoto", RegionalBasemapMap.KANSAI.parts[1].padPackName)
        // Every folder is one iOS ships (`RailwayGameApp/Resources/MapPacks/`).
        val packs = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/MapPacks")
        if (packs.isDirectory) {
            for (map in RegionalBasemapMap.entries) {
                for (folder in listOfNotNull(map.main) + map.parts) assertTrue(folder.directory, File(packs, folder.directory).isDirectory)
            }
        }
    }

    @Test
    fun eachMap_readsItsInstalledPack() {
        val root = temp.newFolder()
        for ((id, dir) in listOf("hongKong" to "hongkong", "fukuoka" to "fukuoka", "jp-kansai" to "kansai", "rovaniemi" to "rovaniemi")) {
            val basemap = pmtiles(File(root, "$dir/basemap.pmtiles"))
            val terrain = pmtiles(File(root, "$dir/terrain.pmtiles"))
            val resolved = RegionalBasemapPackLocator.resolve(id, root)
            assertFalse(id, resolved.isBundledTaiwan)
            assertEquals(url(basemap), resolved.basemapUrl)
            assertEquals(url(terrain), resolved.terrainUrl)
            assertEquals(emptyList<String>(), resolved.partUrls)
        }
    }

    @Test
    fun aPackWithoutTerrain_drawsNoShading() {
        val root = temp.newFolder()
        val basemap = pmtiles(File(root, "rovaniemi/basemap.pmtiles"))
        pmtiles(File(root, "rovaniemi/terrain.pmtiles"), version = 2)
        val resolved = RegionalBasemapPackLocator.resolve("rovaniemi", root)
        assertEquals(url(basemap), resolved.basemapUrl)
        assertNull(resolved.terrainUrl)
        assertFalse(resolved.isBundledTaiwan)
    }

    @Test
    fun prefectureParts_inTheirOrder_onlyWholeOnes_andOnlyWithTheMainMap() {
        val root = temp.newFolder()
        val kyoto = pmtiles(File(root, "kansai-kyoto/basemap.pmtiles"))
        val hyogo = pmtiles(File(root, "kansai-hyogo/basemap.pmtiles"))
        pmtiles(File(root, "kansai-nara/basemap.pmtiles.part"))
        pmtiles(File(root, "kansai-shiga/basemap.pmtiles"), magic = "garbage")
        // No main map yet: the parts alone are not drawn.
        assertTrue(RegionalBasemapPackLocator.resolve("jp-kansai", root).isBundledTaiwan)
        pmtiles(File(root, "kansai/basemap.pmtiles"))
        assertEquals(listOf(url(hyogo), url(kyoto)), RegionalBasemapPackLocator.resolve("jp-kansai", root).partUrls)

        val kumamoto = pmtiles(File(root, "fukuoka-kumamoto/basemap.pmtiles"))
        val yamaguchi = pmtiles(File(root, "fukuoka-yamaguchi/basemap.pmtiles"))
        pmtiles(File(root, "fukuoka/basemap.pmtiles"))
        val kyushu = RegionalBasemapPackLocator.resolve("fukuoka", root)
        assertEquals(listOf(url(kumamoto), url(yamaguchi)), kyushu.partUrls)
        assertNull(kyushu.terrainUrl)
    }

    @Test
    fun externalRoot_beatsTheManagedOne_andACorruptOneFallsBack() {
        val managed = temp.newFolder("managed")
        val external = temp.newFolder("pad")
        val local = pmtiles(File(managed, "hongkong/basemap.pmtiles"))
        val padNested = pmtiles(File(external, "hongkong/basemap.pmtiles"))
        val roots = mapOf("mappack_hongkong" to external)
        assertEquals(url(padNested), RegionalBasemapPackLocator.resolve("hongKong", managed, roots).basemapUrl)

        // `<root>/basemap.pmtiles` is tried after `<root>/hongkong/basemap.pmtiles`.
        val flat = temp.newFolder("flat")
        val padFlat = pmtiles(File(flat, "basemap.pmtiles"))
        assertEquals(url(padFlat), RegionalBasemapPackLocator.resolve("hongKong", managed, mapOf("mappack_hongkong" to flat)).basemapUrl)

        // A corrupt external file: the managed one.
        pmtiles(padNested, version = 9)
        assertEquals(url(local), RegionalBasemapPackLocator.resolve("hongKong", managed, roots).basemapUrl)
        // A root under another pack's name is not read for this one.
        assertEquals(url(local), RegionalBasemapPackLocator.resolve("hongKong", managed, mapOf("mappack_kansai" to flat)).basemapUrl)
        // A missing external root and no managed file: the bundled tiles, no crash.
        local.delete()
        assertTrue(RegionalBasemapPackLocator.resolve("hongKong", managed, mapOf("mappack_hongkong" to File(external, "gone"))).isBundledTaiwan)
    }

    @Test
    fun nothingIsWrittenOrRemoved() {
        val root = temp.newFolder()
        pmtiles(File(root, "rovaniemi/basemap.pmtiles.part"))
        pmtiles(File(root, "rovaniemi/terrain.pmtiles"), size = 10)
        val before = root.walkTopDown().map { it.relativeTo(root).path to it.length() }.toList()
        RegionalBasemapPackLocator.resolve("rovaniemi", root)
        RegionalBasemapPackLocator.resolve("fukuoka", root)
        assertEquals(before, root.walkTopDown().map { it.relativeTo(root).path to it.length() }.toList())
        assertFalse(File(root, "fukuoka").exists())
    }

    @Test
    fun fileUrls_percentEncodeAnythingButAPlainPath() {
        val dir = temp.newFolder("map packs", "香港")
        val file = pmtiles(File(dir, "a\"b%#?.pmtiles"))
        val encoded = RegionalBasemapPackLocator.pmtilesFileUrl(file)
        assertTrue(encoded, encoded.startsWith("pmtiles://file:///"))
        assertTrue(encoded, encoded.endsWith("/map%20packs/%E9%A6%99%E6%B8%AF/a%22b%25%23%3F.pmtiles"))
        assertFalse(encoded.contains(" ") || encoded.contains("\"") || encoded.contains("#") || encoded.contains("?"))
    }
}
