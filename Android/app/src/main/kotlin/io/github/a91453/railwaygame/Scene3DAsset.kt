package io.github.a91453.railwaygame

import android.content.res.AssetManager
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/** One Filament-ready mesh decoded from `assets/scene3d/taipei_pack.m3da` (`M3DA` v2). */
class PackedMesh3D(
    val name: String,
    val vertexCount: Int,
    val indexCount: Int,
    val minX: Float, val minY: Float, val minZ: Float,
    val maxX: Float, val maxY: Float, val maxZ: Float,
    val vertices: ByteBuffer,
    val indices: ByteBuffer,
)

/**
 * Decision 1184 + 1185: reads the `M3DA` v2 binary pack generated from
 * `GamePresentation`'s real `Map3DTaipeiLandmark` and studio train models
 * (`AndroidScene3DPack.swift`), returning direct native-order `ByteBuffer`s
 * (`36 B` per vertex: pos + tangent + color + uv0 + procedural surface meta)
 * ready to upload straight into Filament `VertexBuffer` / `IndexBuffer`.
 */
object Scene3DAsset {
    const val TAIPEI_PACK_PATH = "scene3d/taipei_pack.m3da"
    const val VERTEX_MATERIAL_PATH = "materials/map3d_vertex.filamat"

    /** Decision 2371: the same material built to work out its own air, for the mountains and the skyline's landmarks. */
    const val AIR_MATERIAL_PATH = "materials/map3d_vertex_air.filamat"
    internal const val VERTEX_STRIDE_BYTES = 36

    /** Where a packed vertex's alpha is: the last byte of its colour. */
    internal const val VERTEX_ALPHA_AT = 23
    /** `"M3DA"` read as a little-endian `Int`. */
    internal const val M3DA_MAGIC = 0x4144334D
    internal const val M3DA_VERSION = 2
    /** Magic, version, mesh count and flags. */
    internal const val M3DA_HEADER_BYTES = 16

    fun loadMaterial(assets: AssetManager, path: String = VERTEX_MATERIAL_PATH): ByteBuffer {
        val raw = assets.open(path).use { it.readBytes() }
        return ByteBuffer.allocateDirect(raw.size).order(ByteOrder.nativeOrder()).apply {
            put(raw)
            flip()
        }
    }

    /** `null` where the app has none at [path]: what needs it is then drawn as before, or not at all. */
    fun loadMaterialOrNull(assets: AssetManager, path: String): ByteBuffer? = runCatching { loadMaterial(assets, path) }.getOrNull()

    /**
     * Decision 2602: maps a stored `.m3da` APK asset (`noCompress += "m3da"`) directly via
     * [AssetManager.openFd] + [FileChannel.MapMode.READ_ONLY], eliminating the full-file Java
     * heap `ByteArray` copy alongside the decoded direct mesh buffers; falls back to streaming
     * bytes only if an asset is compressed.
     */
    fun loadPack(assets: AssetManager, path: String = TAIPEI_PACK_PATH): Map<String, PackedMesh3D> =
        loadPack(assets, path) { true }

    fun loadPack(
        assets: AssetManager,
        path: String = TAIPEI_PACK_PATH,
        include: (name: String) -> Boolean,
    ): Map<String, PackedMesh3D> = loadPackFromSource(
        openMapped = { mapAssetOrNull(assets, path) },
        openBytes = { assets.open(path).use { it.readBytes() } },
        zeroCopyDirect = false,
        include = include,
    )

    /**
     * Decision 2335 + 2602: Taipei's landmarks alone, for read-only road-occlusion queries;
     * none when they cannot be read. Maps the stored APK asset read-only and returns direct
     * read-only slices over the mapped pages, avoiding both a full-file Java heap read and
     * a redundant ~4 MiB direct-buffer copy at startup.
     */
    fun bundledLandmarks(assets: AssetManager): List<PackedMesh3D> =
        runCatching {
            loadPackFromSource(
                openMapped = { mapAssetOrNull(assets, TAIPEI_PACK_PATH) },
                openBytes = { assets.open(TAIPEI_PACK_PATH).use { it.readBytes() } },
                zeroCopyDirect = true,
                include = { it == "taipei_landmarks" },
            ).values.toList()
        }.getOrDefault(emptyList())

    internal fun loadPackFromSource(
        openMapped: () -> ByteBuffer?,
        openBytes: () -> ByteArray,
        zeroCopyDirect: Boolean = false,
        include: (name: String) -> Boolean = { true },
    ): Map<String, PackedMesh3D> {
        val mapped = openMapped()
        return if (mapped != null) {
            readPack(mapped, zeroCopyDirect = zeroCopyDirect) { name, _ -> include(name) }
        } else {
            readPack(ByteBuffer.wrap(openBytes()), zeroCopyDirect = false) { name, _ -> include(name) }
        }
    }

    private fun mapAssetOrNull(assets: AssetManager, path: String): ByteBuffer? = try {
        assets.openFd(path).use { asset ->
            val start = asset.startOffset
            val length = asset.length
            if (start < 0L || length < 0L || length > Int.MAX_VALUE) {
                null
            } else {
                asset.createInputStream().use { input ->
                    input.channel.map(FileChannel.MapMode.READ_ONLY, start, length)
                }
            }
        }
    } catch (e: Exception) {
        if (isMapRefusal(e)) null else throw e
    }

    /**
     * Decision 2609: the ways Android says that a file cannot be mapped, not only as an
     * [IOException]: what needs the file then reads it another way.
     */
    internal fun isMapRefusal(error: Exception): Boolean = error is IOException || error is IllegalArgumentException ||
        error is UnsupportedOperationException || error is SecurityException

    /**
     * Decision 1717: a regional pack on the disk (`filesDir/assetpacks/scene3d/`),
     * read by the same parser as the bundled one. Check it first with
     * [RegionalM3daPackLocator.resolveReadablePackFile].
     *
     * Decision 1758: the file is memory-mapped read-only rather than copied
     * onto the Java heap, so a 35 MB pack costs only the meshes kept.
     * Decision 2609: where it cannot be mapped, the same is read from the
     * file piece by piece, and what is skipped is not read at all.
     */
    fun loadPack(file: File): Map<String, PackedMesh3D> = loadPack(file) { true }

    /**
     * Decision 1721: only the meshes [include] names, the others' bytes
     * skipped without a buffer (a regional pack's trains, not its landmarks).
     * Decision 1758: mapped with [FileChannel.MapMode.READ_ONLY]; the pages of
     * skipped meshes are never touched.
     */
    fun loadPack(file: File, include: (name: String) -> Boolean): Map<String, PackedMesh3D> =
        loadPack(file, ::mapWhole, include)

    /** [map] is another's than [mapWhole] in tests only. */
    internal fun loadPack(
        file: File,
        map: (FileChannel, Long) -> ByteBuffer,
        include: (name: String) -> Boolean,
    ): Map<String, PackedMesh3D> = mapReadOnly(file, map) { bytes -> readPack(bytes) { name, _ -> include(name) } }

    private fun mapWhole(channel: FileChannel, size: Long): ByteBuffer = channel.map(FileChannel.MapMode.READ_ONLY, 0, size)

    private inline fun <T> mapReadOnly(file: File, map: (FileChannel, Long) -> ByteBuffer, read: (PackBytes) -> T): T =
        RandomAccessFile(file, "r").channel.use { channel ->
            val size = channel.size()
            require(size >= M3DA_HEADER_BYTES) { "M3DA pack too small: $size bytes" }
            require(size <= Int.MAX_VALUE) { "M3DA pack too large: $size bytes" }
            val mapped = try {
                map(channel, size)
            } catch (e: Exception) {
                if (isMapRefusal(e)) null else throw e
            }
            read(if (mapped != null) BufferBytes(mapped) else ChannelBytes(channel, size.toInt()))
        }

    fun loadPack(raw: ByteArray): Map<String, PackedMesh3D> = loadPack(raw) { true }

    fun loadPack(raw: ByteArray, include: (name: String) -> Boolean): Map<String, PackedMesh3D> =
        loadPack(ByteBuffer.wrap(raw), include)

    /**
     * Decision 1758: the one parser, over any buffer (a mapped file or a
     * wrapped array) from its position to its limit. The buffer's own
     * position, limit and order are left as they were.
     */
    fun loadPack(source: ByteBuffer, include: (name: String) -> Boolean): Map<String, PackedMesh3D> =
        readPack(source) { name, _ -> include(name) }

    /**
     * Decision 1979: how many triangles each mesh of a pack on the disk has,
     * read from the records' headers alone, so what is worth drawing is chosen
     * before any vertex is read.
     */
    fun meshTriangles(file: File): Map<String, Int> = meshTriangles(file, ::mapWhole)

    internal fun meshTriangles(file: File, map: (FileChannel, Long) -> ByteBuffer): Map<String, Int> =
        mapReadOnly(file, map) { trianglesOf(it) }

    /** Decision 2287: the same of a pack in any buffer. */
    fun meshTriangles(source: ByteBuffer): Map<String, Int> = trianglesOf(BufferBytes(source))

    private fun trianglesOf(source: PackBytes): Map<String, Int> {
        val out = LinkedHashMap<String, Int>()
        readPack(source) { name, indexCount ->
            out[name] = indexCount / 3
            false
        }
        return out
    }

    /** A pack's bytes, by their place in it. What is asked for lies within [size]. */
    private interface PackBytes {
        val size: Int

        /** [count] bytes from [at], in the pack's order; only to be read at once. */
        fun peek(at: Int, count: Int): ByteBuffer

        /** [count] bytes from [at] in a direct buffer, kept for as long as the mesh is. */
        fun keep(at: Int, count: Int): ByteBuffer
    }

    /** From [source]'s position to its limit; with [zeroCopyDirect] a direct one's meshes are parts of it. */
    private class BufferBytes(source: ByteBuffer, zeroCopyDirect: Boolean = false) : PackBytes {
        private val buf = source.slice()
        private val isSliced = zeroCopyDirect && buf.isDirect
        override val size = buf.remaining()

        override fun peek(at: Int, count: Int): ByteBuffer = buf.duplicate().order(ByteOrder.LITTLE_ENDIAN).apply {
            limit(at + count)
            position(at)
        }

        override fun keep(at: Int, count: Int): ByteBuffer = if (isSliced) sliceDirect(buf, at, count) else copyDirect(buf, at, count)
    }

    /** Decision 2609: read where they lie in the file, each piece by itself, never the whole. */
    private class ChannelBytes(private val channel: FileChannel, override val size: Int) : PackBytes {
        override fun peek(at: Int, count: Int): ByteBuffer = fill(ByteBuffer.allocate(count).order(ByteOrder.LITTLE_ENDIAN), at)

        override fun keep(at: Int, count: Int): ByteBuffer = fill(ByteBuffer.allocateDirect(count).order(ByteOrder.nativeOrder()), at)

        private fun fill(into: ByteBuffer, at: Int): ByteBuffer {
            while (into.hasRemaining()) {
                if (channel.read(into, at.toLong() + into.position()) < 0) throw IOException("M3DA pack cut short while it was read")
            }
            into.flip()
            return into
        }
    }

    private fun readPack(
        source: ByteBuffer,
        zeroCopyDirect: Boolean = false,
        include: (name: String, indexCount: Int) -> Boolean,
    ): Map<String, PackedMesh3D> = readPack(BufferBytes(source, zeroCopyDirect), include)

    private fun readPack(source: PackBytes, include: (name: String, indexCount: Int) -> Boolean): Map<String, PackedMesh3D> {
        val size = source.size
        require(size >= M3DA_HEADER_BYTES) { "M3DA pack too small: $size bytes" }
        val header = source.peek(0, M3DA_HEADER_BYTES)
        require(header.int == M3DA_MAGIC) { "Invalid M3DA magic" }
        val version = header.int
        require(version == M3DA_VERSION) { "Unsupported M3DA version: $version" }
        val meshCount = header.int
        require(meshCount >= 0) { "Invalid M3DA mesh count: $meshCount" }

        var at = M3DA_HEADER_BYTES
        val out = LinkedHashMap<String, PackedMesh3D>(minOf(meshCount, 1024))
        repeat(meshCount) {
            requireRemaining(size - at, Int.SIZE_BYTES.toLong(), "mesh name length")
            val nameLen = source.peek(at, Int.SIZE_BYTES).int
            at += Int.SIZE_BYTES
            require(nameLen in 0..MAX_NAME_BYTES) { "Invalid M3DA mesh name length: $nameLen" }
            val pad = (4 - (nameLen % 4)) % 4
            val recordBytes = nameLen + pad + MESH_FIXED_BYTES
            requireRemaining(size - at, recordBytes.toLong(), "mesh header")
            val record = source.peek(at, recordBytes)
            at += recordBytes
            val nameBytes = ByteArray(nameLen)
            record.get(nameBytes)
            if (pad > 0) record.position(record.position() + pad)
            val name = String(nameBytes, Charsets.UTF_8)

            val minX = record.float
            val minY = record.float
            val minZ = record.float
            val maxX = record.float
            val maxY = record.float
            val maxZ = record.float
            val vCount = record.int
            val iCount = record.int
            require(vCount >= 0 && iCount >= 0) { "Invalid M3DA counts for $name: $vCount, $iCount" }

            val vBytesLong = vCount.toLong() * VERTEX_STRIDE_BYTES
            val iBytesLong = iCount.toLong() * Int.SIZE_BYTES
            requireRemaining(size - at, vBytesLong + iBytesLong, "mesh $name data")
            val vBytes = vBytesLong.toInt()
            val iBytes = iBytesLong.toInt()
            val vPos = at
            val iPos = vPos + vBytes
            at = iPos + iBytes
            if (!include(name, iCount)) return@repeat
            out[name] = PackedMesh3D(
                name, vCount, iCount, minX, minY, minZ, maxX, maxY, maxZ,
                source.keep(vPos, vBytes), source.keep(iPos, iBytes),
            )
        }
        return out
    }

    /** Six floats of bounds, vertex count and index count after a mesh's name. */
    private const val MESH_FIXED_BYTES = 8 * 4

    /** Decision 2609: a longer name is a damaged length, and no memory is taken for it. */
    internal const val MAX_NAME_BYTES = 4096

    private fun requireRemaining(left: Int, needed: Long, what: String) {
        require(needed <= left) {
            "M3DA pack truncated: $what needs $needed bytes, $left left"
        }
    }

    private fun copyDirect(buf: ByteBuffer, from: Int, count: Int): ByteBuffer {
        val window = buf.duplicate()
        window.limit(from + count)
        window.position(from)
        return ByteBuffer.allocateDirect(count).order(ByteOrder.nativeOrder()).apply {
            put(window)
            flip()
        }
    }

    private fun sliceDirect(buf: ByteBuffer, from: Int, count: Int): ByteBuffer {
        val window = buf.duplicate()
        window.limit(from + count)
        window.position(from)
        return window.slice().asReadOnlyBuffer().order(ByteOrder.nativeOrder())
    }
}
