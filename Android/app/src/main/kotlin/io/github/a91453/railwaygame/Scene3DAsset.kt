package io.github.a91453.railwaygame

import android.content.res.AssetManager
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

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
    internal const val VERTEX_STRIDE_BYTES = 36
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

    fun loadPack(assets: AssetManager, path: String = TAIPEI_PACK_PATH): Map<String, PackedMesh3D> =
        loadPack(assets.open(path).use { it.readBytes() })

    /**
     * Decision 1717: a regional pack on the disk (`filesDir/assetpacks/scene3d/`),
     * read by the same parser as the bundled one. Check it first with
     * [RegionalM3daPackLocator.resolveReadablePackFile].
     */
    fun loadPack(file: File): Map<String, PackedMesh3D> = loadPack(file.readBytes())

    /**
     * Decision 1721: only the meshes [include] names, the others' bytes
     * skipped without a buffer (a regional pack's trains, not its landmarks).
     */
    fun loadPack(file: File, include: (name: String) -> Boolean): Map<String, PackedMesh3D> =
        loadPack(file.readBytes(), include)

    fun loadPack(raw: ByteArray): Map<String, PackedMesh3D> = loadPack(raw) { true }

    fun loadPack(raw: ByteArray, include: (name: String) -> Boolean): Map<String, PackedMesh3D> {
        val buf = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
        require(raw.size >= M3DA_HEADER_BYTES) { "M3DA pack too small: ${raw.size} bytes" }
        require(
            raw[0] == 'M'.code.toByte() && raw[1] == '3'.code.toByte() &&
                raw[2] == 'D'.code.toByte() && raw[3] == 'A'.code.toByte(),
        ) { "Invalid M3DA magic" }
        buf.position(4)
        val version = buf.int
        require(version == M3DA_VERSION) { "Unsupported M3DA version: $version" }
        val meshCount = buf.int
        buf.int // flags

        val out = LinkedHashMap<String, PackedMesh3D>(meshCount)
        repeat(meshCount) {
            val nameLen = buf.int
            val nameBytes = ByteArray(nameLen)
            buf.get(nameBytes)
            val pad = (4 - (nameLen % 4)) % 4
            if (pad > 0) buf.position(buf.position() + pad)
            val name = String(nameBytes, Charsets.UTF_8)

            val minX = buf.float
            val minY = buf.float
            val minZ = buf.float
            val maxX = buf.float
            val maxY = buf.float
            val maxZ = buf.float
            val vCount = buf.int
            val iCount = buf.int

            val vBytes = vCount * VERTEX_STRIDE_BYTES
            val iBytes = iCount * Int.SIZE_BYTES
            val vPos = buf.position()
            if (!include(name)) {
                buf.position(vPos + vBytes + iBytes)
                return@repeat
            }
            val vDirect = ByteBuffer.allocateDirect(vBytes).order(ByteOrder.nativeOrder())
            vDirect.put(raw, vPos, vBytes)
            vDirect.flip()

            val iPos = vPos + vBytes
            val iDirect = ByteBuffer.allocateDirect(iBytes).order(ByteOrder.nativeOrder())
            iDirect.put(raw, iPos, iBytes)
            iDirect.flip()

            buf.position(iPos + iBytes)
            out[name] = PackedMesh3D(name, vCount, iCount, minX, minY, minZ, maxX, maxY, maxZ, vDirect, iDirect)
        }
        return out
    }
}
