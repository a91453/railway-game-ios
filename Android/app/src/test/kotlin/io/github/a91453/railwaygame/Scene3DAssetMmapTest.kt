package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer

/** Decision 1758: a pack read from a memory-mapped file equals the same bytes read from an array. */
class Scene3DAssetMmapTest {
    @get:Rule
    val tempDir = TemporaryFolder()

    private fun write(name: String, bytes: ByteArray): File = tempDir.newFile(name).apply { writeBytes(bytes) }

    private fun bytesOf(buffer: ByteBuffer): ByteArray {
        val copy = buffer.duplicate()
        return ByteArray(copy.remaining()).also { copy.get(it) }
    }

    private fun assertSameMeshes(expected: Map<String, PackedMesh3D>, actual: Map<String, PackedMesh3D>) {
        assertEquals(expected.keys.toList(), actual.keys.toList())
        for ((name, want) in expected) {
            val got = actual.getValue(name)
            assertEquals(want.vertexCount, got.vertexCount)
            assertEquals(want.indexCount, got.indexCount)
            assertEquals(
                listOf(want.minX, want.minY, want.minZ, want.maxX, want.maxY, want.maxZ),
                listOf(got.minX, got.minY, got.minZ, got.maxX, got.maxY, got.maxZ),
            )
            assertTrue(got.vertices.isDirect && got.indices.isDirect)
            assertArrayEquals("$name vertices", bytesOf(want.vertices), bytesOf(got.vertices))
            assertArrayEquals("$name indices", bytesOf(want.indices), bytesOf(got.indices))
        }
    }

    private fun failure(block: () -> Unit): String {
        try {
            block()
        } catch (e: IllegalArgumentException) {
            return e.message.orEmpty()
        }
        fail("expected IllegalArgumentException")
        error("unreachable")
    }

    @Test
    fun mappedFile_parsesExactlyLikeTheByteArray() {
        val raw = M3daTestPacks.encode(
            listOf(
                M3daTestPacks.Mesh("landmark-a", 4, 6),
                M3daTestPacks.Mesh("set-x-head", 3, 3),
                M3daTestPacks.Mesh("名", 5, 9),
                M3daTestPacks.Mesh("empty", 0, 0),
            ),
        )
        val file = write("kyushu_pack.m3da", raw)
        val fromArray = Scene3DAsset.loadPack(raw)
        assertEquals(4, fromArray.size)
        assertSameMeshes(fromArray, Scene3DAsset.loadPack(file))
        assertSameMeshes(fromArray, Scene3DAsset.loadPack(ByteBuffer.wrap(raw)) { true })
    }

    @Test
    fun mappedFile_withAFilter_keepsOnlyTheNamedMeshes_likeTheByteArray() {
        val raw = M3daTestPacks.valid()
        val file = write("kansai_pack.m3da", raw)
        val pick: (String) -> Boolean = { it.startsWith("set-") }
        val fromArray = Scene3DAsset.loadPack(raw, pick)
        assertEquals(listOf("set-x-head"), fromArray.keys.toList())
        assertSameMeshes(fromArray, Scene3DAsset.loadPack(file, pick))
    }

    @Test
    fun aBufferWithAnOffset_isReadFromItsPosition_andLeftUnmoved() {
        val raw = M3daTestPacks.valid()
        val padded = ByteArray(7) + raw + ByteArray(5)
        val buffer = ByteBuffer.wrap(padded, 7, raw.size)
        val meshes = Scene3DAsset.loadPack(buffer) { true }
        assertSameMeshes(Scene3DAsset.loadPack(raw), meshes)
        assertEquals(7, buffer.position())
        assertEquals(7 + raw.size, buffer.limit())
    }

    @Test
    fun emptyTruncatedAndCorruptFiles_failTheSameWayAsTheirBytes() {
        val valid = M3daTestPacks.valid()
        val cases = linkedMapOf(
            "empty" to ByteArray(0),
            "short" to valid.copyOf(15),
            "magic" to M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), magic = "GLTF"),
            "version" to M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), version = 3),
            "negativeCount" to M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), meshCountOverride = -4),
            "moreMeshes" to M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), meshCountOverride = 5),
            "cutInData" to valid.copyOf(valid.size - 4),
            "cutInHeader" to valid.copyOf(20),
            "wildName" to valid.copyOf().also { java.nio.ByteBuffer.wrap(it).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(16, 0x7FFF_FFF0) },
        )
        for ((name, bytes) in cases) {
            val fromArray = failure { Scene3DAsset.loadPack(bytes) }
            val fromFile = failure { Scene3DAsset.loadPack(write("$name.m3da", bytes)) }
            assertEquals(name, fromArray, fromFile)
            assertTrue("$name: $fromArray", fromArray.startsWith("M3DA") || fromArray.startsWith("Invalid") || fromArray.startsWith("Unsupported"))
        }
    }

    @Test
    fun theBundledTaipeiPack_mapsToTheSameMeshesAsItsBytes() {
        val asset = File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")
        assertSameMeshes(Scene3DAsset.loadPack(asset.readBytes()), Scene3DAsset.loadPack(asset))
    }
}
