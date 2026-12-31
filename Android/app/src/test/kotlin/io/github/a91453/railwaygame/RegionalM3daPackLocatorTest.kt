package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A small `M3DA` v2 pack written the way decision 1716's encoder writes one. */
internal object M3daTestPacks {
    class Mesh(val name: String, val vertexCount: Int, val indexCount: Int)

    fun encode(
        meshes: List<Mesh>,
        magic: String = "M3DA",
        version: Int = 2,
        meshCountOverride: Int? = null,
    ): ByteArray {
        val out = ByteArrayOutputStream()
        fun int(value: Int) = out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(value).array())
        fun float(value: Float) = out.write(ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putFloat(value).array())
        out.write(magic.toByteArray(Charsets.US_ASCII))
        int(version)
        int(meshCountOverride ?: meshes.size)
        int(0)
        for (mesh in meshes) {
            val name = mesh.name.toByteArray(Charsets.UTF_8)
            int(name.size)
            out.write(name)
            repeat((4 - name.size % 4) % 4) { out.write(0) }
            listOf(-1f, 0f, -2f, 1f, 3f, 2f).forEach(::float)
            int(mesh.vertexCount)
            int(mesh.indexCount)
            out.write(ByteArray(mesh.vertexCount * 36) { (it % 7).toByte() })
            repeat(mesh.indexCount) { int(it % maxOf(1, mesh.vertexCount)) }
        }
        return out.toByteArray()
    }

    fun valid(): ByteArray = encode(listOf(Mesh("landmark-a", 4, 6), Mesh("set-x-head", 3, 3)))
}

/** Decision 1717: the live regions' packs (seven since decision 1983), and telling a whole pack from a damaged or unfinished one. */
class RegionalM3daPackLocatorTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private fun packRoot(): File = RegionalM3daPackLocator.packRoot(tempDir.root).apply { mkdirs() }

    private fun write(root: File, name: String, bytes: ByteArray): File = File(root, name).apply { writeBytes(bytes) }

    @Test
    fun entries_areExactlyTheLiveRegions_andNoUnreleasedOne() {
        val entries = RegionalM3daPack.entries
        assertEquals(7, entries.size)
        assertEquals(
            listOf("taipei", "taipeiNorth", "taiwanSouth", "kansai", "kyushu", "hongKong", "rovaniemi"),
            entries.map { it.regionKey },
        )
        val names = entries.flatMap { listOf(it.regionKey, it.fileName, it.mapRegionId, it.name) }.map { it.lowercase() }
        for (unreleased in listOf("tokyo", "nagoya", "hokuriku")) {
            assertTrue("$unreleased is offered", names.none { it.contains(unreleased) })
        }
        assertEquals(
            listOf(
                "taipei_pack.m3da", "taipeiNorth_pack.m3da", "taiwanSouth_pack.m3da", "kansai_pack.m3da",
                "kyushu_pack.m3da", "hongKong_pack.m3da", "rovaniemi_pack.m3da",
            ),
            entries.map { it.fileName },
        )
        assertEquals(listOf("taiwan", "taiwan", "taiwan", "kansai", "kyushu", "hongKong", "rovaniemi"), entries.map { it.mapRegionId })
        assertEquals(listOf(RegionalM3daPack.TAIPEI), entries.filter { it.isBundledInApk })
        assertEquals(Scene3DAsset.TAIPEI_PACK_PATH, RegionalM3daPack.TAIPEI.bundledAssetPath)
        assertTrue(entries.drop(1).all { it.bundledAssetPath == null })
        assertEquals("kansai_pack.m3da.part", RegionalM3daPack.KANSAI.partFileName)
        assertEquals(File(tempDir.root, "assetpacks/scene3d"), RegionalM3daPackLocator.packRoot(tempDir.root))
    }

    @Test
    fun validPack_passes_andLoadsThroughTheSameParserFromFileAndBytes() {
        val raw = M3daTestPacks.valid()
        val file = write(packRoot(), "kansai_pack.m3da", raw)
        val check = RegionalM3daPackLocator.validateM3daHeader(file)
        assertTrue(check.isValid)
        assertNull(check.problem)
        assertEquals(2, check.version)
        assertEquals(2, check.meshCount)
        assertEquals(raw.size.toLong(), check.byteCount)

        for (meshes in listOf(Scene3DAsset.loadPack(file), Scene3DAsset.loadPack(raw))) {
            assertEquals(listOf("landmark-a", "set-x-head"), meshes.keys.toList())
            assertEquals(4, meshes.getValue("landmark-a").vertexCount)
            assertEquals(6, meshes.getValue("landmark-a").indexCount)
            assertEquals(3, meshes.getValue("set-x-head").indexCount)
            assertEquals(4 * 36, meshes.getValue("landmark-a").vertices.remaining())
        }
    }

    @Test
    fun theBundledTaipeiPack_isWhole_andParsesToItsHeadersMeshCount() {
        val asset = File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")
        assertTrue("${asset.path} is missing", asset.isFile)
        val check = RegionalM3daPackLocator.validateM3daHeader(asset)
        assertTrue("bundled pack: ${check.problem}", check.isValid)
        assertEquals(check.meshCount, Scene3DAsset.loadPack(asset).size)
        // The estimate used when the APK's compressed asset has no size stays near the real one.
        val ratio = asset.length().toDouble() / RegionalM3daPackLocator.TAIPEI_BUNDLED_ESTIMATE_BYTES
        assertTrue("estimate is off by $ratio", ratio in 0.75..1.25)
    }

    @Test
    fun damagedFiles_areNamedByWhatIsWrong() {
        val root = packRoot()
        val valid = M3daTestPacks.valid()
        fun check(name: String, bytes: ByteArray) = RegionalM3daPackLocator.validateM3daHeader(write(root, name, bytes)).problem

        assertEquals(M3daHeaderProblem.MISSING, RegionalM3daPackLocator.validateM3daHeader(File(root, "none.m3da")).problem)
        assertEquals(M3daHeaderProblem.MISSING, RegionalM3daPackLocator.validateM3daHeader(root).problem)
        assertEquals(M3daHeaderProblem.TOO_SHORT, check("short.m3da", valid.copyOf(15)))
        assertEquals(M3daHeaderProblem.TOO_SHORT, check("empty.m3da", ByteArray(0)))
        assertEquals(
            M3daHeaderProblem.BAD_MAGIC,
            check("magic.m3da", M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), magic = "GLTF")),
        )
        assertEquals(
            M3daHeaderProblem.BAD_VERSION,
            check("version.m3da", M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), version = 3)),
        )
        assertEquals(M3daHeaderProblem.NO_MESHES, check("nomesh.m3da", M3daTestPacks.encode(emptyList())))
        assertEquals(
            M3daHeaderProblem.NO_MESHES,
            check("negative.m3da", M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), meshCountOverride = -4)),
        )
        // A download cut anywhere after the header.
        for (cut in listOf(17, 30, 60, valid.size - 1)) {
            assertEquals("cut at $cut", M3daHeaderProblem.TRUNCATED, check("cut$cut.m3da", valid.copyOf(cut)))
        }
        // A header claiming more meshes than the file holds.
        assertEquals(
            M3daHeaderProblem.TRUNCATED,
            check("more.m3da", M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), meshCountOverride = 5)),
        )
        // A name length no pack has.
        val wildName = valid.copyOf().also { ByteBuffer.wrap(it).order(ByteOrder.LITTLE_ENDIAN).putInt(16, 1 shl 30) }
        assertEquals(M3daHeaderProblem.TRUNCATED, check("name.m3da", wildName))
        assertEquals(M3daHeaderProblem.TRAILING_BYTES, check("tail.m3da", valid + ByteArray(8)))
    }

    @Test
    fun inspect_classifiesEachPack() {
        val root = packRoot()
        val valid = M3daTestPacks.valid()
        write(root, "kansai_pack.m3da", valid)
        write(root, "kyushu_pack.m3da", valid.copyOf(40))
        write(root, "hongKong_pack.m3da.part", ByteArray(1234))
        write(root, "rovaniemi_pack.m3da", valid)
        write(root, "rovaniemi_pack.m3da.part", ByteArray(10))

        val byPack = RegionalM3daPackLocator.inspect(root) { path ->
            if (path == Scene3DAsset.TAIPEI_PACK_PATH) 3_000_000L else null
        }.associateBy { it.pack }
        assertEquals(RegionalM3daPack.entries.toList(), byPack.keys.toList())

        assertEquals(RegionalPackStatus.BUNDLED, byPack.getValue(RegionalM3daPack.TAIPEI).status)
        assertEquals(3_000_000L, byPack.getValue(RegionalM3daPack.TAIPEI).bytes)
        assertEquals(RegionalPackStatus.NOT_INSTALLED, byPack.getValue(RegionalM3daPack.TAIPEI_NORTH).status)
        assertEquals(RegionalPackStatus.NOT_INSTALLED, byPack.getValue(RegionalM3daPack.TAIWAN_SOUTH).status)
        assertEquals(RegionalPackStatus.INSTALLED, byPack.getValue(RegionalM3daPack.KANSAI).status)
        assertEquals(valid.size.toLong(), byPack.getValue(RegionalM3daPack.KANSAI).bytes)
        assertEquals(0L, byPack.getValue(RegionalM3daPack.KANSAI).remnantBytes)
        assertEquals(RegionalPackStatus.DAMAGED, byPack.getValue(RegionalM3daPack.KYUSHU).status)
        assertEquals(0L, byPack.getValue(RegionalM3daPack.KYUSHU).bytes)
        assertEquals(40L, byPack.getValue(RegionalM3daPack.KYUSHU).remnantBytes)
        assertEquals(RegionalPackStatus.PARTIAL, byPack.getValue(RegionalM3daPack.HONG_KONG).status)
        assertEquals(1234L, byPack.getValue(RegionalM3daPack.HONG_KONG).remnantBytes)
        // A whole pack beside a leftover part is installed; the part is still a remnant.
        assertEquals(RegionalPackStatus.INSTALLED, byPack.getValue(RegionalM3daPack.ROVANIEMI).status)
        assertEquals(10L, byPack.getValue(RegionalM3daPack.ROVANIEMI).remnantBytes)

        // Without the bundled asset Taipei is looked for on the disk like the others.
        assertEquals(RegionalPackStatus.NOT_INSTALLED, RegionalM3daPackLocator.inspect(RegionalM3daPack.TAIPEI, root).status)
        // A probe that throws is the same as no asset.
        assertEquals(
            RegionalPackStatus.NOT_INSTALLED,
            RegionalM3daPackLocator.inspect(RegionalM3daPack.TAIPEI, root) { error("no assets") }.status,
        )
        // A folder that is not there: nothing installed, nothing thrown.
        val missing = RegionalM3daPackLocator.inspect(File(tempDir.root, "nowhere"))
        assertTrue(missing.all { it.status == RegionalPackStatus.NOT_INSTALLED && it.bytes == 0L && it.remnantBytes == 0L })
    }

    @Test
    fun resolveReadablePackFile_answersOnlyAWholePack_andNeverThrows() {
        val root = packRoot()
        val valid = M3daTestPacks.valid()
        val kansai = write(root, "kansai_pack.m3da", valid)
        write(root, "kyushu_pack.m3da", valid.copyOf(valid.size - 4))
        write(root, "hongKong_pack.m3da.part", valid)
        File(root, "rovaniemi_pack.m3da").mkdirs()

        val resolved = RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.KANSAI, root)
        assertNotNull(resolved)
        assertEquals(kansai, resolved)
        assertEquals(2, Scene3DAsset.loadPack(resolved!!).size)
        assertNull(RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.KYUSHU, root))
        assertNull(RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.HONG_KONG, root))
        assertNull(RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.ROVANIEMI, root))
        assertNull(RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.TAIWAN_SOUTH, root))
        assertNull(RegionalM3daPackLocator.resolveReadablePackFile(RegionalM3daPack.KANSAI, File(tempDir.root, "nowhere")))
        assertFalse(File(root, "rovaniemi_pack.m3da").isFile)
    }
}
