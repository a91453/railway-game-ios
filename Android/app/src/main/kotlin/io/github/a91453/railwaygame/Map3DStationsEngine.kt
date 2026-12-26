package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import kotlin.math.abs

/*
 * Decision 2221 (Android 1:1 pure-rule port of
 * `Sources/GamePresentation/Map3DStations.swift`, 1,409 lines, Swift 6.4.4):
 *
 * - `Map3DStationKit` station layout matching (`recipe`, `suits`, `hasHouse`,
 *   `canopyShare`, `expansionSignature`, `houseLook`, `farColours`)
 * - `StationKitBuilder` station houses (`house`, `expansionWings`,
 *   `platformCanopy`) with exact vertex bounds & geometry recording
 * - `Map3DScene.Builder` station state, `LaidPlatform`, `shellLines`,
 *   `addStations`, `outlining`, `indexTrackOutline`, `onTrack`, `distance`,
 *   `underRailway`, `addShopStreets`, `addCanopies`, `oldCanopy`,
 *   `addOldCanopy`, `addHouse`, `drawnGroundRange`, `roomBeside`,
 *   `besidePlatforms`, `registerExcludedRealFootprints`, `alignedBeside`,
 *   `isClearOfOpenTrack`, `isFootprintClearOfTracks`, `bestBeside`,
 *   `planUndergroundExits`, `planExitsForStation`, `addEntrances`
 * - `StationOutline` expanded convex footprint overlap & segment crossing.
 *
 * Single top-level `internal object`; all new types are nested inside. Uses
 * JDK 17 deterministic APIs (`StrictMath`, `LinkedHashMap`, `LinkedHashSet`).
 * Change Swift first: `Map3DStationsGroundTrainsEnginesTest` locks the Swift
 * source and checks cross-language Swift 6.4.4 golden parity.
 */
internal object Map3DStationsEngine {
    // region Constants

    /** Swift `Float.pi`, rounded toward zero (one ULP below `Math.PI.toFloat()`). */
    const val PI_FLOAT: Float = 3.1415925f

    /** World units in one metre (`WorldCoordinate.unitsPerMetre`). */
    const val METRE: Double = 64.0

    /** Cell side length in world units (`Land.cellLength`). */
    const val CELL_LENGTH: Double = 4_096.0

    /** Scene chunk side length in metres (`Map3DScene.chunkSize`). */
    const val CHUNK_SIZE: Float = 512f

    /** Track rail lift in metres (`Map3DScene.railLift`). */
    const val RAIL_LIFT: Float = 0.85f

    /** Platform top height above rail in metres (`Map3DScene.Builder.platformHeight`). */
    const val PLATFORM_HEIGHT: Float = 1.15f

    /** Platform edge distance from track centre in metres (`Map3DScene.Builder.platformEdge`). */
    const val PLATFORM_EDGE: Float = 1.6f

    /** Default platform width in metres (`Map3DScene.Builder.platformWidth`). */
    const val PLATFORM_WIDTH: Float = 3.2f

    /** Far canopy ribbon lift in metres (`Map3DScene.Builder.canopyHeight`). */
    const val CANOPY_HEIGHT: Float = 4.4f

    /** Maximum distance (metres) for matching a real station recipe (`Map3DStationKit.realReach`). */
    const val REAL_REACH: Double = 300.0

    /** Extra margin (metres) around station footprints for clearing real buildings (`stationOutlineMargin`). */
    const val STATION_OUTLINE_MARGIN: Float = 2.8f

    /** Clearance (metres) around open tracks for clearing real buildings (`trackClearance`). */
    const val TRACK_CLEARANCE: Float = 4.5f

    /** Structure gauge half-width (metres) for aligned studio station houses (`alignedHouseTrackClearance`). */
    const val ALIGNED_HOUSE_TRACK_CLEARANCE: Float = 2.2f

    /** Canopy share for unexpanded, concourse, and hall stations (`Map3DStationKit.canopyShare`). */
    const val CANOPY_SHARE_BASE: Float = 0.6f
    const val CANOPY_SHARE_CONCOURSE: Float = 0.8f
    const val CANOPY_SHARE_HALL: Float = 0.95f

    /** Station house restyle strength (`Map3DStationKit.houseLook = Map3DLook.close`). */
    val HOUSE_LOOK: LookStrength = LookStrength(floor = 0.25, share = 0.73, saturation = 0.95)

    /** Night ground light pool around stations (`Map3DNight.stationPool`). */
    const val STATION_POOL_RADIUS: Float = 48f
    const val STATION_POOL_STRENGTH: Float = 0.45f

    /** Minimum platform count considered a big station for winter lights (`Map3DWinterLights.bigPlatforms`). */
    const val BIG_PLATFORMS: Int = 3

    /** Exterior study cover distance (`Map3DStationExteriors.exteriorCovers`). */
    const val EXTERIOR_COVERS: Float = 40f

    /** Japan old ground station canopy constants (`Map3DOldGroundStation`). */
    const val OLD_CANOPY_UNIT: Float = 20f
    const val OLD_SIDE_CANOPY_WIDTH: Float = 2.88f
    const val OLD_ISLAND_CANOPY_WIDTH: Float = 6f

    /** Modular underground station entrance constants (`Map3DOldUndergroundStation`). */
    const val ENTRANCE_CUTOUT_MIN_X: Float = -3.75f
    const val ENTRANCE_CUTOUT_MAX_X: Float = 0.0f
    const val ENTRANCE_CUTOUT_MIN_Y: Float = -0.80f
    const val ENTRANCE_CUTOUT_MAX_Y: Float = 0.80f
    const val ENTRANCE_PAVILION_MIN_X: Float = -5.0f
    const val ENTRANCE_PAVILION_MAX_X: Float = 0.0f
    const val ENTRANCE_PAVILION_MIN_Y: Float = -1.0f
    const val ENTRANCE_PAVILION_MAX_Y: Float = 1.0f
    const val DOME_RAIL_LOCAL_Z: Float = 0.80f
    const val PLINTH_TUCK: Float = 0.3f

    /** Winter light string positions on stair exits (`Map3DWinterLights.exitStrings`). */
    val EXIT_STRINGS: List<Point> = listOf(Point(0f, 2.8f, -1.9f), Point(0f, 2.8f, 1.9f))

    /** Unit vector pointing straight up (`Map3DPoint.up`). */
    val UP: Point = Point(0f, 1f, 0f)

    /** Up by `RAIL_LIFT` (`Map3DScene.Builder.lifted`). */
    val LIFTED: Point = Point(0f, RAIL_LIFT, 0f)

    /** Ten directions around a unit circle (`Map3DProp.poolRing`). */
    val POOL_RING: List<Point> = List(10) { index ->
        val angle = index.toFloat() * 2f * PI_FLOAT / 10f
        Point(cosf(angle), 0f, sinf(angle))
    }

    /** Palette colours referenced by `Map3DStations.swift` (ABGR layout of `Map3DColor.rgb`). */
    val COLOR_STONE: UInt = rgb(0xBFBBB2u)
    val COLOR_TEMPLE_RIDGE: UInt = rgb(0xC64C36u)
    val COLOR_TILE_WHITE: UInt = rgb(0xEDEFF0u)
    val COLOR_GYM_GREEN: UInt = rgb(0x5E8F86u)
    val COLOR_COUNTERS_1: UInt = rgb(0x8E6E52u)
    val COLOR_BRICK: UInt = rgb(0xB8735Au)
    val COLOR_SCHOOL_WALLS: UInt = rgb(0xEFE5CFu)
    val COLOR_ARCADE: UInt = rgb(0x6F6A64u)
    val COLOR_TIN_ROOFS_2: UInt = rgb(0xA6A8A3u)
    val COLOR_CONCRETE: UInt = rgb(0xCFCBC2u)
    val COLOR_PLAZA: UInt = rgb(0xEAD9BFu)
    val COLOR_CANOPY: UInt = rgb(0x2F6DB5u)
    val COLOR_GLAZING: UInt = rgb(0x9DB3C2u)
    val COLOR_TANK_STAND: UInt = rgb(0x6E747Bu)
    val COLOR_LAMP_LIGHT: UInt = rgb(0xFFE3B0u)

    // endregion

    // region Swift-exact numeric helpers

    internal fun rgb(hex: UInt): UInt {
        val red = (hex shr 16) and 0xFFu
        val green = (hex shr 8) and 0xFFu
        val blue = hex and 0xFFu
        return red or (green shl 8) or (blue shl 16) or (0xFFu shl 24)
    }

    internal fun sinf(x: Float): Float = StrictMath.sin(x.toDouble()).toFloat()

    internal fun cosf(x: Float): Float = StrictMath.cos(x.toDouble()).toFloat()

    internal fun sqrtf(x: Float): Float = StrictMath.sqrt(x.toDouble()).toFloat()

    internal fun hypotf(x: Float, y: Float): Float = StrictMath.hypot(x.toDouble(), y.toDouble()).toFloat()

    internal fun swiftMin(x: Float, y: Float): Float = if (y < x) y else x

    internal fun swiftMax(x: Float, y: Float): Float = if (y >= x) y else x

    internal fun swiftFloorInt(value: Double): Int = StrictMath.floor(value).toInt()

    internal fun swiftCeilInt(value: Float): Int = StrictMath.ceil(value.toDouble()).toInt()

    internal fun swiftRoundedInt(value: Float): Int {
        val v = value.toDouble()
        val size = kotlin.math.abs(v)
        val whole = StrictMath.floor(size)
        val rounded = if (size - whole >= 0.5) whole + 1.0 else whole
        return (if (v < 0.0) -rounded else rounded).toInt()
    }

    // endregion

    // region Data models

    data class LookStrength(val floor: Double, val share: Double, val saturation: Double)

    data class FarColours(val wall: UInt, val roof: UInt)

    data class ChunkKey(val column: Int, val row: Int) : Comparable<ChunkKey> {
        override fun compareTo(other: ChunkKey): Int =
            if (row != other.row) row.compareTo(other.row) else column.compareTo(other.column)
    }

    data class Point2D(val x: Double, val z: Double)

    enum class BuildingsLook { TAIWAN, NORDIC, HONG_KONG, JAPAN }

    enum class TrackStructure { SURFACE, ELEVATED, BRIDGE, TUNNEL }

    enum class Profile(val rawValue: String) {
        TAIPEI("taipei"),
        TAICHUNG("taichung"),
        KAOHSIUNG("kaohsiung"),
        HSINCHU("hsinchu"),
        TAINAN("tainan"),
        CHIAYI("chiayi"),
        KEELUNG("keelung"),
        NANGANG("nangang"),
        BANQIAO("banqiao"),
        HUALIEN("hualien"),
        TAITUNG("taitung"),
        ZUOYING("zuoying"),
        HSR_TAICHUNG("hsrTaichung"),
        HSR_TAOYUAN("hsrTaoyuan"),
        HSR_HSINCHU("hsrHsinchu"),
        HSR_TAINAN("hsrTainan"),
        TIMBER("timber"),
        HERITAGE("heritage"),
        COAST_TIMBER("coastTimber"),
        BAOAN("baoan"),
        JIJI("jiji"),
        FORMOSA("formosa"),
        CENTRAL_PARK("centralPark"),
        REGIONAL("regional"),
        HALT("halt"),
        ELEVATED("elevated"),
        UNDERGROUND("underground"),
        LIGHT_RAIL("lightRail"),
        HIGH_SPEED("highSpeed"),
    }

    data class KitStation(
        val id: String,
        val name: String,
        val system: String,
        val latitude: Double,
        val longitude: Double,
        val lines: List<String>,
        val profile: Profile,
        val tier: Int,
        val seed: UInt,
        val planned: Boolean,
        val isLandmark: Boolean,
    )

    sealed interface Layout {
        data class Surface(val platforms: Int, val longest: Float) : Layout
        data object Elevated : Layout
        data object Underground : Layout
    }

    /** Minimal game station projection read by `Map3DStations.swift`. */
    data class GameStationInfo(
        val id: StationID,
        val name: String = "",
        val isDepot: Boolean = false,
        val isSignal: Boolean = false,
        val expansion: StationExpansion? = null,
        val commerce: StationCommerceLevel? = null,
    )

    data class SnapshotPlatform(
        val station: StationID,
        val edge: TrackEdgeID,
        val structure: TrackStructure,
        val points: List<WorldCoordinate>,
    )

    data class SnapshotEdgeSpan(
        val kind: TrackSectionKind,
        val start: Long,
        val end: Long,
        val points: List<WorldCoordinate>,
    )

    data class Snapshot(
        val platforms: List<SnapshotPlatform> = emptyList(),
        val edgeSpans: List<SnapshotEdgeSpan> = emptyList(),
    )

    data class LaidPlatform(
        val station: StationID,
        val line: List<Point>,
        val offset: Float,
        val width: Float,
        val structure: TrackStructure,
        val island: Boolean = false,
        val edge: TrackEdgeID? = null,
        val modulesForward: Boolean? = null,
        val tramStop: Boolean = false,
        val drops: Pair<List<Float>, List<Float>>? = null,
        val onDeck: Boolean = false,
    )

    data class TrackLine(val points: List<Point>, val kind: TrackSectionKind)

    data class Bounds3D(val min: Point, val max: Point)

    data class PathSample(val point: Point, val along: Point, val right: Point)

    /** Exact port of `Map3DStreetLife.Path` (`Map3DStreetLife.swift`). */
    class Path private constructor(
        val points: List<Point>,
        val rights: List<Point>,
        val distances: List<Float>,
    ) {
        val length: Float get() = distances.lastOrNull() ?: 0f

        fun at(distance: Float): PathSample {
            val d = swiftMin(swiftMax(distance, 0f), length)
            var low = 0
            var high = distances.size - 1
            while (high - low > 1) {
                val middle = (low + high) / 2
                if (distances[middle] <= d) low = middle else high = middle
            }
            val a = points[low]
            val b = points[high]
            val span = distances[high] - distances[low]
            val t = if (span > 0f) (d - distances[low]) / span else 0f
            val along = Point(b.x - a.x, 0f, b.z - a.z).normalized ?: Point(1f, 0f, 0f)
            val right = Point(-along.z, 0f, along.x)
            return PathSample(a + (b - a) * t, along, right)
        }

        companion object {
            fun of(points: List<Point>): Path? {
                val kept = ArrayList<Point>(points.size)
                for (point in points) {
                    if (kept.isEmpty() || (kept.last() - point).length > 0.05f) {
                        kept.add(point)
                    }
                }
                if (kept.size < 2) return null
                val distances = ArrayList<Float>(kept.size)
                distances.add(0f)
                for (index in 1 until kept.size) {
                    val a = kept[index - 1]
                    val b = kept[index]
                    distances.add(distances[index - 1] + Point(b.x - a.x, 0f, b.z - a.z).length)
                }
                val total = distances.lastOrNull() ?: return null
                if (total < 1f) return null
                return Path(kept, acrossDirections(kept), distances)
            }
        }
    }

    /** Exact port of `Map3DMesh.acrossDirections` (`Map3DGeometry.swift`). */
    fun acrossDirections(line: List<Point>): List<Point> {
        fun level(a: Point, b: Point): Point? = Point(b.x - a.x, 0f, b.z - a.z).normalized
        val pieces = ArrayList<Point?>(maxOf(0, line.size - 1))
        for (index in 0 until line.size - 1) {
            pieces.add(level(line[index], line[index + 1]))
        }
        var fallback = pieces.firstOrNull { it != null } ?: Point(0f, 0f, -1f)
        return List(line.size) { index ->
            val before = if (index > 0) pieces[index - 1] else null
            val after = if (index < pieces.size) pieces[index] else null
            val first = before ?: after ?: fallback
            val second = after ?: before ?: fallback
            val direction = (first + second).normalized ?: fallback
            fallback = direction
            Point(-direction.z, 0f, direction.x)
        }
    }

    /** Exact port of `Map3DScene.Builder.middle(of:share:)` (`Map3DScenePlatforms.swift`). */
    fun middle(line: List<Point>, share: Float): List<Point> {
        val path = Path.of(line) ?: return line
        val from = path.length * (1f - share) / 2f
        val to = path.length - from
        val points = ArrayList<Point>()
        points.add(path.at(from).point)
        for (index in path.points.indices) {
            val distance = path.distances[index]
            if (distance > from && distance < to) points.add(path.points[index])
        }
        points.add(path.at(to).point)
        return points
    }

    // endregion

    // region Map3DStationKit rules

    /**
     * Exact port of `Map3DStationKit.recipe(for:at:layout:frame:)`.
     * Matches the nearest real station in [catalog] within [REAL_REACH] (300 m)
     * whose profile suits [layout] (tie-breaking by `id` ascending); otherwise
     * synthesizes a generic station recipe from [id] and [layout].
     */
    fun recipe(
        id: StationID,
        middleX: Double,
        middleY: Double,
        layout: Layout,
        frame: WorldFrame?,
        catalog: List<KitStation> = emptyList(),
    ): KitStation {
        if (frame != null) {
            val reach = REAL_REACH * METRE
            var bestStation: KitStation? = null
            var bestDistance = Double.POSITIVE_INFINITY
            for (station in catalog) {
                val p = frame.worldPosition(station.latitude, station.longitude)
                val dx = p.x - middleX
                val dy = p.y - middleY
                val distance = StrictMath.sqrt(dx * dx + dy * dy)
                if (distance <= reach && suits(station.profile, layout)) {
                    if (bestStation == null || distance < bestDistance || (distance == bestDistance && station.id < bestStation.id)) {
                        bestStation = station
                        bestDistance = distance
                    }
                }
            }
            if (bestStation != null) return bestStation
        }
        val seed = (id.rawValue * 2_654_435_761L).toUInt()
        val profile: Profile
        val tier: Int
        when (layout) {
            Layout.Underground -> {
                profile = Profile.UNDERGROUND
                tier = 1
            }
            Layout.Elevated -> {
                profile = Profile.ELEVATED
                tier = 1
            }
            is Layout.Surface -> {
                tier = maxOf(0, 4 - layout.platforms)
                profile = if (layout.platforms <= 1 && layout.longest < 100f) Profile.HALT else Profile.REGIONAL
            }
        }
        return KitStation(
            id = "game-${id.rawValue}",
            name = "",
            system = "game",
            latitude = 0.0,
            longitude = 0.0,
            lines = emptyList(),
            profile = profile,
            tier = tier,
            seed = seed,
            planned = false,
            isLandmark = false,
        )
    }

    /** Exact port of `Map3DStationKit.suits(_:_:)`. */
    fun suits(profile: Profile, layout: Layout): Boolean = when (profile) {
        Profile.UNDERGROUND, Profile.FORMOSA, Profile.CENTRAL_PARK -> layout == Layout.Underground
        Profile.ELEVATED -> layout == Layout.Elevated
        Profile.LIGHT_RAIL -> layout != Layout.Underground
        else -> true
    }

    /** Exact port of `Map3DStationKit.hasHouse(_:)`. */
    fun hasHouse(profile: Profile): Boolean = when (profile) {
        Profile.UNDERGROUND, Profile.FORMOSA, Profile.CENTRAL_PARK, Profile.ELEVATED, Profile.LIGHT_RAIL -> false
        else -> true
    }

    /** Exact port of `Map3DStationKit.canopyShare(_:)`. */
    fun canopyShare(expansion: StationExpansion?): Float = when (expansion) {
        null -> CANOPY_SHARE_BASE
        StationExpansion.CONCOURSE -> CANOPY_SHARE_CONCOURSE
        StationExpansion.HALL -> CANOPY_SHARE_HALL
    }

    /** Exact port of `Map3DStationKit.expansionSignature(of:)`. */
    fun expansionSignature(stations: List<GameStationInfo>): Int {
        var sum = 0
        for (station in stations) {
            sum += (station.expansion?.rawValue ?: 0) + if (station.commerce == StationCommerceLevel.MALL) 1_000 else 0
        }
        return sum
    }

    /** Exact port of `Map3DStationKit.farColours(_:)`. */
    fun farColours(profile: Profile): FarColours = when (profile) {
        Profile.TAIPEI -> FarColours(COLOR_STONE, COLOR_TEMPLE_RIDGE)
        Profile.KAOHSIUNG -> FarColours(COLOR_TILE_WHITE, COLOR_GYM_GREEN)
        Profile.TIMBER -> FarColours(COLOR_COUNTERS_1, COLOR_GYM_GREEN)
        Profile.HSINCHU, Profile.TAINAN, Profile.CHIAYI, Profile.HERITAGE, Profile.TAICHUNG ->
            FarColours(COLOR_BRICK, COLOR_TEMPLE_RIDGE)
        Profile.COAST_TIMBER -> FarColours(COLOR_SCHOOL_WALLS, COLOR_ARCADE)
        Profile.BAOAN -> FarColours(COLOR_TILE_WHITE, COLOR_ARCADE)
        Profile.JIJI -> FarColours(COLOR_SCHOOL_WALLS, COLOR_TIN_ROOFS_2)
        Profile.REGIONAL, Profile.HALT -> FarColours(COLOR_TILE_WHITE, COLOR_CONCRETE)
        Profile.TAITUNG -> FarColours(COLOR_SCHOOL_WALLS, COLOR_GYM_GREEN)
        else -> FarColours(COLOR_TILE_WHITE, COLOR_TILE_WHITE)
    }

    /** Exact port of `Map3DScene.Builder.isBig(_:)` (`Map3DStationCommerce.swift`). */
    fun isBig(station: KitStation): Boolean = when (station.profile) {
        Profile.TAIPEI, Profile.TAICHUNG, Profile.KAOHSIUNG, Profile.HSINCHU, Profile.TAINAN,
        Profile.CHIAYI, Profile.KEELUNG, Profile.NANGANG, Profile.BANQIAO, Profile.HUALIEN,
        Profile.TAITUNG, Profile.ZUOYING, Profile.HSR_TAICHUNG, Profile.HSR_TAOYUAN,
        Profile.HSR_HSINCHU, Profile.HSR_TAINAN -> true
        else -> false
    }

    // endregion

    // region StationKitBuilder (`house`, `expansionWings`, `platformCanopy`)

    data class StudioStationInfo(
        val id: String,
        val keepsKitForecourt: Boolean = false,
        val isThroughTrack: Boolean = false,
        val groundLevelThroughTrack: Boolean = false,
        val realHouseCoordinate: Coordinate? = null,
        val alignsAlongRealHouse: Boolean = false,
        val excludedRealStationFootprints: List<List<Coordinate>> = emptyList(),
    )

    interface KitHooks {
        fun studioStationInfo(id: String): StudioStationInfo? = null
        fun classicStudioInfo(profile: Profile): StudioStationInfo? = null
        fun emitStudioStation(builder: StationKitBuilder, info: StudioStationInfo, far: Boolean) {}
        fun emitTaipei(builder: StationKitBuilder) {}
        fun emitKaohsiung(builder: StationKitBuilder) {}
        fun emitHistoric(builder: StationKitBuilder, x: Float, y: Float, z: Float, length: Float, width: Float, wood: Boolean, clock: Boolean) {}
        fun emitClassicStation(builder: StationKitBuilder, info: StudioStationInfo, back: Float) {}
        fun emitHighSpeed(builder: StationKitBuilder, profile: Profile, variant: Int) {}
        fun emitGenericHouse(builder: StationKitBuilder, station: KitStation, expansion: StationExpansion?, far: Boolean) {}
        fun emitStairHead(builder: StationKitBuilder) {}
        fun emitSupportedRoof(
            builder: StationKitBuilder,
            x: Float,
            y: Float,
            z: Float,
            length: Float,
            width: Float,
            rise: Float,
            wave: Boolean,
            color: UInt,
            base: Float,
        ) {}
        fun winterStrings(builder: StationKitBuilder): List<Point> = emptyList()
    }

    /**
     * Pure geometry bounds & command recorder matching `StationKitBuilder`'s
     * `house`, `expansionWings`, and `platformCanopy` methods 1:1.
     */
    class StationKitBuilder(private val hooks: KitHooks = object : KitHooks {}) {
        var gameName: String? = null
        var japanese: Boolean = false
        var finnish: Boolean = false
        var rovaniemiMainStation: Boolean = false
        var hongKong: Boolean = false
        var commerce: StationCommerceLevel? = null
        var terminus: Boolean = false

        var triangleCount: Int = 0
            private set

        private var minX: Float = Float.POSITIVE_INFINITY
        private var minY: Float = Float.POSITIVE_INFINITY
        private var minZ: Float = Float.POSITIVE_INFINITY
        private var maxX: Float = Float.NEGATIVE_INFINITY
        private var maxY: Float = Float.NEGATIVE_INFINITY
        private var maxZ: Float = Float.NEGATIVE_INFINITY
        private var hasVertices: Boolean = false

        val bounds: Bounds3D?
            get() = if (hasVertices) Bounds3D(Point(minX, minY, minZ), Point(maxX, maxY, maxZ)) else null

        fun includePoint(p: Point) {
            hasVertices = true
            minX = swiftMin(minX, p.x)
            minY = swiftMin(minY, p.y)
            minZ = swiftMin(minZ, p.z)
            maxX = swiftMax(maxX, p.x)
            maxY = swiftMax(maxY, p.y)
            maxZ = swiftMax(maxZ, p.z)
        }

        fun includeBounds(bounds: Bounds3D, triangles: Int = 0) {
            includePoint(bounds.min)
            includePoint(bounds.max)
            triangleCount += triangles
        }

        fun box(x: Float, y: Float, z: Float, length: Float, width: Float, height: Float, @Suppress("UNUSED_PARAMETER") color: UInt) {
            if (length <= 0f || width <= 0f || height <= 0f) return
            val hx = length / 2f
            val hz = width / 2f
            includePoint(Point(x - hx, y, z - hz))
            includePoint(Point(x + hx, y + height, z + hz))
            // Map3DMesh.addBox (5 quads = 10 tris) + bottom quad (2 tris) = 12 tris.
            triangleCount += 12
        }

        fun pane(x: Float, y: Float, z: Float, width: Float, height: Float) {
            box(x, y, z, 0.10f, width + 0.16f, height + 0.16f, COLOR_TILE_WHITE)
            includePoint(Point(x + 0.057f, y + 0.08f, z - width / 2f))
            includePoint(Point(x + 0.057f, y + height + 0.08f, z + width / 2f))
            triangleCount += 2
        }

        fun facade(x: Float, y: Float, z: Float, length: Float, width: Float, height: Float, color: UInt, bays: Int = 5) {
            box(x, y, z, length, width, height, color)
            for (sign in floatArrayOf(-1f, 1f)) {
                for (i in 0 until bays) {
                    val dz = z - width / 2f + (i.toFloat() + 0.5f) * width / bays.toFloat()
                    if (sign > 0f) {
                        pane(x + length / 2f, y + height * 0.24f, dz, width / bays.toFloat() * 0.60f, height * 0.50f)
                    } else {
                        box(x - length / 2f - 0.018f, y + height * 0.24f, dz, 0.035f, width / bays.toFloat() * 0.60f, height * 0.50f, COLOR_GLAZING)
                    }
                }
            }
        }

        fun hip(x: Float, y: Float, z: Float, length: Float, width: Float, rise: Float, color: UInt) {
            if (length > 0f && width > 0f && rise > 0f) {
                val halfLength = length / 2f + 0.4f
                val halfWidth = width / 2f + 0.4f
                includePoint(Point(x - halfLength, y, z - halfWidth))
                includePoint(Point(x + halfLength, y + rise, z + halfWidth))
                triangleCount += 6
            }
            box(x, y - 0.12f, z, length + 0.8f, width + 0.8f, 0.12f, color)
        }

        fun beam(a: Point, b: Point, thickness: Float, @Suppress("UNUSED_PARAMETER") color: UInt) {
            val d = (b - a).normalized ?: return
            val ref = if (abs(d.y) > 0.95f) Point(1f, 0f, 0f) else UP
            val u = d.cross(ref).normalized ?: return
            val v = d.cross(u) * (thickness / 2f)
            val w = u * (thickness / 2f)
            val pts = arrayOf(
                a - w - v, a + w - v, a + w + v, a - w + v,
                b - w - v, b + w - v, b + w + v, b - w + v,
            )
            for (p in pts) includePoint(p)
            triangleCount += 12
        }

        fun canopy(
            x: Float,
            y: Float,
            z: Float,
            length: Float,
            width: Float,
            rise: Float,
            @Suppress("UNUSED_PARAMETER") color: UInt,
            wave: Boolean = false,
        ) {
            val n = 12
            val thickness = 0.22f
            fun pt(side: Float, i: Int, down: Float): Point {
                val t = i.toFloat() / n.toFloat()
                val h = if (wave) cosf(t * 2f * PI_FLOAT) * rise else sinf(t * PI_FLOAT) * rise
                return Point(x + side * length / 2f, y + h - down, z - width / 2f + t * width)
            }
            for (i in 0 until n) {
                for (side in floatArrayOf(-1f, 1f)) {
                    for (down in floatArrayOf(0f, thickness)) {
                        includePoint(pt(side, i, down))
                        includePoint(pt(side, i + 1, down))
                    }
                }
                // Top quad (2) + bottom quad (2) + two side quads (4) = 8 tris per segment.
                triangleCount += 8
            }
            // Two end cap quads = 4 tris.
            triangleCount += 4
        }

        /** Exact port of `StationKitBuilder.house(_:expansion:)`. */
        fun house(station: KitStation, expansion: StationExpansion? = null) {
            val own = hooks.studioStationInfo(station.id)
            if (own != null && !own.keepsKitForecourt) {
                hooks.emitStudioStation(this, own, far = false)
                return
            }
            val p = station.profile
            val v = (station.seed % 7u).toInt()
            when (p) {
                Profile.TAIPEI -> hooks.emitTaipei(this)
                Profile.TAICHUNG -> hooks.emitHistoric(this, 0f, 0.3f, 0f, length = 13f, width = 35f, wood = false, clock = true)
                Profile.KAOHSIUNG -> hooks.emitKaohsiung(this)
                Profile.HSINCHU, Profile.TAINAN, Profile.CHIAYI, Profile.HERITAGE, Profile.TIMBER -> {
                    val grand = p == Profile.HSINCHU || p == Profile.TAINAN
                    hooks.emitHistoric(
                        this,
                        0f,
                        0.25f,
                        0f,
                        length = 13f,
                        width = if (grand) 43f else 21f + v.toFloat() * 2f,
                        wood = p == Profile.TIMBER,
                        clock = grand || p == Profile.CHIAYI,
                    )
                }
                Profile.COAST_TIMBER, Profile.BAOAN, Profile.JIJI -> {
                    val classic = hooks.classicStudioInfo(p)
                    if (classic != null) hooks.emitClassicStation(this, classic, back = 7f)
                }
                Profile.BANQIAO, Profile.NANGANG -> {
                    val w = if (p == Profile.NANGANG) 74f else 64f
                    facade(0f, 0.3f, 0f, 38f, w, 10f, COLOR_TILE_WHITE, bays = 12)
                    for (sign in floatArrayOf(-1f, 1f)) {
                        val h = if (p == Profile.NANGANG) 55f else 39f
                        facade(-7f, 10.3f, sign * w * 0.30f, 23f, w * 0.28f, h, COLOR_CONCRETE, bays = 5)
                        for (floor in 1 until (h / 4f).toInt()) {
                            box(-7f, 10.3f + floor.toFloat() * 4f, sign * w * 0.30f, 23.15f, w * 0.28f + 0.15f, 0.22f, COLOR_TILE_WHITE)
                        }
                        box(-7f, h + 10.3f, sign * w * 0.30f, 23.5f, w * 0.28f + 0.5f, 0.45f, COLOR_TANK_STAND)
                    }
                    canopy(24f, 7f, 0f, length = 10f, width = w * 0.8f, rise = 2f, color = COLOR_GLAZING)
                    for (z in floatArrayOf(-w * 0.35f, w * 0.35f)) {
                        box(27f, 0.3f, z, 0.4f, 0.4f, 7.55f, COLOR_TANK_STAND)
                    }
                }
                Profile.HUALIEN -> {
                    facade(8f, 0.25f, 0f, 28f, 62f, 6.5f, COLOR_TILE_WHITE, bays = 10)
                    for (z in floatArrayOf(-22f, 0f, 22f)) {
                        for (x in floatArrayOf(-5f, 21f)) {
                            box(x, 0.25f, z, 0.5f, 0.5f, 8f, COLOR_TANK_STAND)
                        }
                        hip(8f, 8.25f, z, 30f, 23f, 4f, COLOR_TILE_WHITE)
                    }
                }
                Profile.TAITUNG -> {
                    facade(10f, 0.25f, 0f, 22f, 62f, 5.8f, COLOR_SCHOOL_WALLS, bays = 10)
                    for (z in floatArrayOf(-22f, 0f, 22f)) {
                        canopy(9f, 7f, z, length = 27f, width = 22f, rise = 4f, color = COLOR_TILE_WHITE)
                        for (x in floatArrayOf(-3f, 21f)) {
                            for (dz in floatArrayOf(-9f, 9f)) {
                                box(x, 0.25f, z + dz, 0.35f, 0.35f, 7.55f, COLOR_BRICK)
                            }
                        }
                    }
                }
                Profile.KEELUNG -> {
                    facade(4f, 0.25f, 0f, 30f, 52f, 7f, COLOR_TILE_WHITE, bays = 8)
                    canopy(4f, 7.25f, 0f, length = 32f, width = 54f, rise = 9f, color = COLOR_TILE_WHITE)
                    for (z in floatArrayOf(-24f, 0f, 24f)) {
                        beam(
                            Point(20f, 0.25f, z),
                            Point(20f, 7.25f + 9f * sinf((z + 27f) / 54f * PI_FLOAT), z),
                            0.45f,
                            COLOR_TANK_STAND,
                        )
                    }
                }
                Profile.ZUOYING, Profile.HSR_TAICHUNG, Profile.HSR_TAOYUAN,
                Profile.HSR_HSINCHU, Profile.HSR_TAINAN, Profile.HIGH_SPEED -> hooks.emitHighSpeed(this, p, v)
                Profile.REGIONAL, Profile.HALT -> hooks.emitGenericHouse(this, station, expansion, far = false)
                Profile.FORMOSA, Profile.CENTRAL_PARK, Profile.UNDERGROUND, Profile.ELEVATED, Profile.LIGHT_RAIL -> return
            }
            if (expansion != null && p != Profile.REGIONAL && p != Profile.HALT) {
                expansionWings(expansion)
            }
            val b = bounds ?: return
            if (!(b.min.x < b.max.x)) return
            val length = b.max.x - b.min.x + 6f
            val width = b.max.z - b.min.z + 8f
            box(b.min.x + length / 2f, 0f, (b.min.z + b.max.z) / 2f, length, width, 0.2f, COLOR_PLAZA)
        }

        /** Exact port of `StationKitBuilder.expansionWings(_:)`. */
        fun expansionWings(expansion: StationExpansion) {
            val b = bounds ?: return
            if (!(b.min.x < b.max.x)) return
            val depth = b.max.x - b.min.x
            val width = b.max.z - b.min.z
            val wingDepth = swiftMax(depth * 0.8f, 10f)
            val wingWidth = swiftMax(width * 0.35f, 10f)
            val x = b.min.x + 0.05f + wingDepth / 2f
            val floor = 5.2f
            for (sign in floatArrayOf(-1f, 1f)) {
                val z = (b.min.z + b.max.z) / 2f + sign * (width / 2f + wingWidth / 2f)
                val bays = maxOf(2, (wingWidth / 4f).toInt())
                facade(x, 0.25f, z, wingDepth, wingWidth, floor, COLOR_CONCRETE, bays = bays)
                box(x, 0.25f + floor, z, wingDepth, wingWidth + 0.3f, 0.3f, COLOR_TILE_WHITE)
                if (expansion == StationExpansion.HALL) {
                    facade(x, 0.55f + floor, z, wingDepth - 2f, wingWidth, floor - 0.6f, COLOR_GLAZING, bays = bays)
                    box(x, 2f * floor - 0.05f, z, wingDepth - 1.7f, wingWidth + 0.3f, 0.35f, COLOR_TANK_STAND)
                }
            }
            if (expansion != StationExpansion.HALL) return
            val front = b.min.x + wingDepth
            val span = width + 2f * wingWidth
            canopy(front + 3.5f, 6.2f, (b.min.z + b.max.z) / 2f, length = 7f, width = span, rise = 1.2f, color = COLOR_GLAZING)
            val columns = maxOf(2, (span / 12f).toInt())
            for (index in 0..columns) {
                val z = (b.min.z + b.max.z) / 2f - span / 2f + span * index.toFloat() / columns.toFloat()
                box(front + 6.5f, 0.25f, z, 0.4f, 0.4f, 5.95f, COLOR_TANK_STAND)
            }
        }

        /** Exact port of `StationKitBuilder.platformCanopy(length:width:last:)`. */
        fun platformCanopy(length: Float, width: Float, last: Boolean) {
            canopy(0f, 3.2f, 0f, length = length, width = width, rise = 0.6f, color = COLOR_CANOPY)
            val xs = if (last) floatArrayOf(-length / 2f, length / 2f) else floatArrayOf(-length / 2f)
            for (x in xs) {
                box(x, 0f, 0f, 0.22f, 0.22f, 3.58f, COLOR_TANK_STAND)
            }
        }
    }

    // endregion

    // region Geometry: StationOutline, inside, distance, OldCanopyUnits, StreetFooting

    /** Exact port of `Map3DScene.Builder.inside(_:_:)` (`Map3DRealBuildings.swift`). */
    fun inside(point: Point, polygon: List<List<Point>>): Boolean {
        for (index in polygon.indices) {
            val ring = polygon[index]
            var crossings = false
            for (at in ring.indices) {
                val a = ring[at]
                val b = ring[(at + 1) % ring.size]
                if ((a.z > point.z) != (b.z > point.z) && point.x < a.x + (point.z - a.z) / (b.z - a.z) * (b.x - a.x)) {
                    crossings = !crossings
                }
            }
            if (crossings != (index == 0)) return false
        }
        return true
    }

    /** Exact port of `Map3DScene.Builder.distance(_:_:_:)`. */
    fun distance(p: Point, a: Point, b: Point): Float {
        val abX = b.x - a.x
        val abZ = b.z - a.z
        val apX = p.x - a.x
        val apZ = p.z - a.z
        val length = abX * abX + abZ * abZ
        val t = if (length > 0f) swiftMax(0f, swiftMin(1f, (apX * abX + apZ * abZ) / length)) else 0f
        return hypotf(apX - abX * t, apZ - abZ * t)
    }

    /** Exact port of `StationOutline` (`Map3DStations.swift` lines 1375–1409). */
    data class StationOutline(
        val corners: List<Point>,
        val minX: Float,
        val minZ: Float,
        val maxX: Float,
        val maxZ: Float,
    ) {
        fun overlaps(ring: List<Point>): Boolean {
            if (!ring.any { it.x >= minX } || !ring.any { it.x <= maxX } ||
                !ring.any { it.z >= minZ } || !ring.any { it.z <= maxZ }
            ) {
                return false
            }
            if (ring.any { inside(it, listOf(corners)) }) return true
            if (corners.any { inside(it, listOf(ring)) }) return true
            for (i in ring.indices) {
                val a = ring[i]
                val b = ring[(i + 1) % ring.size]
                for (j in corners.indices) {
                    if (cross(a, b, corners[j], corners[(j + 1) % corners.size])) return true
                }
            }
            return false
        }

        companion object {
            fun of(footprint: List<Point>, margin: Float): StationOutline {
                val count = footprint.size
                val corners = List(count) { at ->
                    val corner = footprint[at]
                    val before = footprint[(at + count - 1) % count]
                    val after = footprint[(at + 1) % count]
                    val out = ((corner - before).normalized ?: Point.ZERO) + ((corner - after).normalized ?: Point.ZERO)
                    Point(corner.x + out.x * margin, 0f, corner.z + out.z * margin)
                }
                var loX = 0f
                var loZ = 0f
                var hiX = 0f
                var hiZ = 0f
                if (corners.isNotEmpty()) {
                    loX = corners[0].x
                    loZ = corners[0].z
                    hiX = corners[0].x
                    hiZ = corners[0].z
                    for (i in 1 until corners.size) {
                        val c = corners[i]
                        loX = swiftMin(loX, c.x)
                        loZ = swiftMin(loZ, c.z)
                        hiX = swiftMax(hiX, c.x)
                        hiZ = swiftMax(hiZ, c.z)
                    }
                }
                return StationOutline(corners, loX, loZ, hiX, hiZ)
            }

            /**
             * Exact port of `StationOutline.cross(_:_:_:_:)`.
             * Preserves Swift's asymmetric zero handling `(d1 > 0) != (d2 > 0)`.
             */
            fun cross(a: Point, b: Point, c: Point, d: Point): Boolean {
                fun side(p: Point, q: Point, r: Point): Float = (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x)
                val d1 = side(c, d, a)
                val d2 = side(c, d, b)
                val d3 = side(a, b, c)
                val d4 = side(a, b, d)
                return (d1 > 0f) != (d2 > 0f) && (d3 > 0f) != (d4 > 0f)
            }
        }
    }

    /** Exact port of `Map3DOldGroundStation.units(length:share:)`. */
    data class OldCanopyUnits(val from: Float, val step: Float, val count: Int, val stretch: Float)

    fun oldCanopyUnits(length: Float, share: Float): OldCanopyUnits {
        val span = length * share
        val from = length * (1f - share) / 2f
        val count = maxOf(1, swiftRoundedInt(span / OLD_CANOPY_UNIT))
        val step = span / count.toFloat()
        return OldCanopyUnits(from, step, count, (step + 0.3f) / OLD_CANOPY_UNIT)
    }

    /** Exact port of `Map3DOldUndergroundStation.streetFooting(around:atEntry:)`. */
    data class StreetFooting(val streetGround: Float, val skirtDrop: Float, val entryDrop: Float)

    fun streetFooting(samples: List<Float>, entryGround: Float): StreetFooting {
        if (samples.isEmpty()) return StreetFooting(0f, 0f, 0f)
        var high = samples[0]
        var low = samples[0]
        for (i in 1 until samples.size) {
            high = swiftMax(high, samples[i])
            low = swiftMin(low, samples[i])
        }
        val skirtDrop = swiftMax(0f, high - (low - PLINTH_TUCK))
        val entryDrop = swiftMax(0f, high - entryGround)
        return StreetFooting(high, skirtDrop, entryDrop)
    }

    // endregion

    // region Builder state, hooks & scene orchestration

    data class StationFront(
        val centre: Point,
        val forward: Point,
        val depth: Float,
        val wide: Float,
        val top: Float,
        val big: Boolean,
        val strings: List<Point>,
    )

    data class ExitLight(val at: Point, val forward: Point)

    data class TrackPiece(val a: Point, val b: Point, val reach: Float)

    data class BigStation(val centre: Point, val forward: Point, val depth: Float)

    data class ShopStreet(
        val station: KitStation,
        val centre: Point,
        val forward: Point,
        val depth: Float,
        val wide: Float,
        val cells: Set<ChunkKey>,
    )

    data class PlannedOvertrack(
        val id: String,
        val keepOut: Map<Int, ClosedFloatingPointRange<Float>> = emptyMap(),
    )

    data class PlannedElevatedStation(
        val id: String,
        val isRoofed: Boolean,
        val pierExclusion: String,
    )

    data class PlannedThroughTrackStudioStation(
        val id: String,
        val pierExclusion: String,
    )

    data class PlannedExit(
        val point: Point,
        val forward: Point,
        val depth: Float,
        val skirtDrop: Float,
        val entryDrop: Float,
    )

    data class ExitCutout(
        val ring: List<Point2D>,
        val floor: Float,
        val along: Point,
    )

    data class UndergroundBox(
        val station: StationID,
        val left: Float,
        val right: Float,
        val platformCount: Int,
        val path: List<Point>,
    )

    data class UndergroundPlatform(
        val station: StationID,
        val line: List<Point>,
    )

    data class StationPlatformAnchors(
        val longest: Map<StationID, Point> = emptyMap(),
        val middles: Map<StationID, Point> = emptyMap(),
    )

    data class BesideResult(
        val forward: Point,
        val back: Point,
        val blocked: Int,
    )

    data class CanopyPieceEmit(
        val centre: Point,
        val foot: Point,
        val forward: Point,
        val length: Float,
        val width: Float,
        val last: Boolean,
        val oldCanopy: Boolean = false,
        val island: Boolean = false,
        val stretch: Float = 1f,
        val across: Float = 1f,
        val trackLeft: Boolean = false,
    )

    data class CanopyFarRibbonEmit(
        val centre: Point,
        val middle: List<Point>,
        val width: Float,
        val offset: Float,
        val lift: Float,
        val depth: Float,
    )

    data class HouseEmit(
        val station: KitStation,
        val key: ChunkKey,
        val foot: Point,
        val centre: Point,
        val forward: Point,
        val depth: Float,
        val wide: Float,
        val shift: Point,
        val plinth: ClosedFloatingPointRange<Float>?,
        val nearTriangles: Int,
        val coarse: Boolean,
        val farKind: String,
        val farBoxHeight: Float?,
        val farWall: UInt?,
        val farRoof: UInt?,
    )

    data class EntranceEmit(
        val kind: String,
        val key: ChunkKey,
        val point: Point,
        val forward: Point,
        val depth: Float = 0f,
        val skirtDrop: Float = 0f,
        val entryDrop: Float = 0f,
    )

    data class BikeRackEmit(
        val exit: Point,
        val forward: Point,
        val width: Float,
        val length: Float,
    )

    data class PoolEmit(
        val key: ChunkKey,
        val size: Float,
        val centre: Point,
        val ring: List<Point>,
        val colour: UInt,
        val strength: Float,
    )

    /** Mutable station layer state matching `Map3DScene.Builder.StationState`. */
    class StationState {
        val stationSystems: MutableMap<StationID, String> = LinkedHashMap()
        val shellRoofed: MutableSet<StationID> = LinkedHashSet()
        val underStationLandmarks: MutableSet<StationID> = LinkedHashSet()
        val studiedStations: MutableSet<StationID> = LinkedHashSet()
        val stationFronts: MutableList<StationFront> = ArrayList()
        val exitLights: MutableList<ExitLight> = ArrayList()
        val formosaOutlines: MutableList<List<Point>> = ArrayList()
        val houseFootprints: MutableList<List<Point>> = ArrayList()
        val depotSheds: MutableMap<StationID, Pair<List<Point>, Float>> = LinkedHashMap()
        val stationOutlines: MutableList<StationOutline> = ArrayList()
        val trackPieces: MutableMap<ChunkKey, MutableList<TrackPiece>> = LinkedHashMap()
        val outlineOnlyCells: MutableSet<ChunkKey> = LinkedHashSet()
        val bigStations: MutableList<BigStation> = ArrayList()
        val shopStreets: MutableList<ShopStreet> = ArrayList()
        var houseTriangleCount: Int = 0
        val overtracks: MutableMap<StationID, PlannedOvertrack> = LinkedHashMap()
        val elevatedStations: MutableMap<StationID, PlannedElevatedStation> = LinkedHashMap()
        val throughTrackStudioStations: MutableMap<StationID, PlannedThroughTrackStudioStation> = LinkedHashMap()
        val elevatedPierExclusions: MutableList<String> = ArrayList()
        val crossingKeepOut: MutableMap<Int, ClosedFloatingPointRange<Float>> = LinkedHashMap()
        val plannedExits: MutableMap<StationID, List<PlannedExit>> = LinkedHashMap()
        val exitCutouts: MutableList<ExitCutout> = ArrayList()
    }

    /** External scene hooks injected into [Builder]. */
    interface SceneHooks {
        val kitHooks: KitHooks get() = object : KitHooks {}
        val catalog: List<KitStation> get() = emptyList()
        val oldOvertrackInGame: Boolean get() = true
        val freightYards: Map<StationID, String> get() = emptyMap()
        val undergroundBoxes: List<UndergroundBox> get() = emptyList()
        val undergroundPlatforms: List<UndergroundPlatform> get() = emptyList()
        val highSpeedTrack: Set<TrackEdgeID> get() = emptySet()

        fun drawnGround(x: Float, z: Float): Float = 0f
        fun isCoarse(key: ChunkKey): Boolean = false
        fun isTerminus(id: StationID): Boolean = false
        fun isRovaniemiMainStation(worldX: Double, worldY: Double, frame: WorldFrame?, name: String?): Boolean = false
        fun isHighSpeedViaduct(system: String): Boolean =
            system == "thsr_sched" || system == "kyushushinkansen" || system == "sanyoshinkansen" || system == "tokaidoshinkansen"

        fun taipeiMRTShell(platformLines: List<List<Point>>, frame: WorldFrame): String? = null
        fun stationPlatformAnchors(snapshot: Snapshot): StationPlatformAnchors = StationPlatformAnchors()
        fun stationsUnderLandmarks(snapshot: Snapshot, frame: WorldFrame?, anchors: Map<StationID, Point>): Set<StationID> = emptySet()
        fun exteriorStudyFor(id: StationID, profile: Profile, anchor: Point, frame: WorldFrame?): String? = null
        fun planOvertrack(id: StationID, indices: List<Int>, tracks: List<Path>): PlannedOvertrack? = null
        fun chooseOvertrack(plan: PlannedOvertrack, expansion: StationExpansion?, roomBeside: Boolean): Boolean = !roomBeside
        fun planThroughTrackStudioStation(info: StudioStationInfo, indices: List<Int>): PlannedThroughTrackStudioStation? = null
        fun planElevatedStation(
            id: StationID,
            indices: List<Int>,
            tracks: List<Path>,
            highSpeed: Boolean,
            expansion: StationExpansion?,
        ): PlannedElevatedStation? = null

        fun addDepotShed(id: StationID, platforms: List<LaidPlatform>, path: Path, middle: PathSample, trackY: Float?): Set<ChunkKey> = emptySet()
        fun addTaipeiMRTShell(shellId: String): Set<ChunkKey> = emptySet()
        fun addExpansionWingsBesideStudy(expansion: StationExpansion, study: String, frame: WorldFrame, snapshot: Snapshot): Set<ChunkKey> = emptySet()
        fun addOvertrack(placed: PlannedOvertrack): Set<ChunkKey> = emptySet()
        fun addThroughTrackStudioStation(placed: PlannedThroughTrackStudioStation): Set<ChunkKey> = emptySet()
        fun addElevatedStation(placed: PlannedElevatedStation): Set<ChunkKey> = emptySet()
        fun addFreightYard(product: String, id: StationID, platforms: List<LaidPlatform>, houseForward: Point?, middle: PathSample): Set<ChunkKey> = emptySet()
        fun addShopStreet(street: ShopStreet) {}
        fun addFormosaEntrances(frame: WorldFrame) {}
        fun rectangleRound(outline: List<Point>): List<Point> = outline
    }

    /** Exact port of `Map3DScene.Builder.shellLines(laid:network:lift:)`. */
    fun shellLines(
        laid: List<LaidPlatform>,
        network: List<SnapshotPlatform>,
        lift: (WorldCoordinate) -> Point,
    ): Map<StationID, List<List<Point>>> {
        fun raised(structure: TrackStructure): Boolean = structure == TrackStructure.ELEVATED || structure == TrackStructure.BRIDGE
        val here = LinkedHashSet<StationID>()
        for (p in laid) if (raised(p.structure)) here.add(p.station)
        val lines = LinkedHashMap<StationID, MutableList<List<Point>>>()
        for (platform in network) {
            if (platform.station in here && raised(platform.structure) && platform.points.size > 1) {
                lines.getOrPut(platform.station) { ArrayList() }.add(platform.points.map(lift))
            }
        }
        return lines
    }

    /**
     * Stateful builder matching `Map3DScene.Builder`'s station methods 1:1.
     */
    class Builder(
        val originX: Double,
        val originY: Double,
        val region: WorldRegion,
        val buildingsLook: BuildingsLook = BuildingsLook.TAIWAN,
        val stationsById: Map<StationID, GameStationInfo> = emptyMap(),
        val laidPlatforms: MutableList<LaidPlatform> = ArrayList(),
        val trackLines: MutableList<TrackLine> = ArrayList(),
        val realTrackLines: MutableList<List<Point>> = ArrayList(),
        val hooks: SceneHooks = object : SceneHooks {},
    ) {
        val state: StationState = StationState()
        val emittedCanopyPieces: MutableList<CanopyPieceEmit> = ArrayList()
        val emittedCanopyFarRibbons: MutableList<CanopyFarRibbonEmit> = ArrayList()
        val emittedHouses: MutableList<HouseEmit> = ArrayList()
        val emittedEntrances: MutableList<EntranceEmit> = ArrayList()
        val emittedBikeRacks: MutableList<BikeRackEmit> = ArrayList()
        val emittedPools: MutableList<PoolEmit> = ArrayList()
        val emittedShadows: MutableList<Triple<Point, Float, Float>> = ArrayList()

        fun point(x: Double, y: Double, height: Double): Point = Point(
            ((x - originX) / METRE).toFloat(),
            (height / METRE).toFloat(),
            ((y - originY) / METRE).toFloat(),
        )

        fun point(c: WorldCoordinate): Point = point(c.x.toDouble(), c.y.toDouble(), c.z.toDouble())

        fun contains(x: Double, y: Double): Boolean =
            x >= region.minX && x <= region.maxX && y >= region.minY && y <= region.maxY

        fun key(of: Point): ChunkKey = ChunkKey(
            column = swiftFloorInt((of.x / CHUNK_SIZE).toDouble()),
            row = swiftFloorInt((of.z / CHUNK_SIZE).toDouble()),
        )

        fun chunk(of: Point): ChunkKey = ChunkKey(
            column = swiftFloorInt((originX + of.x.toDouble() * METRE) / CELL_LENGTH),
            row = swiftFloorInt((originY + of.z.toDouble() * METRE) / CELL_LENGTH),
        )

        private fun onGround(points: List<Point>): List<Point> =
            points.map { Point(it.x, hooks.drawnGround(it.x, it.z) + 0.4f, it.z) }

        /** Exact port of `Map3DScene.Builder.addStations(_:frame:shops:drawnElsewhere:)`. */
        fun addStations(
            snapshot: Snapshot,
            frame: WorldFrame?,
            shops: Boolean = true,
            drawnElsewhere: Set<Profile> = emptySet(),
        ): Set<ChunkKey> {
            val shells = LinkedHashMap<StationID, String>()
            if (frame != null) {
                val lines = shellLines(laidPlatforms, snapshot.platforms) { point(it) + LIFTED }
                for (id in lines.keys.sorted()) {
                    if (stationsById[id]?.isDepot == true) continue
                    val shell = hooks.taipeiMRTShell(lines.getValue(id), frame)
                    if (shell != null) shells[id] = shell
                }
            }

            val platformAnchors = hooks.stationPlatformAnchors(snapshot)
            val anchors = platformAnchors.longest
            val underLandmarks = hooks.stationsUnderLandmarks(snapshot, frame, platformAnchors.middles)
            state.underStationLandmarks.clear()
            state.underStationLandmarks.addAll(underLandmarks)

            // Decision 1043: Japan overtrack stations.
            if (buildingsLook == BuildingsLook.JAPAN && hooks.oldOvertrackInGame) {
                val partial = LinkedHashSet<StationID>()
                val underground = LinkedHashSet<StationID>()
                for (platform in snapshot.platforms) {
                    if (platform.points.size <= 1) continue
                    if (platform.structure == TrackStructure.TUNNEL) {
                        underground.add(platform.station)
                        continue
                    }
                    if (!platform.points.any { contains(it.x.toDouble(), it.y.toDouble()) }) {
                        partial.add(platform.station)
                    }
                }
                val byStation = LinkedHashMap<StationID, MutableList<Int>>()
                for (index in laidPlatforms.indices) {
                    byStation.getOrPut(laidPlatforms[index].station) { ArrayList() }.add(index)
                }
                val tracks = trackLines.filter { it.kind != TrackSectionKind.TUNNEL }.mapNotNull { Path.of(it.points) }
                val skipped = LinkedHashSet<StationID>().apply {
                    addAll(shells.keys)
                    addAll(underLandmarks)
                }
                for (id in byStation.keys.sorted()) {
                    val indices = byStation.getValue(id)
                    if (indices.size < 2) continue
                    val platforms = indices.map { laidPlatforms[it] }
                    val game = stationsById[id] ?: continue
                    if (!platforms.all { it.structure == TrackStructure.SURFACE && !it.tramStop } ||
                        id in underground || id in partial || id in skipped ||
                        game.isDepot || game.expansion == StationExpansion.HALL || game.commerce == StationCommerceLevel.MALL
                    ) {
                        continue
                    }
                    val longest = platforms.mapNotNull { Path.of(it.line) }.maxByOrNull { it.length } ?: continue
                    val middle = longest.at(longest.length / 2f)
                    val atX = originX + middle.point.x.toDouble() * METRE
                    val atY = originY + middle.point.z.toDouble() * METRE
                    val station = recipe(id, atX, atY, Layout.Surface(platforms.size, longest.length), frame, hooks.catalog)
                    if (station.profile != Profile.REGIONAL || station.profile in drawnElsewhere ||
                        hooks.kitHooks.studioStationInfo(station.id) != null ||
                        hooks.exteriorStudyFor(id, station.profile, anchors[id] ?: middle.point, frame) != null
                    ) {
                        continue
                    }
                    val placed = hooks.planOvertrack(id, indices, tracks) ?: continue
                    if (!hooks.chooseOvertrack(placed, game.expansion, roomBeside(station, id, platforms, middle))) continue
                    state.overtracks[id] = placed
                    for ((idx, range) in placed.keepOut) {
                        state.crossingKeepOut[idx] = range
                    }
                }
            }

            // Decision 1068 & 945 & 1768: through-track studio stations & Japan elevated stations.
            val roofedElevated = LinkedHashSet<StationID>()
            run {
                val partial = LinkedHashSet<StationID>()
                val underground = LinkedHashSet<StationID>()
                for (platform in snapshot.platforms) {
                    if (platform.points.size <= 1) continue
                    if (platform.structure == TrackStructure.TUNNEL) {
                        underground.add(platform.station)
                        continue
                    }
                    if (!platform.points.any { contains(it.x.toDouble(), it.y.toDouble()) }) {
                        partial.add(platform.station)
                    }
                }
                val byStation = LinkedHashMap<StationID, MutableList<Int>>()
                for (index in laidPlatforms.indices) {
                    byStation.getOrPut(laidPlatforms[index].station) { ArrayList() }.add(index)
                }
                val tracks = if (buildingsLook == BuildingsLook.JAPAN) {
                    trackLines.filter { it.kind != TrackSectionKind.TUNNEL }.mapNotNull { Path.of(it.points) }
                } else {
                    emptyList()
                }
                val hsEdges = if (buildingsLook == BuildingsLook.JAPAN) hooks.highSpeedTrack else emptySet()
                val skipped = LinkedHashSet<StationID>().apply {
                    addAll(shells.keys)
                    addAll(underLandmarks)
                }
                for (id in byStation.keys.sorted()) {
                    val indices = byStation.getValue(id)
                    val platforms = indices.map { laidPlatforms[it] }
                    val raised = platforms.all { it.structure == TrackStructure.ELEVATED || it.structure == TrackStructure.BRIDGE }
                    val game = stationsById[id] ?: continue
                    if (platforms.isEmpty() || (!raised && !platforms.all { it.structure == TrackStructure.SURFACE }) ||
                        !platforms.all { !it.tramStop } || id in underground || id in partial || id in skipped || game.isDepot
                    ) {
                        continue
                    }
                    val longest = platforms.mapNotNull { Path.of(it.line) }.maxByOrNull { it.length } ?: continue
                    val middle = longest.at(longest.length / 2f)
                    val atX = originX + middle.point.x.toDouble() * METRE
                    val atY = originY + middle.point.z.toDouble() * METRE
                    val layout = if (raised) Layout.Elevated else Layout.Surface(platforms.size, longest.length)
                    val station = recipe(id, atX, atY, layout, frame, hooks.catalog)
                    val studio = hooks.kitHooks.studioStationInfo(station.id)
                    if (!raised && studio?.groundLevelThroughTrack != true) continue
                    if (station.profile in drawnElsewhere ||
                        hooks.exteriorStudyFor(id, station.profile, anchors[id] ?: middle.point, frame) != null
                    ) {
                        continue
                    }
                    if (!raised) {
                        if (studio != null) {
                            val placed = hooks.planThroughTrackStudioStation(studio, indices)
                            if (placed != null) state.throughTrackStudioStations[id] = placed
                        }
                        continue
                    }
                    if (studio != null) {
                        if (studio.isThroughTrack) {
                            val placed = hooks.planThroughTrackStudioStation(studio, indices)
                            if (placed != null) {
                                state.throughTrackStudioStations[id] = placed
                                state.elevatedPierExclusions.add(placed.pierExclusion)
                                roofedElevated.add(id)
                            }
                        }
                        continue
                    }
                    if (buildingsLook != BuildingsLook.JAPAN) continue
                    val highSpeed = station.profile == Profile.HIGH_SPEED ||
                        hooks.isHighSpeedViaduct(station.system) ||
                        platforms.any { it.edge != null && it.edge in hsEdges }
                    val placed = hooks.planElevatedStation(id, indices, tracks, highSpeed, game.expansion) ?: continue
                    state.elevatedStations[id] = placed
                    state.elevatedPierExclusions.add(placed.pierExclusion)
                    if (placed.isRoofed) roofedElevated.add(id)
                }
            }

            val roofedStations = LinkedHashSet<StationID>().apply {
                addAll(shells.keys)
                addAll(underLandmarks)
                addAll(roofedElevated)
            }
            addCanopies(skipping = roofedStations)
            state.shellRoofed.clear()
            state.shellRoofed.addAll(roofedStations)

            val tunnels = snapshot.platforms.filter { platform ->
                platform.structure == TrackStructure.TUNNEL && platform.points.size > 1 &&
                    stationsById[platform.station]?.isSignal != true &&
                    platform.points.any { contains(it.x.toDouble(), it.y.toDouble()) }
            }
            val laid = LinkedHashMap<StationID, MutableList<LaidPlatform>>()
            val under = LinkedHashMap<StationID, MutableList<List<Point>>>()
            for (platform in laidPlatforms) {
                laid.getOrPut(platform.station) { ArrayList() }.add(platform)
            }
            for (platform in tunnels) {
                under.getOrPut(platform.station) { ArrayList() }.add(platform.points.map { point(it) + LIFTED })
            }

            val cells = LinkedHashSet<ChunkKey>()
            val outlined = LinkedHashSet<ChunkKey>()
            data class Found(
                val id: StationID,
                val station: KitStation,
                val open: List<LaidPlatform>,
                val longest: Path,
                val middle: PathSample,
            )
            val found = ArrayList<Found>()
            val allIds = LinkedHashSet<StationID>().apply {
                addAll(laid.keys)
                addAll(under.keys)
            }.sorted()

            for (id in allIds) {
                val all = laid[id].orEmpty()
                val onGround = all.filter { it.structure != TrackStructure.ELEVATED && it.structure != TrackStructure.BRIDGE }
                val open = if (onGround.isEmpty()) all else onGround
                val lines = if (open.isEmpty()) under[id].orEmpty() else open.map { it.line }
                val longest = lines.mapNotNull { Path.of(it) }.maxByOrNull { it.length } ?: continue
                val middle = longest.at(longest.length / 2f)
                val layout = when {
                    open.isEmpty() -> Layout.Underground
                    onGround.isEmpty() -> Layout.Elevated
                    else -> Layout.Surface(open.size, longest.length)
                }
                val worldX = originX + middle.point.x.toDouble() * METRE
                val worldY = originY + middle.point.z.toDouble() * METRE
                val station = recipe(id, worldX, worldY, layout, frame, hooks.catalog)
                state.stationSystems[id] = station.system
                found.add(Found(id, station, open, longest, middle))
                if (contains(worldX, worldY)) {
                    val centre = onGround(listOf(middle.point))[0]
                    val ring = onGround(POOL_RING.map { middle.point + it * STATION_POOL_RADIUS })
                    emittedPools.add(
                        PoolEmit(
                            key = key(middle.point),
                            size = 4f * STATION_POOL_RADIUS,
                            centre = centre,
                            ring = ring,
                            colour = COLOR_LAMP_LIGHT,
                            strength = STATION_POOL_STRENGTH,
                        ),
                    )
                }
            }

            val yards = hooks.freightYards
            for (item in found) {
                val id = item.id
                val station = item.station
                val open = item.open
                val longest = item.longest
                val middle = item.middle
                val gameStation = stationsById[id]
                if (gameStation?.isDepot == true) {
                    val edges = open.mapNotNullTo(LinkedHashSet()) { it.edge }
                    val sidings = snapshot.platforms.filter { it.station == id && it.edge in edges }
                        .mapNotNull { Path.of(it.points.map(::point)) }
                    val trackY = sidings.maxByOrNull { it.length }?.let { it.at(it.length / 2f).point.y }
                    if (open.isNotEmpty()) {
                        outlined.addAll(outlining { hooks.addDepotShed(id, open, longest, middle, trackY) })
                    }
                } else if (station.profile in drawnElsewhere || id in underLandmarks) {
                    continue
                } else if (shells[id] != null) {
                    outlined.addAll(outlining { hooks.addTaipeiMRTShell(shells.getValue(id)) })
                } else {
                    val study = hooks.exteriorStudyFor(id, station.profile, anchors[id] ?: middle.point, frame)
                    if (study != null) {
                        state.studiedStations.add(id)
                        val expansion = gameStation?.expansion
                        if (expansion != null && frame != null) {
                            cells.addAll(hooks.addExpansionWingsBesideStudy(expansion, study, frame, snapshot))
                        }
                    } else if (state.overtracks[id] != null) {
                        outlined.addAll(outlining { hooks.addOvertrack(state.overtracks.getValue(id)) })
                    } else if (state.throughTrackStudioStations[id] != null) {
                        outlined.addAll(outlining { hooks.addThroughTrackStudioStation(state.throughTrackStudioStations.getValue(id)) })
                    } else if (state.elevatedStations[id] != null) {
                        outlined.addAll(outlining { hooks.addElevatedStation(state.elevatedStations.getValue(id)) })
                    } else if (open.isNotEmpty() && open.all { it.tramStop }) {
                        // Decision 1055: street tram stop has no building or entrance.
                    } else if (hasHouse(station.profile)) {
                        outlined.addAll(outlining { addHouse(station, id, open, middle, frame) })
                    } else {
                        addEntrances(station, id, open, longest, middle, frame)
                    }
                }

                val product = yards[id]
                if (product != null && open.any { it.structure != TrackStructure.ELEVATED && it.structure != TrackStructure.BRIDGE }) {
                    val house = state.stationFronts.lastOrNull { (it.centre - middle.point).length < 60f }?.forward
                    val groundPlatforms = open.filter { it.structure != TrackStructure.ELEVATED && it.structure != TrackStructure.BRIDGE }
                    cells.addAll(hooks.addFreightYard(product, id, groundPlatforms, house, middle))
                }
            }

            if (shops) addShopStreets()
            for (c in outlined) {
                if (c !in cells) state.outlineOnlyCells.add(c)
            }
            val result = LinkedHashSet<ChunkKey>(cells.size + outlined.size)
            result.addAll(cells)
            result.addAll(outlined)
            return result
        }

        private fun outlining(build: () -> Set<ChunkKey>): Set<ChunkKey> {
            val before = state.houseFootprints.size
            val taken = build()
            for (i in before until state.houseFootprints.size) {
                state.stationOutlines.add(StationOutline.of(state.houseFootprints[i], STATION_OUTLINE_MARGIN))
            }
            return taken
        }

        /** Exact port of `Map3DScene.Builder.indexTrackOutline()`. */
        fun indexTrackOutline() {
            state.trackPieces.clear()
            fun add(points: List<Point>, reach: Float) {
                for (i in 0 until points.size - 1) {
                    val a = points[i]
                    val b = points[i + 1]
                    val low = chunk(Point(swiftMin(a.x, b.x) - reach, 0f, swiftMin(a.z, b.z) - reach))
                    val high = chunk(Point(swiftMax(a.x, b.x) + reach, 0f, swiftMax(a.z, b.z) + reach))
                    for (row in low.row..high.row) {
                        for (column in low.column..high.column) {
                            state.trackPieces.getOrPut(ChunkKey(column, row)) { ArrayList() }.add(TrackPiece(a, b, reach))
                        }
                    }
                }
            }
            for (line in trackLines) {
                if (line.kind != TrackSectionKind.TUNNEL) add(line.points, TRACK_CLEARANCE)
            }
            for (platform in laidPlatforms) {
                if (platform.structure != TrackStructure.TUNNEL) {
                    add(platform.line, swiftMax(TRACK_CLEARANCE, abs(platform.offset) + platform.width / 2f + 1f))
                }
            }
        }

        /**
         * Exact port of `Map3DScene.Builder.onTrack(_:)`.
         * Preserves Swift's exact checks (note: Swift checks `inside(a, [ring])`,
         * `cross(a, b, c, d)`, `distance(c, a, b) < reach`, and `distance(a, c, d) < reach`,
         * without checking `inside(b, [ring])` or `distance(b, c, d) < reach`).
         */
        fun onTrack(ring: List<Point>): Boolean {
            if (state.trackPieces.isEmpty() || ring.size < 3) return false
            var minX = ring[0].x
            var maxX = ring[0].x
            var minZ = ring[0].z
            var maxZ = ring[0].z
            for (i in 1 until ring.size) {
                minX = swiftMin(minX, ring[i].x)
                maxX = swiftMax(maxX, ring[i].x)
                minZ = swiftMin(minZ, ring[i].z)
                maxZ = swiftMax(maxZ, ring[i].z)
            }
            val low = chunk(Point(minX, 0f, minZ))
            val high = chunk(Point(maxX, 0f, maxZ))
            for (row in low.row..high.row) {
                for (column in low.column..high.column) {
                    val pieces = state.trackPieces[ChunkKey(column, row)] ?: continue
                    for (piece in pieces) {
                        val a = piece.a
                        val b = piece.b
                        val reach = piece.reach
                        if (inside(a, listOf(ring))) return true
                        for (at in ring.indices) {
                            val c = ring[at]
                            val d = ring[(at + 1) % ring.size]
                            if (StationOutline.cross(a, b, c, d) || distance(c, a, b) < reach || distance(a, c, d) < reach) {
                                return true
                            }
                        }
                    }
                }
            }
            return false
        }

        /** Exact port of `Map3DScene.Builder.underRailway(_:)`. */
        fun underRailway(ring: List<Point>): Boolean {
            if (ring.size < 3) return false
            return state.stationOutlines.any { it.overlaps(ring) } || onTrack(ring)
        }

        /** Exact port of `Map3DScene.Builder.addShopStreets()`. */
        fun addShopStreets() {
            for (street in state.shopStreets) {
                hooks.addShopStreet(street)
            }
            state.shopStreets.clear()
        }

        /** Exact port of `Map3DScene.Builder.oldCanopy(_:)`. */
        fun oldCanopy(platform: LaidPlatform): Boolean =
            buildingsLook == BuildingsLook.JAPAN && platform.structure == TrackStructure.SURFACE

        /** Exact port of `Map3DScene.Builder.addCanopies(skipping:)`. */
        fun addCanopies(skipping: Set<StationID> = emptySet()) {
            val all = laidPlatforms
            for (index in all.indices) {
                val platform = all[index]
                if (platform.station in skipping || platform.tramStop) continue
                if (oldCanopy(platform)) {
                    addOldCanopy(index, all)
                    continue
                }
                val share = canopyShare(stationsById[platform.station]?.expansion)
                val mid = middle(platform.line, share)
                val path = Path.of(mid) ?: continue
                val count = maxOf(1, swiftCeilInt(path.length / 8f))
                val step = path.length / count.toFloat()
                val width = swiftMin(platform.width + 0.3f, 7f)
                val centre = path.at(path.length / 2f).point
                if (!hooks.isCoarse(key(centre))) {
                    for (i in 0 until count) {
                        val a = path.at(step * i.toFloat())
                        val b = path.at(step * (i + 1).toFloat())
                        val along = Point(b.point.x - a.point.x, 0f, b.point.z - a.point.z)
                        val foot = (a.point + b.point) * 0.5f + (a.right + b.right) * (platform.offset / 2f) + Point(0f, PLATFORM_HEIGHT, 0f)
                        emittedCanopyPieces.add(
                            CanopyPieceEmit(
                                centre = centre,
                                foot = foot,
                                forward = along,
                                length = along.length + 0.3f,
                                width = width,
                                last = i == count - 1,
                            ),
                        )
                    }
                }
                emittedCanopyFarRibbons.add(
                    CanopyFarRibbonEmit(
                        centre = centre,
                        middle = mid,
                        width = swiftMin(platform.width, 3.6f),
                        offset = platform.offset,
                        lift = CANOPY_HEIGHT,
                        depth = 0.3f,
                    ),
                )
            }
        }

        /** Exact port of `Map3DScene.Builder.addOldCanopy(on:of:)`. */
        fun addOldCanopy(index: Int, all: List<LaidPlatform>) {
            val platform = all[index]
            val share = canopyShare(stationsById[platform.station]?.expansion)
            val mid = middle(platform.line, share)
            val line = Path.of(platform.line) ?: return
            val path = Path.of(mid) ?: return
            val side = if (platform.offset >= 0f) 1f else -1f
            fun back(p: LaidPlatform, pathOf: Path): Point {
                val at = pathOf.at(pathOf.length / 2f)
                val s = if (p.offset >= 0f) 1f else -1f
                return at.point + at.right * (p.offset + s * p.width / 2f)
            }
            var partner: Int? = null
            if (platform.island) {
                val here = back(platform, line)
                for (other in all.indices) {
                    if (other == index || all[other].station != platform.station || !all[other].island ||
                        all[other].structure != platform.structure
                    ) {
                        continue
                    }
                    val otherPath = Path.of(all[other].line) ?: continue
                    val there = back(all[other], otherPath)
                    if (abs(there.x - here.x) + abs(there.z - here.z) < 1f && abs(there.y - here.y) < 0.3f) {
                        partner = other
                        break
                    }
                }
                if (partner != null && partner < index) return
            }
            val partnerIndex = partner
            val island = partnerIndex != null
            val offset = if (island) platform.offset + side * platform.width / 2f else platform.offset
            val across = if (partnerIndex != null) {
                (platform.width + all[partnerIndex].width) / 7.8f
            } else {
                swiftMin(platform.width, 7f) / PLATFORM_WIDTH
            }
            val units = oldCanopyUnits(path.length, 1f)
            val centre = path.at(path.length / 2f).point
            val from = line.length * (1f - share) / 2f
            val hall = state.overtracks[platform.station]?.keepOut?.get(index)
            val kept = BooleanArray(units.count) { unit ->
                if (hall == null) {
                    true
                } else {
                    from + units.step * (unit + 1).toFloat() <= hall.start ||
                        from + units.step * unit.toFloat() >= hall.endInclusive
                }
            }
            if (!hooks.isCoarse(key(centre))) {
                for (unit in 0 until units.count) {
                    if (!kept[unit]) continue
                    val a = path.at(units.step * unit.toFloat())
                    val b = path.at(units.step * (unit + 1).toFloat())
                    val along = Point(b.point.x - a.point.x, 0f, b.point.z - a.point.z)
                    val last = unit == units.count - 1 || !kept[unit + 1]
                    val foot = (a.point + b.point) * 0.5f + (a.right + b.right) * (offset / 2f) + Point(0f, PLATFORM_HEIGHT, 0f)
                    emittedCanopyPieces.add(
                        CanopyPieceEmit(
                            centre = centre,
                            foot = foot,
                            forward = along,
                            length = units.step,
                            width = (if (island) OLD_ISLAND_CANOPY_WIDTH else OLD_SIDE_CANOPY_WIDTH) * across,
                            last = last,
                            oldCanopy = true,
                            island = island,
                            stretch = units.stretch,
                            across = across,
                            trackLeft = side > 0f,
                        ),
                    )
                }
            }
            emittedCanopyFarRibbons.add(
                CanopyFarRibbonEmit(
                    centre = centre,
                    middle = mid,
                    width = (if (island) OLD_ISLAND_CANOPY_WIDTH else OLD_SIDE_CANOPY_WIDTH) * across,
                    offset = offset,
                    lift = CANOPY_HEIGHT,
                    depth = 0.3f,
                ),
            )
        }

        /** Exact port of `Map3DScene.Builder.addHouse(_:id:platforms:middle:frame:)`. */
        fun addHouse(
            station: KitStation,
            id: StationID,
            platforms: List<LaidPlatform>,
            middle: PathSample,
            frame: WorldFrame? = null,
        ): Set<ChunkKey> {
            val kit = StationKitBuilder(hooks.kitHooks)
            val gameStation = stationsById[id]
            kit.gameName = gameStation?.name
            kit.japanese = buildingsLook == BuildingsLook.JAPAN
            kit.finnish = buildingsLook == BuildingsLook.NORDIC
            kit.rovaniemiMainStation = kit.finnish && hooks.isRovaniemiMainStation(
                originX + middle.point.x.toDouble() * METRE,
                originY + middle.point.z.toDouble() * METRE,
                frame,
                kit.gameName,
            )
            kit.hongKong = buildingsLook == BuildingsLook.HONG_KONG
            kit.commerce = gameStation?.commerce
            kit.terminus = hooks.isTerminus(id)
            kit.house(station, gameStation?.expansion)
            val bounds = kit.bounds ?: return emptySet()
            val depth = bounds.max.x - bounds.min.x
            val wide = bounds.max.z - bounds.min.z

            val studio = hooks.kitHooks.studioStationInfo(station.id)
            var preferred: Pair<Point, Point>? = null
            if (frame != null && platforms.isNotEmpty() && studio != null && studio.realHouseCoordinate != null) {
                val target = studio.realHouseCoordinate
                val stationPlace = frame.worldPosition(station.latitude, station.longitude)
                val targetPlace = frame.worldPosition(target.latitude, target.longitude)
                val targetPoint = point(targetPlace.x, targetPlace.y, 0.0)
                val offset = targetPoint - point(stationPlace.x, stationPlace.y, 0.0)
                val lateral = offset.dot(middle.right)
                if (lateral != 0f) {
                    val preferredSide = if (lateral > 0f) 1f else -1f
                    val aligned = if (studio.alignsAlongRealHouse) {
                        alignedBeside(depth, wide, platforms, middle, preferredSide, targetPoint)
                    } else {
                        null
                    }
                    if (aligned != null) {
                        preferred = aligned
                    } else {
                        val candidate = bestBeside(depth, wide, platforms, middle, sides = listOf(preferredSide))
                        if (candidate.blocked == 0) {
                            preferred = candidate.forward to candidate.back
                        }
                    }
                }
            }
            val (forward, back) = preferred ?: besidePlatforms(depth, wide, platforms, middle)
            val shift = Point(-bounds.min.x, 0f, -(bounds.min.z + bounds.max.z) / 2f)
            var foot = Point(back.x, hooks.drawnGround(back.x, back.z), back.z)
            val plinth = if (studio?.keepsKitForecourt == true) drawnGroundRange(foot, forward, depth, wide) else null
            if (plinth != null) {
                foot = Point(foot.x, plinth.endInclusive, foot.z)
            }
            val centre = foot + forward * (depth / 2f)
            val nearTriangles = kit.triangleCount + if (plinth != null) 10 else 0
            val farKind: String
            var farBoxHeight: Float? = null
            var farWall: UInt? = null
            var farRoof: UInt? = null
            if (studio != null) {
                farKind = "studio"
            } else if (station.profile == Profile.REGIONAL || station.profile == Profile.HALT) {
                farKind = "generic"
            } else {
                farKind = "box"
                val colours = farColours(station.profile)
                farBoxHeight = swiftMax(bounds.max.y * 0.8f, 1f)
                farWall = colours.wall
                farRoof = colours.roof
            }
            val chunkKey = key(centre)
            val coarse = hooks.isCoarse(chunkKey)
            if (!coarse) {
                state.houseTriangleCount += nearTriangles
            }
            emittedHouses.add(
                HouseEmit(
                    station = station,
                    key = chunkKey,
                    foot = foot,
                    centre = centre,
                    forward = forward,
                    depth = depth,
                    wide = wide,
                    shift = shift,
                    plinth = plinth,
                    nearTriangles = nearTriangles,
                    coarse = coarse,
                    farKind = farKind,
                    farBoxHeight = farBoxHeight,
                    farWall = farWall,
                    farRoof = farRoof,
                ),
            )
            emittedShadows.add(Triple(centre, depth, wide))

            val right = forward.cross(UP)
            val corners = listOf(
                centre + forward * (-0.5f * depth) + right * (-0.5f * wide),
                centre + forward * (0.5f * depth) + right * (-0.5f * wide),
                centre + forward * (0.5f * depth) + right * (0.5f * wide),
                centre + forward * (-0.5f * depth) + right * (0.5f * wide),
            )
            fun cellIndex(value: Float, origin: Double): Int =
                swiftFloorInt((origin + value.toDouble() * METRE) / CELL_LENGTH)
            val columns = corners.map { cellIndex(it.x, originX) }
            val rows = corners.map { cellIndex(it.z, originY) }
            val cells = LinkedHashSet<ChunkKey>()
            for (row in rows.min()..rows.max()) {
                for (column in columns.min()..columns.max()) {
                    cells.add(ChunkKey(column, row))
                }
            }
            state.houseFootprints.add(corners)
            if (frame != null && studio != null) registerExcludedRealFootprints(studio, frame)
            state.shopStreets.add(ShopStreet(station, centre, forward, depth, wide, cells))
            val strings = hooks.kitHooks.winterStrings(kit).map {
                foot + forward * (it.x + shift.x) + right * (it.z + shift.z) + Point(0f, it.y, 0f)
            }
            state.stationFronts.add(
                StationFront(
                    centre = centre,
                    forward = forward,
                    depth = depth,
                    wide = wide,
                    top = bounds.max.y,
                    big = isBig(station) || platforms.size >= BIG_PLATFORMS,
                    strings = strings,
                ),
            )
            if (isBig(station)) {
                state.bigStations.add(BigStation(centre, forward, depth))
            }
            return cells
        }

        /** Exact port of `Map3DScene.Builder.drawnGroundRange(foot:forward:depth:wide:)`. */
        fun drawnGroundRange(foot: Point, forward: Point, depth: Float, wide: Float): ClosedFloatingPointRange<Float> {
            val right = forward.cross(UP)
            val across = maxOf(1, swiftCeilInt(depth / 2f))
            val along = maxOf(1, swiftCeilInt(wide / 2f))
            var low = Float.POSITIVE_INFINITY
            var high = Float.NEGATIVE_INFINITY
            for (i in 0..across) {
                for (j in 0..along) {
                    val p = foot + forward * (depth * i.toFloat() / across.toFloat()) +
                        right * (wide * (j.toFloat() / along.toFloat() - 0.5f))
                    val h = hooks.drawnGround(p.x, p.z)
                    low = swiftMin(low, h)
                    high = swiftMax(high, h)
                }
            }
            return low..high
        }

        /** Exact port of `Map3DScene.Builder.roomBeside(_:id:platforms:middle:)`. */
        fun roomBeside(station: KitStation, id: StationID, platforms: List<LaidPlatform>, middle: PathSample): Boolean {
            val kit = StationKitBuilder(hooks.kitHooks)
            val gameStation = stationsById[id]
            kit.japanese = buildingsLook == BuildingsLook.JAPAN
            kit.commerce = gameStation?.commerce
            kit.terminus = hooks.isTerminus(id)
            kit.house(station, gameStation?.expansion)
            val bounds = kit.bounds ?: return true
            return bestBeside(bounds.max.x - bounds.min.x, bounds.max.z - bounds.min.z, platforms, middle).blocked == 0
        }

        /** Exact port of `Map3DScene.Builder.besidePlatforms(depth:wide:platforms:middle:sides:)`. */
        fun besidePlatforms(
            depth: Float,
            wide: Float,
            platforms: List<LaidPlatform>,
            middle: PathSample,
            sides: List<Float> = listOf(-1f, 1f),
        ): Pair<Point, Point> {
            val best = bestBeside(depth, wide, platforms, middle, sides)
            return best.forward to best.back
        }

        /** Exact port of `Map3DScene.Builder.registerExcludedRealFootprints(of:frame:)`. */
        fun registerExcludedRealFootprints(own: StudioStationInfo, frame: WorldFrame) {
            for (polygon in own.excludedRealStationFootprints) {
                if (polygon.size < 3) continue
                val outline = polygon.map { coord ->
                    val place = frame.worldPosition(coord.latitude, coord.longitude)
                    point(place.x, place.y, 0.0)
                }
                state.houseFootprints.add(hooks.rectangleRound(outline))
            }
        }

        /** Exact port of `Map3DScene.Builder.alignedBeside(depth:wide:platforms:middle:side:target:)`. */
        fun alignedBeside(
            depth: Float,
            wide: Float,
            platforms: List<LaidPlatform>,
            middle: PathSample,
            side: Float,
            target: Point,
        ): Pair<Point, Point>? {
            var maxLen: Float? = null
            for (p in platforms) {
                val len = Path.of(p.line)?.length ?: continue
                maxLen = if (maxLen == null) len else swiftMax(maxLen, len)
            }
            val half = if (maxLen != null) maxLen / 2f else 0f
            val rawAlong = (target - middle.point).dot(middle.along)
            val bound = swiftMax(half, 1f)
            val slide = swiftMin(swiftMax(rawAlong, -bound), bound)
            val candidate = bestBeside(depth, wide, platforms, middle, sides = listOf(side), customSlides = listOf(slide))
            if (candidate.blocked != 0) return null
            val forward = candidate.forward
            val right = forward.cross(UP)
            val centre = Point(candidate.back.x, 0f, candidate.back.z) + forward * (depth / 2f)
            val corners = listOf(
                centre + forward * (-0.5f * depth) + right * (-0.5f * wide),
                centre + forward * (0.5f * depth) + right * (-0.5f * wide),
                centre + forward * (0.5f * depth) + right * (0.5f * wide),
                centre + forward * (-0.5f * depth) + right * (0.5f * wide),
            )
            if (!isFootprintClearOfTracks(corners, ALIGNED_HOUSE_TRACK_CLEARANCE)) return null
            return candidate.forward to candidate.back
        }

        /** Exact port of `Map3DScene.Builder.isClearOfOpenTrack(_:)`. */
        fun isClearOfOpenTrack(outline: List<Point>): Boolean {
            if (!isFootprintClearOfTracks(outline, 4f)) return false
            for (platform in laidPlatforms) {
                if (platform.structure == TrackStructure.TUNNEL) continue
                val reach = abs(platform.offset) + platform.width / 2f + 1f
                for (i in 0 until platform.line.size - 1) {
                    val a = platform.line[i]
                    val b = platform.line[i + 1]
                    if (inside(a, listOf(outline))) return false
                    for (at in outline.indices) {
                        val c = outline[at]
                        val d = outline[(at + 1) % outline.size]
                        if (StationOutline.cross(a, b, c, d) ||
                            distance(c, a, b) < reach ||
                            distance(a, c, d) < reach ||
                            distance(b, c, d) < reach
                        ) {
                            return false
                        }
                    }
                }
            }
            return true
        }

        /** Exact port of `Map3DScene.Builder.isFootprintClearOfTracks(_:clearance:)`. */
        fun isFootprintClearOfTracks(corners: List<Point>, clearance: Float): Boolean {
            if (corners.size < 3) return true
            val openLines = ArrayList<List<Point>>()
            for (line in trackLines) {
                if (line.kind != TrackSectionKind.TUNNEL) openLines.add(line.points)
            }
            openLines.addAll(realTrackLines)
            for (line in openLines) {
                if (line.size < 2) continue
                for (k in 0 until line.size - 1) {
                    val a = line[k]
                    val b = line[k + 1]
                    if (inside(a, listOf(corners)) || inside(b, listOf(corners))) return false
                    for (i in corners.indices) {
                        val c = corners[i]
                        val d = corners[(i + 1) % corners.size]
                        if (StationOutline.cross(a, b, c, d) ||
                            distance(c, a, b) < clearance ||
                            distance(a, c, d) < clearance ||
                            distance(b, c, d) < clearance
                        ) {
                            return false
                        }
                    }
                }
            }
            return true
        }

        /** Exact port of `Map3DScene.Builder.bestBeside(depth:wide:platforms:middle:sides:slides:)`. */
        fun bestBeside(
            depth: Float,
            wide: Float,
            platforms: List<LaidPlatform>,
            middle: PathSample,
            sides: List<Float> = listOf(-1f, 1f),
            customSlides: List<Float>? = null,
        ): BesideResult {
            if (platforms.isEmpty()) {
                val forward = middle.right
                return BesideResult(forward, middle.point - forward * (depth / 2f), 0)
            }
            fun reachOf(side: Float, across: (LaidPlatform) -> FloatArray): Float {
                var outerMax: Float? = null
                for (platform in platforms) {
                    val path = Path.of(platform.line)
                    val v = if (path == null) {
                        0f
                    } else {
                        val at = path.at(path.length / 2f)
                        val offsets = across(platform)
                        var innerMax: Float? = null
                        for (off in offsets) {
                            val d = (at.point + at.right * off - middle.point).dot(middle.right) * side
                            innerMax = if (innerMax == null) d else swiftMax(innerMax, d)
                        }
                        innerMax ?: 0f
                    }
                    outerMax = if (outerMax == null) v else swiftMax(outerMax, v)
                }
                return outerMax ?: 0f
            }
            fun reach(side: Float): Float = reachOf(side) {
                floatArrayOf(it.offset - it.width / 2f, it.offset + it.width / 2f, -2.5f, 2.5f)
            }
            fun opensOnto(side: Float): Boolean =
                reachOf(side) { floatArrayOf(it.offset - it.width / 2f, it.offset + it.width / 2f) } >=
                    reachOf(side) { floatArrayOf(-2.5f, 2.5f) }
            fun farthest(side: Float, from: Float, to: Float, anchor: Point): List<Float> {
                val out = ArrayList<Float>()
                for (line in trackLines) {
                    for (p in line.points) {
                        val d = p - anchor
                        val across = d.dot(middle.right) * side
                        val along = abs(d.dot(middle.along))
                        if (across > from && across < to && along < wide / 2f + 4f) {
                            out.add(across)
                        }
                    }
                }
                return out
            }
            fun clear(side: Float, anchor: Point): Float {
                var edge = reach(side)
                for (step in 0 until 6) {
                    val hits = farthest(side, edge - 0.1f, edge + 5f, anchor)
                    if (hits.isEmpty()) break
                    var next = hits[0]
                    for (i in 1 until hits.size) next = swiftMax(next, hits[i])
                    edge = next + 2.5f
                }
                return edge + 1f
            }

            var maxLen: Float? = null
            for (p in platforms) {
                val len = Path.of(p.line)?.length ?: continue
                maxLen = if (maxLen == null) len else swiftMax(maxLen, len)
            }
            val half = if (maxLen != null) maxLen / 2f else 0f
            val slides = customSlides ?: floatArrayOf(0f, 1f, -1f, 2f, -2f)
                .map { it * (wide / 2f + 4f) }
                .filter { abs(it) <= swiftMax(half, 1f) }

            data class Choice(val side: Float, val slide: Float, val edge: Float, val blocked: Int, val shut: Int)
            var best: Choice? = null
            for (slide in slides) {
                for (side in sides) {
                    val anchor = middle.point + middle.along * slide
                    val edge = clear(side, anchor)
                    val choice = Choice(
                        side = side,
                        slide = slide,
                        edge = edge,
                        blocked = farthest(side, edge, edge + depth, anchor).size,
                        shut = if (opensOnto(side)) 0 else 1,
                    )
                    if (best == null || isBetterChoice(choice.blocked, choice.shut, abs(choice.slide), choice.side, best.blocked, best.shut, abs(best.slide), best.side)) {
                        best = choice
                    }
                }
            }
            val chosen = requireNotNull(best) { "bestBeside requires at least one side and one slide" }
            val forward = middle.right * chosen.side
            return BesideResult(forward, middle.point + middle.along * chosen.slide + forward * chosen.edge, chosen.blocked)
        }

        private fun isBetterChoice(
            b1: Int,
            s1: Int,
            sl1: Float,
            side1: Float,
            b2: Int,
            s2: Int,
            sl2: Float,
            side2: Float,
        ): Boolean {
            if (b1 != b2) return b1 < b2
            if (s1 != s2) return s1 < s2
            if (sl1 != sl2) return sl1 < sl2
            return side1 < side2
        }

        /** Exact port of `Map3DScene.Builder.planUndergroundExits(_:frame:)`. */
        fun planUndergroundExits(snapshot: Snapshot, frame: WorldFrame?) {
            val tunnelByStation = LinkedHashMap<StationID, MutableList<List<Point>>>()
            val nonTunnelStations = LinkedHashSet<StationID>()
            for (platform in snapshot.platforms) {
                if (platform.points.size <= 1) continue
                val sid = platform.station
                if (platform.structure == TrackStructure.TUNNEL) {
                    if (platform.points.any { contains(it.x.toDouble(), it.y.toDouble()) }) {
                        tunnelByStation.getOrPut(sid) { ArrayList() }.add(platform.points.map { point(it) + LIFTED })
                    }
                } else {
                    nonTunnelStations.add(sid)
                }
            }
            if (tunnelByStation.isEmpty()) return

            val surfaceTrackPoints = ArrayList<Point>()
            for (span in snapshot.edgeSpans) {
                if (span.kind != TrackSectionKind.TUNNEL && span.end > span.start) {
                    for (pt in span.points) {
                        surfaceTrackPoints.add(point(pt) + LIFTED)
                    }
                }
            }

            state.plannedExits.clear()
            state.exitCutouts.clear()
            for (id in tunnelByStation.keys.sorted()) {
                if (id in nonTunnelStations) continue
                val gameStation = stationsById[id] ?: continue
                if (gameStation.isDepot || gameStation.isSignal) continue
                val lines = tunnelByStation[id] ?: continue
                val longest = lines.mapNotNull { Path.of(it) }.maxByOrNull { it.length } ?: continue
                val mid = longest.at(longest.length / 2f)
                val worldX = originX + mid.point.x.toDouble() * METRE
                val worldY = originY + mid.point.z.toDouble() * METRE
                val recipe = recipe(id, worldX, worldY, Layout.Underground, frame, hooks.catalog)
                if (recipe.profile == Profile.LIGHT_RAIL) continue
                val extra = gameStation.expansion?.rawValue ?: 0
                val exits = if (recipe.profile == Profile.FORMOSA) {
                    emptyList()
                } else {
                    planExitsForStation(id, longest, extra, surfaceTrackPoints)
                }
                state.plannedExits[id] = exits
                for (exit in exits) {
                    val along = Point(exit.forward.x, 0f, exit.forward.z).normalized ?: Point(1f, 0f, 0f)
                    val left = UP.cross(along)
                    val corners = listOf(
                        exit.point + along * ENTRANCE_CUTOUT_MIN_X + left * ENTRANCE_CUTOUT_MIN_Y,
                        exit.point + along * ENTRANCE_CUTOUT_MAX_X + left * ENTRANCE_CUTOUT_MIN_Y,
                        exit.point + along * ENTRANCE_CUTOUT_MAX_X + left * ENTRANCE_CUTOUT_MAX_Y,
                        exit.point + along * ENTRANCE_CUTOUT_MIN_X + left * ENTRANCE_CUTOUT_MAX_Y,
                    )
                    state.exitCutouts.add(
                        ExitCutout(
                            ring = corners.map { Point2D(it.x.toDouble(), it.z.toDouble()) },
                            floor = exit.point.y - 2.5f,
                            along = along,
                        ),
                    )
                }
            }
        }

        /** Exact port of `Map3DScene.Builder.planExitsForStation(id:path:extra:surfaceTrackPoints:)`. */
        fun planExitsForStation(
            id: StationID,
            path: Path,
            extra: Int,
            surfaceTrackPoints: List<Point>,
        ): List<PlannedExit> {
            val slots = ArrayList<Pair<Float, Float>>()
            slots.add((1f / 6f) to -1f)
            slots.add((5f / 6f) to 1f)
            if (extra >= 1) {
                slots.add((1f / 3f) to 1f)
                slots.add((2f / 3f) to -1f)
            }
            if (extra >= 2) {
                slots.add(0.5f to 1f)
                slots.add(0.5f to -1f)
            }

            val boxes = hooks.undergroundBoxes.filter { it.station == id }
            val stationPlatforms = hooks.undergroundPlatforms.filter { it.station == id }
            val fallbackRailsY = stationPlatforms.firstOrNull()?.line?.firstOrNull()?.y ?: path.at(path.length * 0.5f).point.y
            val boxRailsY = boxes.firstOrNull()?.let { it.path[it.path.size / 2].y } ?: fallbackRailsY
            val isVaultCandidate = boxes.firstOrNull()?.let { (it.right - it.left) >= 14.5f && it.platformCount >= 2 } ?: false

            fun isTrackClear(footXZ: Point, forward: Point, ground: Float): Boolean {
                if (surfaceTrackPoints.isEmpty()) return true
                val left = UP.cross(forward)
                val mid = footXZ + forward * (-2.5f)
                for (pt in surfaceTrackPoints) {
                    if (abs(pt.y - ground) >= 5.0f) continue
                    val d = pt - mid
                    if (abs(d.dot(forward)) <= 4.5f && abs(d.dot(left)) <= 3.5f) return false
                }
                return true
            }

            val result = ArrayList<PlannedExit>(slots.size)
            for ((share, sign) in slots) {
                val at = path.at(path.length * share)
                val forward = (at.along * (-sign)).normalized ?: Point(1f, 0f, 0f)
                val left = UP.cross(forward)

                var chosenOut = 8.0f * sign
                for (candidate in floatArrayOf(8.0f * sign, 10.5f * sign, 13.0f * sign, -8.0f * sign)) {
                    val pt = at.point + at.right * candidate
                    val g = hooks.drawnGround(pt.x, pt.z)
                    if (isTrackClear(pt, forward, g)) {
                        chosenOut = candidate
                        break
                    }
                }

                val baseXZ = at.point + at.right * chosenOut
                val sampleOffsets = arrayOf(
                    ENTRANCE_PAVILION_MIN_X to ENTRANCE_PAVILION_MIN_Y,
                    ENTRANCE_PAVILION_MIN_X to ENTRANCE_PAVILION_MAX_Y,
                    -2.5f to ENTRANCE_PAVILION_MIN_Y,
                    -2.5f to ENTRANCE_PAVILION_MAX_Y,
                    ENTRANCE_PAVILION_MAX_X to ENTRANCE_PAVILION_MIN_Y,
                    ENTRANCE_PAVILION_MAX_X to ENTRANCE_PAVILION_MAX_Y,
                    ENTRANCE_PAVILION_MIN_X to 0f,
                    ENTRANCE_PAVILION_MAX_X to 0f,
                )
                val samples = sampleOffsets.map { (dx, dy) ->
                    val p = baseXZ + forward * dx + left * dy
                    hooks.drawnGround(p.x, p.z)
                }
                val entryPt = baseXZ + forward * ENTRANCE_PAVILION_MIN_X
                val entryGround = hooks.drawnGround(entryPt.x, entryPt.z)
                val footing = streetFooting(samples, entryGround)
                val foot = Point(baseXZ.x, footing.streetGround, baseXZ.z)

                val cover = footing.streetGround - boxRailsY
                val targetFloorY = if (isVaultCandidate && cover >= 13.0f) {
                    boxRailsY - DOME_RAIL_LOCAL_Z + 7.76f
                } else {
                    boxRailsY + PLATFORM_HEIGHT
                }
                val depth = swiftMax(5.0f, swiftMin(25.0f, footing.streetGround - targetFloorY))
                result.add(PlannedExit(foot, forward, depth, footing.skirtDrop, footing.entryDrop))
            }
            return result
        }

        /** Exact port of `Map3DScene.Builder.addEntrances(_:id:platforms:path:middle:frame:)`. */
        fun addEntrances(
            station: KitStation,
            id: StationID,
            platforms: List<LaidPlatform>,
            path: Path,
            middle: PathSample,
            frame: WorldFrame?,
        ) {
            if (station.profile == Profile.LIGHT_RAIL) return
            val extra = stationsById[id]?.expansion?.rawValue ?: 0
            data class Piece(val kind: String, val bounds: Bounds3D?, val at: Point, val forward: Point)
            val pieces = ArrayList<Piece>()
            when (station.profile) {
                Profile.ELEVATED -> {
                    var maxOut: Float? = null
                    for (p in platforms) {
                        val v = abs(p.offset) + p.width / 2f
                        maxOut = if (maxOut == null) v else swiftMax(maxOut, v)
                    }
                    val out = (maxOut ?: PLATFORM_EDGE) + 3f
                    for (sign in floatArrayOf(-1f, 1f)) {
                        for (level in 0..extra) {
                            val along = sign * (12f + level.toFloat() * 24f) * (if (level % 2 == 0) 1f else -1f)
                            val kit = StationKitBuilder(hooks.kitHooks)
                            hooks.kitHooks.emitStairHead(kit)
                            pieces.add(
                                Piece(
                                    kind = "stairHead",
                                    bounds = kit.bounds,
                                    at = middle.point + middle.along * along + middle.right * (sign * out),
                                    forward = middle.along * sign,
                                ),
                            )
                        }
                    }
                }
                else -> {
                    if (station.profile == Profile.FORMOSA && frame != null) {
                        hooks.addFormosaEntrances(frame)
                    } else {
                        val planned = state.plannedExits[id] ?: planExitsForStation(
                            id = id,
                            path = path,
                            extra = extra,
                            surfaceTrackPoints = trackLines.filter { it.kind != TrackSectionKind.TUNNEL }.flatMap { it.points },
                        )
                        for (exit in planned) {
                            val along = Point(exit.forward.x, 0f, exit.forward.z).normalized ?: Point(1f, 0f, 0f)
                            val left = UP.cross(along)
                            val chunkKey = key(exit.point)
                            emittedEntrances.add(
                                EntranceEmit(
                                    kind = "underground",
                                    key = chunkKey,
                                    point = exit.point,
                                    forward = along,
                                    depth = exit.depth,
                                    skirtDrop = exit.skirtDrop,
                                    entryDrop = exit.entryDrop,
                                ),
                            )
                            val canopyCenter = exit.point + along * (-2.5f)
                            emittedBikeRacks.add(BikeRackEmit(canopyCenter, along * -1f, width = 2.0f, length = 5.0f))
                            for (ySide in floatArrayOf(-1.05f, 1.05f)) {
                                state.exitLights.add(ExitLight(canopyCenter + left * ySide + Point(0f, 2.75f, 0f), along))
                            }
                        }
                        if (station.profile == Profile.CENTRAL_PARK) {
                            val kit = StationKitBuilder(hooks.kitHooks)
                            hooks.kitHooks.emitSupportedRoof(
                                kit,
                                x = 0f,
                                y = 6.8f,
                                z = 0f,
                                length = 39f + (station.seed % 7u).toFloat() * 2f,
                                width = 26f,
                                rise = 2.2f,
                                wave = true,
                                color = COLOR_GYM_GREEN,
                                base = 0f,
                            )
                            pieces.add(Piece("centralParkRoof", kit.bounds, middle.point, middle.along))
                        }
                    }
                }
            }
            val lit = if (station.profile == Profile.CENTRAL_PARK) pieces.size - 1 else pieces.size
            for (number in pieces.indices) {
                val piece = pieces[number]
                val foot = Point(piece.at.x, hooks.drawnGround(piece.at.x, piece.at.z), piece.at.z)
                emittedEntrances.add(EntranceEmit(piece.kind, key(foot), foot, piece.forward))
                if (number >= lit) continue
                val b = piece.bounds
                if (b != null) {
                    emittedBikeRacks.add(
                        BikeRackEmit(
                            exit = foot,
                            forward = piece.forward,
                            width = 2f * swiftMax(-b.min.z, b.max.z),
                            length = 2f * swiftMax(-b.min.x, b.max.x),
                        ),
                    )
                }
                val along = Point(piece.forward.x, 0f, piece.forward.z).normalized ?: Point(1f, 0f, 0f)
                val right = along.cross(UP)
                for (string in EXIT_STRINGS) {
                    state.exitLights.add(ExitLight(foot + along * string.x + right * string.z + Point(0f, string.y, 0f), along))
                }
            }
        }
    }

    // endregion
}
