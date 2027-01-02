package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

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

    @Test
    fun assetSource_usesMappedBufferWithoutHeapFallback_andPreservesWritableMeshes() {
        val asset = File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")
        val expected = Scene3DAsset.loadPack(asset.readBytes())
        var heapReads = 0
        val mapped = RandomAccessFile(asset, "r").channel.use { ch ->
            ch.map(FileChannel.MapMode.READ_ONLY, 0, ch.size())
        }

        val loaded = Scene3DAsset.loadPackFromSource(
            openMapped = { mapped },
            openBytes = {
                heapReads += 1
                asset.readBytes()
            },
            zeroCopyDirect = false,
        )

        assertEquals("stored asset must not fall back to full-file ByteArray read", 0, heapReads)
        assertSameMeshes(expected, loaded)
        for ((name, mesh) in loaded) {
            assertFalse("$name vertices must remain writable for skyline marking", mesh.vertices.isReadOnly)
            assertFalse("$name indices must remain writable", mesh.indices.isReadOnly)
        }
    }

    @Test
    fun assetSource_bundledLandmarksZeroCopySlices_avoidHeapAndDirectDuplication() {
        val asset = File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}")
        val expected = Scene3DAsset.loadPack(asset.readBytes()) { it == "taipei_landmarks" }
        var heapReads = 0
        val mapped = RandomAccessFile(asset, "r").channel.use { ch ->
            ch.map(FileChannel.MapMode.READ_ONLY, 0, ch.size())
        }

        val sliced = Scene3DAsset.loadPackFromSource(
            openMapped = { mapped },
            openBytes = {
                heapReads += 1
                asset.readBytes()
            },
            zeroCopyDirect = true,
            include = { it == "taipei_landmarks" },
        )

        assertEquals(0, heapReads)
        assertSameMeshes(expected, sliced)
        val landmarks = sliced.getValue("taipei_landmarks")
        assertTrue(landmarks.vertices.isDirect && landmarks.vertices.isReadOnly)
        assertTrue(landmarks.indices.isDirect && landmarks.indices.isReadOnly)
        assertEquals(ByteOrder.nativeOrder(), landmarks.vertices.order())
        assertEquals(ByteOrder.nativeOrder(), landmarks.indices.order())
        // StreetRoads3D.Solid reads vertices/indices via duplicate().order(nativeOrder())
        val solid = StreetRoads3D.Solid(landmarks)
        assertTrue(solid.vertexCount > 0 && solid.indexCount > 0)
        assertTrue(solid.vertices.duplicate().order(ByteOrder.nativeOrder()).getFloat(0).isFinite())
    }

    @Test
    fun assetSource_fallsBackToBytesOnlyWhenUnmappable_neverOnCorruptMappedData() {
        val raw = M3daTestPacks.valid()
        var fallbackReads = 0
        val fromFallback = Scene3DAsset.loadPackFromSource(
            openMapped = { null },
            openBytes = {
                fallbackReads += 1
                raw
            },
            zeroCopyDirect = true,
        )
        assertEquals(1, fallbackReads)
        assertSameMeshes(Scene3DAsset.loadPack(raw), fromFallback)

        var corruptFallbackReads = 0
        val corrupt = M3daTestPacks.encode(listOf(M3daTestPacks.Mesh("a", 3, 3)), magic = "GLTF")
        val corruptBuffer = ByteBuffer.allocateDirect(corrupt.size).apply {
            put(corrupt)
            flip()
        }
        val err = failure {
            Scene3DAsset.loadPackFromSource(
                openMapped = { corruptBuffer },
                openBytes = {
                    corruptFallbackReads += 1
                    raw
                },
            )
        }
        assertTrue(err.contains("Invalid M3DA magic"))
        assertEquals("corrupt mapped pack must not re-read via heap fallback", 0, corruptFallbackReads)
    }

    @Test
    fun bundledTaipeiPack_isMappedThroughOpenFd_andStoredUncompressed() {
        val src = StringsAndWiringTestSources.source("Scene3DAsset.kt")
        assertTrue(src.contains("assets.openFd(path)"))
        assertTrue(src.contains("FileChannel.MapMode.READ_ONLY"))
        assertFalse("zero !! allowed", src.contains("!!"))
        val gradle = StringsAndWiringTestSources.repositoryFile("Android/app/build.gradle.kts").readText()
        assertTrue(gradle.contains("noCompress += \"m3da\""))
    }
}
