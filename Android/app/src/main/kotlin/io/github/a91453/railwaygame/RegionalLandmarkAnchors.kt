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
    /** Decision 2289: what it is to the station it stands over; `null` for no station's building, or a pack from before that. */
    val station: StationLandmark? = null,
)

/** A landmark chosen to be drawn, its middle at scene ([sceneX], [sceneZ]). */
internal data class RegionalLandmarkSpot(
    val anchor: RegionalLandmarkAnchor,
    val sceneX: Double,
    val sceneZ: Double,
    val triangles: Int,
    /** Decision 2289: the scene height of the drawn rails its own go on ([Scene3DMeshData.stationRails]); `null` for none. */
    val rails: Float? = null,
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

/**
 * Decision 1988: the landmarks the bundled Taipei pack draws as one mesh, by the
 * names a regional pack would give them (`AndroidScene3DPack.bundledTaipeiLandmarks`).
 */
internal val BUNDLED_TAIPEI_LANDMARKS: Set<String> = setOf(
    "taipeiMainStation", "shinKongLifeTower", "tw-landmark-taipei-north-gate", "presidentialOffice",
    "ximenRedHouse", "chiangKaiShekMemorialHall", "libertySquareGate", "nationalTheater",
    "nationalConcertHall", "tw-landmark-taipei-east-gate", "tw-landmark-taipei-south-gate", "tw-landmark-taipei-small-south-gate", "taipei101", "sunYatSenMemorialHall",
)

/**
 * Decision 1988: what the bundled landmarks standing beside a downloaded pack's
 * take of the one budget: their [triangles], and their [names], none of which
 * is drawn a second time.
 */
internal data class BundledLandmarkShare(val triangles: Int, val names: Set<String>) {
    companion object {
        val NONE = BundledLandmarkShare(0, emptySet())
    }
}

/**
 * Not drawn here: the woods round eight landmarks, by the names their packs give
 * them. iOS lays each on the map's hillside tree by tree
 * (`Map3DLandmarkRegistration.drapes`); an anchor stands all its trees at one
 * height, so on a slope some are in the air and others in the hill. Decision
 * 1988 left out Zhinan Temple's, decision 1992 the other seven. The landmark
 * each stands round is another mesh, its name without `-grove` (Wenwu Temple's
 * is `tw-wenwu-temple`, decision 2282), and is drawn.
 */
internal val LANDMARKS_NOT_DRAWN: Set<String> = setOf(
    // taipeiNorth: Zhinan Temple.
    "tpe-temple-zhinan-grove",
    // taiwanSouth: Ci'en Pagoda and Wenwu Temple at Sun Moon Lake.
    "tw-cien-pagoda-grove", "tw-wenwu-main-hall-grove",
    // kyushu: Yūtoku Inari, Usa Jingū, Rurikō-ji's pagoda, Karatsu Castle, Munakata Taisha.
    "jp-shrines-yutoku-inari-grove", "oita-usa-jingu-grove", "yamaguchi-rurikoji-pagoda-grove",
    "jp-castles-karatsu-grove", "jp-shrines-munakata-grove",
)

/** From the middle of the built land to its edge: past it there is no ground to stand on. */
internal const val REGIONAL_LANDMARK_REACH_METRES: Double =
    TerrainHeights3D.HALF_CELLS * TerrainHeights3D.CELL_METRES.toDouble()

/** Every train mesh of a pack is `set-<key>-<role>` (decision 1716); no landmark is. */
private const val TRAIN_MESH_PREFIX = "set-"

/** Far more than any region's file (about 15 KB): a longer one is not an anchors file. */
internal const val MAX_ANCHORS_FILE_BYTES = 1L shl 20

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
    return RegionalLandmarkAnchor(name, latitude, longitude, baseHeight, StationLandmark.from(fields["stationSuppression"]))
}

/**
 * The landmarks to draw while the built land's middle is at scene ([focusX],
 * [focusZ]): those with both an anchor and a mesh ([meshTriangles], a pack's
 * meshes and how many triangles each has; its trains are never among them)
 * that stand on that land, nearest first (by name when equally far), until
 * [maxCount]. One that would pass [maxTriangles] is left out and the next
 * nearest that fits is taken. None while [memoryDegraded]
 * ([GuardSnapshot.memoryDegraded]). Both limits hold for these and the
 * [bundled] ones together, and none of those is taken again; nor is one of
 * [LANDMARKS_NOT_DRAWN].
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
    bundled: BundledLandmarkShare = BundledLandmarkShare.NONE,
): List<RegionalLandmarkSpot> {
    if (memoryDegraded) return emptyList()
    val near = anchors.mapNotNull { anchor ->
        if (anchor.name.startsWith(TRAIN_MESH_PREFIX) || anchor.name in LANDMARKS_NOT_DRAWN) return@mapNotNull null
        if (anchor.name in bundled.names) return@mapNotNull null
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
    var left = maxTriangles - bundled.triangles
    for (spot in near) {
        if (chosen.size + bundled.names.size >= maxCount) break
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
    bundled: BundledLandmarkShare = BundledLandmarkShare.NONE,
): List<RegionalLandmarkSpot> {
    val lowRam = guard?.deviceMemoryTier == DeviceMemoryTier.LOW_RAM_4GB
    return selectRegionalLandmarksForRender(
        anchors, meshTriangles, frame, focusX, focusZ,
        memoryDegraded = guard?.memoryDegraded == true,
        maxTriangles = if (lowRam) LOW_RAM_REGIONAL_LANDMARK_TRIANGLES else MAX_REGIONAL_LANDMARK_TRIANGLES,
        maxCount = if (lowRam) LOW_RAM_REGIONAL_LANDMARKS else MAX_REGIONAL_LANDMARKS,
        bundled = bundled,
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
    private val source: RegionalPackSource.Whole,
    val anchors: List<RegionalLandmarkAnchor>,
    val meshTriangles: Map<String, Int>,
) {
    /**
     * Decision 1988: what the bundled Taipei landmarks ([bundledTriangles] of them;
     * 0 when they could not be read) take of this pack's budget: all of it is one
     * budget for northern Taiwan's pack, which stands beside them; nothing for another.
     */
    fun besideBundled(bundledTriangles: Int): BundledLandmarkShare =
        if (pack == RegionalM3daPack.TAIPEI_NORTH && bundledTriangles > 0) {
            BundledLandmarkShare(bundledTriangles, BUNDLED_TAIPEI_LANDMARKS)
        } else {
            BundledLandmarkShare.NONE
        }

    /**
     * Decision 2357: this pack's landmarks of the skyline that have a far model in it, with where each stands.
     * None in a pack from before that.
     */
    val skyline: List<RegionalLandmarkAnchor> = anchors.filter {
        Map3DSkylineBeaconsEngine.beacon(it.name) != null && (meshTriangles[Map3DSkylineBeaconsEngine.MESH_PREFIX + it.name] ?: 0) > 0
    }

    /** The meshes of [names], read where the pack lies; none when it cannot be read any more. Runs off the main thread. */
    fun loadMeshes(names: Set<String>): Map<String, PackedMesh3D> {
        if (names.isEmpty()) return emptyMap()
        return runCatching { source.loadMeshes { it in names } }.getOrDefault(emptyMap())
    }
}

/**
 * The landmarks of [source]'s pack; `null` for the bundled or a missing pack, one
 * with no anchors file beside it, or files that cannot be read. Runs off the main
 * thread; never throws.
 */
internal fun loadRegionalLandmarkPack(source: RegionalPackSource?): RegionalLandmarkPack? {
    val whole = source as? RegionalPackSource.Whole ?: return null
    return runCatching {
        val anchors = parseRegionalLandmarkAnchors(whole.anchorsText() ?: return null)
        if (anchors.isEmpty()) null
        else RegionalLandmarkPack(whole.pack, whole, anchors, whole.meshTriangles())
    }.getOrNull()
}

/**
 * Decision 1988: the landmarks of [region]'s world beside the bundled ones: its own pack's,
 * or, where that one is bundled (northern Taiwan), the pack that adds to it
 * ([RegionalM3daRuntimeResolver.supplementarySourceFor]). `null` when neither is
 * on the device: the bundled ones are drawn alone. Taiwan's come with the game,
 * among [installed]'s assets (decision 2287). The added pack is not opened
 * while [memoryDegraded]. Runs off the main thread; never throws.
 */
internal fun loadRegionalLandmarks(
    region: WorldRegionInfo?,
    packRoot: File?,
    memoryDegraded: Boolean,
    installed: InstalledSceneAssets? = null,
    externalRootFor: (RegionalM3daPack) -> File? = { null },
): RegionalLandmarkPack? {
    loadRegionalLandmarkPack(RegionalM3daRuntimeResolver.sourceFor(region, packRoot, installed, externalRootFor))?.let { return it }
    if (memoryDegraded) return null
    return loadRegionalLandmarkPack(RegionalM3daRuntimeResolver.supplementarySourceFor(region, packRoot, installed, externalRootFor))
}
