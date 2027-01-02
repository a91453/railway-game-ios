package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DStreetLifeEngine.SpecialKind
import io.github.a91453.railwaygame.Map3DStreetLifeEngine.StreetModel
import java.nio.BufferUnderflowException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * Decision 2335: the street vehicles' meshes, read from the bytes
 * `Android/street/pack_street_vehicles.py` packs at build time out of the iOS
 * app's own ones. [mesh] makes the vertices the 3D map draws: x ahead, y up, z
 * to the right, metres, the vehicle's own paint already in them (iOS mixes it
 * in its shader). Lamps glow at night by themselves. The regions' own lorries
 * and taxis are made here ([StreetRegionalVehicles], decision 2343).
 */
internal class StreetVehicleMeshes private constructor(private val shapes: Array<Shape>) {
    class Shape(
        val name: String,
        val paints: IntArray,
        val lamps: BooleanArray,
        /** x, y, z of each point, as drawn. */
        val points: FloatArray,
        /** a, b, c and the paint of each triangle. */
        val faces: IntArray,
    ) {
        val isTinted = paints.any { it ushr 24 == 0 }
    }

    /** How many triangles mesh [index] has. */
    fun triangles(index: Int): Int = shapes[index].faces.size / 4

    /** The paint to ask [mesh] for: 0 where the vehicle takes none, so all of its kind share one mesh. */
    fun paintOf(index: Int, tint: Int): Int = if (shapes[index].isTinted) tint else 0

    /** Mesh [index] ([Map3DStreetLifeEngine.mesh]) painted [tint] (ABGR). */
    fun mesh(index: Int, tint: Int): PackedMesh3D {
        val shape = shapes[index]
        val faces = shape.faces
        val points = shape.points
        val vertices = ByteBuffer.allocateDirect(faces.size / 4 * 3 * VERTEX_BYTES).order(ByteOrder.nativeOrder())
        val indices = ByteBuffer.allocateDirect(faces.size / 4 * 3 * 4).order(ByteOrder.nativeOrder())
        val low = FloatArray(3) { Float.POSITIVE_INFINITY }
        val high = FloatArray(3) { Float.NEGATIVE_INFINITY }
        var count = 0
        for (face in faces.indices step 4) {
            fun edge(corner: Int, axis: Int) = points[faces[face + corner] * 3 + axis] - points[faces[face] * 3 + axis]
            val nx = edge(1, 1) * edge(2, 2) - edge(1, 2) * edge(2, 1)
            val ny = edge(1, 2) * edge(2, 0) - edge(1, 0) * edge(2, 2)
            val nz = edge(1, 0) * edge(2, 1) - edge(1, 1) * edge(2, 0)
            val size = sqrt(nx * nx + ny * ny + nz * nz)
            if (!(size > 0f)) continue
            val tangent = SantaSleighMesh.tangent(nx / size, ny / size, nz / size)
            val paint = shape.paints[faces[face + 3]]
            val colour = if (paint ushr 24 == 0) tint or OPAQUE else paint
            for (corner in 0..2) {
                for (axis in 0..2) {
                    val place = points[faces[face + corner] * 3 + axis]
                    vertices.putFloat(place)
                    low[axis] = minOf(low[axis], place)
                    high[axis] = maxOf(high[axis], place)
                }
                tangent.forEach(vertices::putShort)
                vertices.putInt(colour)
                vertices.putFloat(0f).putFloat(0f)
                vertices.putInt(if (shape.lamps[faces[face + 3]]) GLOWING else 0)
                indices.putInt(count++)
            }
        }
        vertices.flip()
        indices.flip()
        return PackedMesh3D("street_${shape.name}", count, count, low[0], low[1], low[2], high[0], high[1], high[2], vertices, indices)
    }

    companion object {
        const val ASSET = "street/vehicles.bin"

        /** `SURF_GLOWING` in `map3d_vertex.mat`. */
        private const val GLOWING = 4
        private const val VERTEX_BYTES = 36
        private const val OPAQUE = 0xFF shl 24

        /** What the packed file, or [StreetRegionalVehicles], calls each mesh, in [Map3DStreetLifeEngine.mesh]'s order. */
        val NAMES: List<String> = arrayOfNulls<String>(Map3DStreetLifeEngine.MESHES).also { names ->
            for (model in StreetModel.entries) names[Map3DStreetLifeEngine.mesh(model)] = model.swiftName
            for (kind in SpecialKind.entries) {
                names[Map3DStreetLifeEngine.mesh(kind, far = false)] = kind.meshKey
                if (!kind.meshKey.endsWith("-far")) names[Map3DStreetLifeEngine.mesh(kind, far = true)] = kind.meshKey + "-far"
            }
        }.mapIndexed { index, name -> requireNotNull(name) { "Missing street vehicle mesh name at index $index" } }

        /** The meshes, or `null` when [bytes] are not theirs, all of them. */
        fun decode(bytes: ByteArray): StreetVehicleMeshes? {
            val found = HashMap<String, Shape>()
            val source = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            fun u8() = source.get().toInt() and 0xFF
            fun u16() = source.getShort().toInt() and 0xFFFF
            try {
                while (source.hasRemaining()) {
                    val name = String(ByteArray(u8()).also(source::get), Charsets.US_ASCII)
                    val lamps = BooleanArray(u8())
                    val paints = IntArray(lamps.size) { paint -> source.getInt().also { lamps[paint] = u8() != 0 } }
                    val points = FloatArray(u16() * 3)
                    for (point in points.indices step 3) {
                        // x ahead, y left, z up turned to x ahead, y up, z right.
                        points[point] = source.getShort() / 1_000f
                        points[point + 2] = -source.getShort() / 1_000f
                        points[point + 1] = source.getShort() / 1_000f
                    }
                    val faces = IntArray(u16() * 4) { if (it % 4 == 3) u8() else u16() }
                    for (at in faces.indices) if (faces[at] >= if (at % 4 == 3) paints.size else points.size / 3) return null
                    found[name] = Shape(name, paints, lamps, points, faces)
                }
            } catch (e: BufferUnderflowException) {
                return null
            }
            for (isFar in listOf(false, true)) {
                val saloon = found[if (isFar) SpecialKind.SEDAN_FAR.meshKey else StreetModel.CAR.swiftName] ?: return null
                for (kind in Map3DStreetLifeEngine.REGIONAL_KINDS) StreetRegionalVehicles.shape(kind, isFar, saloon).let { found[it.name] = it }
            }
            return StreetVehicleMeshes(Array(NAMES.size) { found[NAMES[it]] ?: return null })
        }
    }
}
