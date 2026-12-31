package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.atan2
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Decision 2325: the 3D map as the postcards' rules read it ([RailPassportPhotoEvaluator]): the
 * landmarks of the land now drawn, the city's buildings and the ground between them and the camera.
 * Read from the drawn mesh itself, so what hides a landmark in the rules hides it in the picture.
 * Made and asked off the main thread.
 */
internal class PhotoPostcards private constructor(
    val landmarks: List<Sight.Landmark>,
    val roofs: List<RailPassportOccluders.Roof>,
    private val ground: Map3DBuildingInspectionEngine.Ground,
) {
    /** What to do next for the postcard nearest to [sight]; `null` with none about. */
    fun guidance(sight: PhotoSight, standing: PhotoLandmarks, progress: RailPassportProgress): RailPassportPhotoEvaluator.Guidance? =
        RailPassportPhotoEvaluator.nearestGuidance(
            sight.camera, sight.place, around { standing.mayGuide(it.id, Sight.distance(sight.camera.eye, it)) }, progress,
        )

    /** The postcards a picture taken from [sight] is: of landmarks it shows, and no others. */
    fun capture(sight: PhotoSight, standing: PhotoLandmarks, progress: RailPassportProgress): RailPassportPhotoEvaluator.Capture =
        RailPassportPhotoEvaluator.evaluateCapture(sight.camera, sight.place, around { it.id in standing.drawn }, progress)

    private fun around(isThere: (Sight.Landmark) -> Boolean) = RailPassportPhotoEvaluator.Surroundings(landmarks.filter(isThere)) { eye, landmark ->
        RailPassportOccluders.between(eye, landmark, roofs, emptyList(), ground)
    }

    companion object {
        /** GameCoreC's ground height where the ground is not mapped, metres. */
        private const val UNMAPPED_GROUND = 6f

        /** The ground of [heights], a number everywhere. */
        fun ground(heights: TerrainHeights3D?) = Map3DBuildingInspectionEngine.Ground { x, z ->
            heights?.heightAt(x.toDouble(), z.toDouble())?.toFloat()?.takeIf { it.isFinite() } ?: UNMAPPED_GROUND
        }

        /** The postcards of the world [region] is, whose drawn [mesh] is laid by [frame]; `null` for a map with no place on the Earth. */
        fun of(region: WorldRegionInfo?, frame: SceneGeoFrame?, mesh: Scene3DMeshData?): PhotoPostcards? {
            if (region == null || frame == null) return null
            val ground = ground(mesh?.let { TerrainHeights3D.of(it.vertices, it.vertexCount) })
            return PhotoPostcards(
                landmarks = landmarks(region, frame, ground),
                roofs = mesh?.let { roofs(it.vertices, it.vertexCount) }.orEmpty(),
                ground = ground,
            )
        }

        private fun landmarks(region: WorldRegionInfo, frame: SceneGeoFrame, ground: Map3DBuildingInspectionEngine.Ground): List<Sight.Landmark> {
            if (region.boundsWidth !in 1..CatalogWorldBounds.MAXIMUM_SIDE || region.boundsHeight !in 1..CatalogWorldBounds.MAXIMUM_SIDE) return emptyList()
            val bounds = CatalogWorldBounds(region.boundsWidth, region.boundsHeight)
            val anchor = GeoAnchor.create(region.anchorLatitudeE7, region.anchorLongitudeE7) ?: return emptyList()
            val world = RealTrainMotionEngine.WorldFrame.of(anchor, bounds)
            // Where the scene's origin is in the world, from the anchor's own place in both.
            val space = Map3DFollowEngine.Space(
                originX = world.middleX - frame.sceneX(region.anchorLongitudeE7 / 1e7) * Map3DFollowEngine.METRE,
                originY = world.middleY - frame.sceneZ(region.anchorLatitudeE7 / 1e7) * Map3DFollowEngine.METRE,
            )
            return RailPassportLandmarks.landmarks(world, bounds, space, ground)
        }

        /**
         * The city's buildings in the mesh of [vertexCount] packed vertices, by their roofs: GameCoreC's
         * `addBuildings` lays each as `addBox` does, a concrete top of four corners and then its urban walls.
         */
        fun roofs(vertices: ByteBuffer, vertexCount: Int): List<RailPassportOccluders.Roof> {
            val data = vertices.duplicate().order(ByteOrder.nativeOrder())
            val count = min(vertexCount, data.limit() / VERTEX_BYTES)
            fun number(vertex: Int, axis: Int) = data.getFloat(vertex * VERTEX_BYTES + axis * 4)
            fun surface(vertex: Int) = data.getInt(vertex * VERTEX_BYTES + META_AT) and 0xFF
            fun isBox(at: Int): Boolean {
                if (surface(at) != CONCRETE || surface(at + 3) != CONCRETE) return false
                if (surface(at + 4) != FLOOR_WALL && surface(at + 4) != CURTAIN_WALL) return false
                val top = number(at, 1)
                return top.isFinite() && (1..3).all { abs(number(at + it, 1) - top) < 0.01f }
            }
            val found = ArrayList<RailPassportOccluders.Roof>()
            var at = 0
            while (at + BOX_VERTICES <= count) {
                if (!isBox(at)) {
                    at += 1
                    continue
                }
                found += RailPassportOccluders.Roof(List(4) { RailPassportOccluders.Corner(number(at + it, 0), number(at + it, 2)) }, number(at, 1))
                at += BOX_VERTICES
            }
            return found
        }

        /** `RGVertex3D`'s size and where its `meta` is; `RGVertexSurface`'s codes; `addBox`'s top and four sides. */
        const val VERTEX_BYTES = 36
        const val META_AT = 32
        const val FLOOR_WALL = 10
        const val CURTAIN_WALL = 11
        const val CONCRETE = 14
        const val BOX_VERTICES = 20

        /**
         * The camera of a picture drawn from [eye] through a lens [lensDegrees] tall on a [width] by
         * [height] view, as the postcards' rules read one; `null` when it looks nowhere.
         */
        fun camera(eye: SpeedSense3D.Eye, lensDegrees: Double, width: Int, height: Int): Map3DFollowEngine.Camera? {
            val x = eye.targetX - eye.x
            val y = eye.targetY - eye.y
            val z = eye.targetZ - eye.z
            val distance = sqrt(x * x + y * y + z * z)
            if (!(distance > 0.0) || !distance.isFinite() || !lensDegrees.isFinite() || lensDegrees <= 0.0) return null
            return Map3DFollowEngine.Camera(
                target = Point(eye.targetX.toFloat(), eye.targetY.toFloat(), eye.targetZ.toFloat()),
                distance = distance.toFloat(),
                heading = atan2(x, -z).toFloat(),
                viewport = Map3DFollowEngine.Viewport(width.toFloat(), height.toFloat()),
                pitch = acos((-y / distance).coerceIn(-1.0, 1.0)).toFloat(),
                lens = Math.toRadians(lensDegrees).toFloat(),
            )
        }
    }
}

/**
 * Which landmarks stand in the 3D map, by their postcards' ids: those it draws now, and all that the
 * installed scenes have for the region. Android draws those of the land round the camera alone, so a
 * landmark's place may be in view with nothing standing there.
 */
internal data class PhotoLandmarks(val drawn: Set<String>, val listed: Set<String>) {
    /** Whether to lead the player to [id], [away] metres off: it is seen, or far enough to be drawn on the way there. */
    fun mayGuide(id: String, away: Float): Boolean = id in drawn || (id in listed && away > RailPassportEngine.FARTHEST)

    companion object {
        val NONE = PhotoLandmarks(emptySet(), emptySet())

        /** Two older landmarks go by other names in the scenes than on their postcards. */
        private val POSTCARDS = mapOf("taipei101" to "taipei-101", "kaohsiung85SkyTower" to "kaohsiung-85-sky-tower")

        /** By the scenes' names of their meshes. */
        fun of(drawn: Collection<String>, listed: Collection<String>): PhotoLandmarks {
            fun ids(names: Collection<String>) = names.mapTo(HashSet()) { POSTCARDS[it] ?: it }
            return PhotoLandmarks(ids(drawn), ids(drawn) + ids(listed))
        }
    }
}
