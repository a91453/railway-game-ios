package io.github.a91453.railwaygame

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.min

// Decision 2289: the landmarks that are a station's own building. GameCoreC
// leaves out the generic canopy of the stations under them, and the generic
// platforms where they have their own; and their rails are put on the drawn
// ones, as iOS puts them. Plain Kotlin, tested without a device.

/** `stationSuppression` of `<regionKey>_anchors.json` (`AndroidScene3DRegionalPacks.StationSuppression`). */
data class StationLandmark(
    val platforms: Platforms,
    /** How high over its foot the rails it was built round are; `null` for none. */
    val railHeight: Float?,
    /** How high over its foot it keeps its own heights while those rails are put on the drawn ones. */
    val keepsBelow: Float,
    /** The highest over its foot the drawn rails may be to be those; `null` for any. */
    val maxRailAboveGround: Float?,
    /** How far beside its outline the middle of a platform of its station may be. */
    val platformReach: Float,
    /** How far its foot is under its floor. */
    val sink: Float,
    /** Its convex outline: x east and z south of its place, metres, corner after corner. */
    val footprint: List<Float>,
) {
    /** Which generic platforms it takes the place of: `RG_SUPPRESS_PLATFORMS_*`. */
    enum class Platforms(val key: String, val code: Int) { NONE("none", 0), ELEVATED("elevated", 1), ALL("all", 2) }

    companion object {
        /** `RG_SUPPRESSED_STATION_HEAD`: how many numbers [pack] writes before a landmark's outline. */
        const val HEAD = 9
        private const val MOST_CORNERS = 256

        /** What [value], an anchor's `stationSuppression`, says; `null` for one that is missing or not whole. */
        internal fun from(value: Any?): StationLandmark? {
            val fields = value as? Map<*, *> ?: return null
            fun metres(key: String): Float? = (fields[key] as? StyleJsonNumber)?.text?.toFloatOrNull()?.takeIf { it.isFinite() && it >= 0f }
            val platforms = Platforms.entries.firstOrNull { it.key == fields["suppressesPlatforms"] } ?: return null
            val corners = fields["footprint"] as? List<*> ?: return null
            if (corners.size !in 3..MOST_CORNERS) return null
            val footprint = corners.flatMap { corner ->
                val place = (corner as? List<*>)?.map { (it as? StyleJsonNumber)?.text?.toFloatOrNull()?.takeIf(Float::isFinite) }
                if (place == null || place.size != 2 || null in place) return null
                place.filterNotNull()
            }
            // A height that is there but no height: not read as "none", which would stand it another way.
            for (key in listOf("railHeight", "maxRailAboveGround")) if (fields[key] != null && metres(key) == null) return null
            return StationLandmark(
                platforms, metres("railHeight"), metres("keepsBelow") ?: 0f, metres("maxRailAboveGround"),
                metres("platformReach") ?: 0f, metres("sink") ?: 0f, footprint,
            )
        }

        /** [anchors]' station landmarks as [GameCoreNative.setSuppressedStations] takes them; the others are passed over. */
        internal fun pack(anchors: List<RegionalLandmarkAnchor>): DoubleArray {
            val out = ArrayList<Double>()
            for (anchor in anchors) {
                val own = anchor.station ?: continue
                out += listOf(
                    anchor.latitude, anchor.longitude, anchor.baseHeight.toDouble(), own.sink.toDouble(), own.platforms.code.toDouble(),
                    own.railHeight?.toDouble() ?: Double.NaN, own.maxRailAboveGround?.toDouble() ?: Double.NaN,
                    own.platformReach.toDouble(), (own.footprint.size / 2).toDouble(),
                )
                own.footprint.mapTo(out) { it.toDouble() }
            }
            return out.toDoubleArray()
        }
    }
}

/**
 * How a station landmark's heights are changed so that its rails lie on the
 * drawn ones (`Map3DScene.Builder.StationLandmarkPlace.stood`): from [keeps] to
 * [model] stretched to reach [drawn], over that moved as much. All over its
 * foot, which is [sink] under its floor.
 */
internal data class StationRailFit(val model: Float, val drawn: Float, val keeps: Float, val sink: Float) {
    /** Where what was [y] over its floor goes. */
    fun height(y: Float): Float {
        val up = y + sink
        if (up <= keeps) return y
        val to = if (up < model) keeps + (up - keeps) * (drawn - keeps) / (model - keeps) else up + drawn - model
        return to - sink
    }

    /** [mesh] so changed; its normals stay as iOS leaves them. The one given is left alone. */
    fun fitted(mesh: PackedMesh3D): PackedMesh3D {
        val from = mesh.vertices.duplicate().order(ByteOrder.nativeOrder()).apply { rewind() }
        val vertices = ByteBuffer.allocateDirect(from.remaining()).order(ByteOrder.nativeOrder())
        vertices.put(from)
        vertices.rewind()
        for (vertex in 0 until min(mesh.vertexCount, vertices.limit() / Scene3DAsset.VERTEX_STRIDE_BYTES)) {
            val at = vertex * Scene3DAsset.VERTEX_STRIDE_BYTES + Float.SIZE_BYTES
            vertices.putFloat(at, height(vertices.getFloat(at)))
        }
        return PackedMesh3D(
            mesh.name, mesh.vertexCount, mesh.indexCount, mesh.minX, height(mesh.minY), mesh.minZ, mesh.maxX, height(mesh.maxY), mesh.maxZ,
            vertices, mesh.indices,
        )
    }

    companion object {
        /**
         * [landmark] with its floor at [floor], where the drawn rails are at
         * [rails] (both scene heights, [Scene3DMeshData.stationRails]); `null`
         * with none there, or where it needs no change.
         */
        fun of(landmark: StationLandmark?, floor: Float, rails: Float?): StationRailFit? {
            val model = landmark?.railHeight ?: return null
            if (rails == null || !rails.isFinite() || model <= 0f) return null
            val drawn = rails - (floor - landmark.sink)
            val keeps = min(landmark.keepsBelow, model / 2)
            if (drawn == model || drawn <= keeps) return null
            return StationRailFit(model, drawn, keeps, landmark.sink)
        }
    }
}
