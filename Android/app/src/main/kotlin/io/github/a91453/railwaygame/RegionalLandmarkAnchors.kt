package io.github.a91453.railwaygame

import java.io.File
import kotlin.math.abs

// Decision 1979: which of a downloaded region's landmarks the 3D map stands on
// its land, and where. Plain Kotlin, tested without a device; [FilamentMap3D]
// uploads what is chosen here.

/**
 * One landmark of `<regionKey>_anchors.json` (decision 1977): [name] is its mesh
 * in the `.m3da` beside it. [baseHeight] is how high its floor stands over the
 * map's datum, metres, where that is above the ground; not a height over the ground.
 */
data class RegionalLandmarkAnchor(
    val name: String,
    val latitude: Double,
    val longitude: Double,
    val baseHeight: Float,
)

/** A landmark chosen to be drawn, its middle at scene ([sceneX], [sceneZ]). */
internal data class RegionalLandmarkSpot(
    val anchor: RegionalLandmarkAnchor,
    val sceneX: Double,
    val sceneZ: Double,
    val triangles: Int,
)

/**
 * The most landmark triangles kept at once. A triangle is 120 bytes in a pack
 * (three 36-byte vertices and their indices), so this is about 14 MB of buffers,
 * under half of the largest pack (Kyushu's, 38 MB).
 */
internal const val MAX_REGIONAL_LANDMARK_TRIANGLES = 120_000

/** The most landmarks kept at once: each is a draw of its own, and one more for each shadow cascade. */
internal const val MAX_REGIONAL_LANDMARKS = 48

/** Half as much on a 4 GB device ([DeviceMemoryTier.LOW_RAM_4GB]). */
internal const val LOW_RAM_REGIONAL_LANDMARK_TRIANGLES = MAX_REGIONAL_LANDMARK_TRIANGLES / 2
internal const val LOW_RAM_REGIONAL_LANDMARKS = MAX_REGIONAL_LANDMARKS / 2

/** From the middle of the built land to its edge: past it there is no ground to stand on. */
internal const val REGIONAL_LANDMARK_REACH_METRES: Double =
    TerrainHeights3D.HALF_CELLS * TerrainHeights3D.CELL_METRES.toDouble()

/** Every train mesh of a pack is `set-<key>-<role>` (decision 1716); no landmark is. */
private const val TRAIN_MESH_PREFIX = "set-"

/** Far more than any region's file (about 15 KB): a longer one is not an anchors file. */
private const val MAX_ANCHORS_FILE_BYTES = 1L shl 20

fun anchorsFileName(regionKey: String): String = "${regionKey}_anchors.json"

/**
 * The anchors file beside [packFile] (`taiwanSouth_pack.m3da` →
 * `taiwanSouth_anchors.json` in the same folder), whether or not it is there;
 * `null` when [packFile] is not named as a region's pack.
 */
internal fun anchorsFileBeside(packFile: File): File? {
    val pack = RegionalM3daPack.entries.firstOrNull { it.fileName == packFile.name } ?: return null
    return File(packFile.parentFile, anchorsFileName(pack.regionKey))
}

/**
 * The anchors in [jsonText]. One with a field missing or of another kind, a
 * blank name, or a place that is not on the Earth is left out; of two with one
 * name the first is kept. Text that is not a JSON array gives none. Never throws.
 */
fun parseRegionalLandmarkAnchors(jsonText: String): List<RegionalLandmarkAnchor> {
    // Not only exceptions: brackets nested without end overflow the reader's stack.
    val items = runCatching { StyleJson.parse(jsonText) }.getOrNull() as? List<*> ?: return emptyList()
    return items.mapNotNull(::anchorOf).distinctBy { it.name }
}

private fun anchorOf(item: Any?): RegionalLandmarkAnchor? {
    val fields = item as? Map<*, *> ?: return null
    fun number(key: String): Double? = (fields[key] as? StyleJsonNumber)?.text?.toDoubleOrNull()
    val name = (fields["name"] as? String)?.takeIf { it.isNotBlank() } ?: return null
    val latitude = number("latitude")?.takeIf { it in -90.0..90.0 } ?: return null
    val longitude = number("longitude")?.takeIf { it in -180.0..180.0 } ?: return null
    val baseHeight = number("baseHeight")?.toFloat()?.takeIf { it.isFinite() } ?: return null
    return RegionalLandmarkAnchor(name, latitude, longitude, baseHeight)
}

/**
 * The landmarks to draw while the built land's middle is at scene ([focusX],
 * [focusZ]): those with both an anchor and a mesh ([meshTriangles], a pack's
 * meshes and how many triangles each has; its trains are never among them)
 * that stand on that land, nearest first (by name when equally far), until
 * [maxCount]. One that would pass [maxTriangles] is left out and the next
 * nearest that fits is taken. None while [memoryDegraded]
 * ([GuardSnapshot.memoryDegraded]).
 */
internal fun selectRegionalLandmarksForRender(
    anchors: List<RegionalLandmarkAnchor>,
    meshTriangles: Map<String, Int>,
    frame: SceneGeoFrame,
    focusX: Double,
    focusZ: Double,
    memoryDegraded: Boolean,
    maxTriangles: Int = MAX_REGIONAL_LANDMARK_TRIANGLES,
    maxCount: Int = MAX_REGIONAL_LANDMARKS,
    reachMetres: Double = REGIONAL_LANDMARK_REACH_METRES,
): List<RegionalLandmarkSpot> {
    if (memoryDegraded) return emptyList()
    val near = anchors.mapNotNull { anchor ->
        if (anchor.name.startsWith(TRAIN_MESH_PREFIX)) return@mapNotNull null
        val triangles = meshTriangles[anchor.name]?.takeIf { it > 0 } ?: return@mapNotNull null
        val x = frame.sceneX(anchor.longitude)
        val z = frame.sceneZ(anchor.latitude)
        // The land is a square; a place that is not a number is not on it.
        if (!(maxOf(abs(x - focusX), abs(z - focusZ)) <= reachMetres)) return@mapNotNull null
        RegionalLandmarkSpot(anchor, x, z, triangles)
    }.sortedWith(
        compareBy<RegionalLandmarkSpot> {
            val dx = it.sceneX - focusX
            val dz = it.sceneZ - focusZ
            dx * dx + dz * dz
        }.thenBy { it.anchor.name },
    )
    val chosen = ArrayList<RegionalLandmarkSpot>()
    var left = maxTriangles
    for (spot in near) {
        if (chosen.size >= maxCount) break
        if (spot.triangles > left) continue
        chosen += spot
        left -= spot.triangles
    }
    return chosen
}

/** [selectRegionalLandmarksForRender] with the budget and the memory state of [guard] (`null`: no guard, the standard budget). */
internal fun selectRegionalLandmarksForRender(
    anchors: List<RegionalLandmarkAnchor>,
    meshTriangles: Map<String, Int>,
    frame: SceneGeoFrame,
    focusX: Double,
    focusZ: Double,
    guard: GuardSnapshot?,
): List<RegionalLandmarkSpot> {
    val lowRam = guard?.deviceMemoryTier == DeviceMemoryTier.LOW_RAM_4GB
    return selectRegionalLandmarksForRender(
        anchors, meshTriangles, frame, focusX, focusZ,
        memoryDegraded = guard?.memoryDegraded == true,
        maxTriangles = if (lowRam) LOW_RAM_REGIONAL_LANDMARK_TRIANGLES else MAX_REGIONAL_LANDMARK_TRIANGLES,
        maxCount = if (lowRam) LOW_RAM_REGIONAL_LANDMARKS else MAX_REGIONAL_LANDMARKS,
    )
}

/** A landmark mesh's box about its middle, kept without its vertices. */
internal data class LandmarkBox(val minX: Float, val minY: Float, val minZ: Float, val maxX: Float, val maxZ: Float)

internal val PackedMesh3D.landmarkBox: LandmarkBox get() = LandmarkBox(minX, minY, minZ, maxX, maxZ)

/**
 * How high a landmark's floor is set, scene metres: on the ground, or at
 * [baseHeight] where that is higher, as iOS sets it (`landmarkFooting`: the
 * greater of the two, not their sum). The ground is the lowest under the
 * corners of its [box]; one whose foot goes below its floor
 * ([LandmarkBox.minY] under 0) has its floor on the ground at its middle.
 * `null` where there is no ground under its middle.
 */
internal fun regionalLandmarkFloor(
    sceneX: Double,
    sceneZ: Double,
    baseHeight: Float,
    box: LandmarkBox,
    groundAt: (x: Double, z: Double) -> Double,
): Float? {
    var ground = groundAt(sceneX, sceneZ)
    if (!ground.isFinite()) return null
    if (box.minY > -SUNK_FOOT_METRES) {
        for (x in floatArrayOf(box.minX, box.maxX)) for (z in floatArrayOf(box.minZ, box.maxZ)) {
            val corner = groundAt(sceneX + x, sceneZ + z)
            if (corner < ground) ground = corner
        }
    }
    return maxOf(ground.toFloat(), baseHeight)
}

/** A foot this little below the floor is the model's own rounding. */
private const val SUNK_FOOT_METRES = 0.05f

/** A region's landmarks as its two files list them, no mesh read yet. */
internal class RegionalLandmarkPack(
    val pack: RegionalM3daPack,
    private val file: File,
    val anchors: List<RegionalLandmarkAnchor>,
    val meshTriangles: Map<String, Int>,
) {
    /** The meshes of [names], read from the disk; none when it cannot be read any more. Runs off the main thread. */
    fun loadMeshes(names: Set<String>): Map<String, PackedMesh3D> {
        if (names.isEmpty()) return emptyMap()
        return runCatching { Scene3DAsset.loadPack(file) { it in names } }.getOrDefault(emptyMap())
    }
}

/**
 * The landmarks of [source]'s pack; `null` for the bundled or a missing pack, one
 * with no anchors file beside it, or files that cannot be read. Runs off the main
 * thread; never throws.
 */
internal fun loadRegionalLandmarkPack(source: RegionalPackSource?): RegionalLandmarkPack? {
    val onDisk = source as? RegionalPackSource.OnDisk ?: return null
    return runCatching {
        val anchorsFile = anchorsFileBeside(onDisk.file)?.takeIf { it.isFile && it.length() <= MAX_ANCHORS_FILE_BYTES }
            ?: return null
        val anchors = parseRegionalLandmarkAnchors(anchorsFile.readText())
        if (anchors.isEmpty()) null
        else RegionalLandmarkPack(onDisk.pack, onDisk.file, anchors, Scene3DAsset.meshTriangles(onDisk.file))
    }.getOrNull()
}
