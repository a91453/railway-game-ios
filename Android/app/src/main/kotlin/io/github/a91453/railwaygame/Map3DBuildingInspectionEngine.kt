package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayCurrency
import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Space
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.rounded
import io.github.a91453.railwaygame.Map3DFollowEngine.whole
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion

/*
 * Decision 2213 (Android 1:1 port of
 * `Sources/GamePresentation/Map3DBuildingInspection.swift`, 1,080 lines, Swift
 * 6.4.4): the card of a building, a landmark, a station or a bus stop tapped in
 * the 3D map, that of the buildings a track draft clears (decision 1080), and
 * the pins over the player's bus stops. With it, `Map3DBuildingWireframe.swift`,
 * the lines drawn round what a card is about.
 *
 * The built scene, the real bus library, the bus roads and the map's landmarks
 * are read through the small interfaces here, so each comes with its own port.
 * It changes no world. Nothing in the app reads this yet. Every type lives
 * inside the object. Change iOS first: the tests lock the Swift source.
 */
internal object Map3DBuildingInspectionEngine {
    // region The wireframe (`Map3DBuildingWireframe`)

    /** The colours of a wireframe, as `Map3DVertex.color` packs them: alpha, blue, green, red. */
    enum class Style(val visibleColor: UInt, val occludedColor: UInt) {
        /** A tapped building, landmark or station. */
        SELECTION(0xEEFF_D14Fu, 0x48FF_D14Fu),

        /** Buildings a track draft clears. */
        DEMOLITION_PREVIEW(0xF53D_4DFFu, 0x7657_6BFFu),
    }

    enum class EdgeKind { BOTTOM, TOP, VERTICAL }

    /** One line of a wireframe, in scene metres. */
    data class Segment(val start: Point, val end: Point, val kind: EdgeKind)

    /** `Map3DVertex` with no texture. */
    data class Vertex(val position: Point, val normal: Point, val color: UInt)

    /** The lines of one or more buildings, two vertices each: those seen, and those behind something. */
    data class Mesh(
        val segments: List<Segment>,
        val visibleVertices: List<Vertex>,
        val occludedVertices: List<Vertex>,
        val style: Style,
    ) {
        val isEmpty: Boolean get() = segments.isEmpty()

        companion object {
            fun empty(style: Style = Style.SELECTION): Mesh = Mesh(emptyList(), emptyList(), emptyList(), style)

            fun merging(meshes: List<Mesh>, style: Style): Mesh = Mesh(
                meshes.flatMap { it.segments },
                meshes.flatMap { it.visibleVertices },
                meshes.flatMap { it.occludedVertices },
                style,
            )
        }
    }

    /** How far out of the footprint, over the ground and over the roof the lines are drawn, in metres. */
    const val DEFAULT_INFLATION: Float = 0.18f
    const val DEFAULT_BOTTOM_LIFT: Float = 0.08f
    const val DEFAULT_TOP_LIFT: Float = 0.12f

    /** Two points nearer than a centimetre are one. */
    private const val SAME_POINT_SQUARED: Float = 1e-4f

    fun rectangleFootprint(centerX: Float, centerZ: Float, width: Float, depth: Float): List<Point> {
        val isRectangle = width.isFinite() && depth.isFinite() && centerX.isFinite() && centerZ.isFinite() && width > 0f && depth > 0f
        if (!isRectangle) return emptyList()
        val halfW = width / 2f
        val halfD = depth / 2f
        return listOf(
            Point(centerX - halfW, 0f, centerZ - halfD),
            Point(centerX + halfW, 0f, centerZ - halfD),
            Point(centerX + halfW, 0f, centerZ + halfD),
            Point(centerX - halfW, 0f, centerZ + halfD),
        )
    }

    /** The bottom ring, the top ring and the upright edges of a [footprint] standing on [ground], [height] metres tall. */
    fun buildWireframe(
        footprint: List<Point>,
        ground: Float,
        height: Float,
        style: Style = Style.SELECTION,
        inflation: Float = DEFAULT_INFLATION,
        bottomLift: Float = DEFAULT_BOTTOM_LIFT,
        topLift: Float = DEFAULT_TOP_LIFT,
    ): Mesh {
        if (!(ground.isFinite() && height.isFinite() && height > 0f)) return Mesh.empty(style)
        val cleaned = sanitizeRing(footprint)
        if (cleaned.size < 3) return Mesh.empty(style)
        val ring = if (inflation > 0f) inflateRing(cleaned, inflation) else cleaned
        val bottomY = ground + most(0f, bottomLift)
        val topY = ground + height + most(0f, topLift)
        val segments = ArrayList<Segment>(ring.size * 3)
        for ((y, kind) in listOf(bottomY to EdgeKind.BOTTOM, topY to EdgeKind.TOP)) {
            for (i in ring.indices) {
                val next = ring[(i + 1) % ring.size]
                segments.add(Segment(Point(ring[i].x, y, ring[i].z), Point(next.x, y, next.z), kind))
            }
        }
        for (p in ring) segments.add(Segment(Point(p.x, bottomY, p.z), Point(p.x, topY, p.z), EdgeKind.VERTICAL))
        val up = Point(0f, 1f, 0f)
        fun vertices(color: UInt): List<Vertex> = segments.flatMap { listOf(Vertex(it.start, up, color), Vertex(it.end, up, color)) }
        return Mesh(segments, vertices(style.visibleColor), vertices(style.occludedColor), style)
    }

    private fun areOnePoint(a: Point, b: Point): Boolean {
        val dx = a.x - b.x
        val dz = a.z - b.z
        return dx * dx + dz * dz <= SAME_POINT_SQUARED
    }

    /** [points] without those not finite, those the same as the one before, and a last one that repeats the first. */
    internal fun sanitizeRing(points: List<Point>): List<Point> {
        val result = ArrayList<Point>(points.size)
        for (p in points) {
            if (!(p.x.isFinite() && p.z.isFinite())) continue
            if (result.isNotEmpty() && areOnePoint(p, result[result.lastIndex])) continue
            result.add(Point(p.x, 0f, p.z))
        }
        while (result.size > 1 && areOnePoint(result[0], result[result.lastIndex])) result.removeAt(result.lastIndex)
        return result
    }

    /** Each corner pushed [amount] metres out from the middle of the corners. */
    private fun inflateRing(ring: List<Point>, amount: Float): List<Point> {
        val (cx, cz) = middle(ring)
        return ring.map { p ->
            val dx = p.x - cx
            val dz = p.z - cz
            val length = StrictMath.hypot(dx.toDouble(), dz.toDouble()).toFloat()
            if (!(length > 1e-4f)) return@map p
            val scale = amount / length
            Point(p.x + dx * scale, 0f, p.z + dz * scale)
        }
    }

    private data class Middle(val x: Float, val z: Float)

    /** The mean of the corners, seen from above. */
    private fun middle(points: List<Point>): Middle {
        val inv = 1f / points.size.toFloat()
        var x = 0f
        var z = 0f
        for (p in points) {
            x += p.x
            z += p.z
        }
        return Middle(x * inv, z * inv)
    }

    // endregion

    // region The card (`Map3DBuildingCard`)

    enum class Category(val rawValue: String, val symbolName: String) {
        RESIDENTIAL("residential", "house.fill"),
        COMMERCIAL("commercial", "storefront.fill"),
        INDUSTRIAL("industrial", "gearshape.2.fill"),
        CIVIC("civic", "building.columns.fill"),
        LANDMARK("landmark", "star.fill"),
        STATION("station", "tram.fill"),
        COMPANY_BUILDING("companyBuilding", "building.2.fill"),
        TEMPLE("temple", "sparkles"),
        TRANSPORT("transport", "bus.fill"),
        OTHER("other", "building.fill"),
        ;

        fun label(language: DisplayLanguage): String = when (this) {
            RESIDENTIAL -> language.pick("Residential", "住宅", "住宅")
            COMMERCIAL -> language.pick("Commercial", "商業", "商業")
            INDUSTRIAL -> language.pick("Industrial", "工業", "工業")
            CIVIC -> language.pick("Civic", "公共設施", "公共")
            LANDMARK -> language.pick("Landmark", "地標", "ランドマーク")
            STATION -> language.pick("Station", "車站", "駅")
            COMPANY_BUILDING -> language.pick("Company Building", "公司建物", "自社建物")
            TEMPLE -> language.pick("Temple", "寺廟", "寺院")
            TRANSPORT -> language.pick("Transport", "交通設施", "交通施設")
            // As iOS shows it: its table's "Building" is the act of building.
            OTHER -> language.pick("Building", "一般建物", "建設")
        }

        /** The title of a building with no name of its own. */
        fun defaultTitle(language: DisplayLanguage): String = when (this) {
            RESIDENTIAL -> language.pick("Residential Building", "住宅建築", "住宅建物")
            COMMERCIAL -> language.pick("Commercial Building", "商業大樓", "商業ビル")
            INDUSTRIAL -> language.pick("Industrial Building", "工業廠房", "工業施設")
            CIVIC -> language.pick("Civic Building", "公共建築", "公共施設")
            LANDMARK -> language.pick("Landmark", "地標建築", "ランドマーク")
            STATION -> language.pick("Railway Station", "鐵道車站", "鉄道駅")
            COMPANY_BUILDING -> language.pick("Company Building", "公司建物", "自社建物")
            TEMPLE -> language.pick("Temple", "寺廟建築", "寺院")
            TRANSPORT -> language.pick("Transport Facility", "交通設施", "交通施設")
            OTHER -> language.pick("City Building", "城市建物", "都市の建物")
        }
    }

    /** What the card shown for a tapped building says, and the lines drawn round it. */
    data class Card(
        val id: String,
        val title: String,
        val category: Category,
        val categoryLabel: String,
        val floors: Int,
        val floorsEstimated: Boolean,
        val heightMetres: Float,
        val metricsText: String,
        val subtitle: String? = null,
        val demolitionNotice: String? = null,
        val isDemolitionPreview: Boolean = false,
        val anchor: Point,
        val wireframe: Mesh,
        /** A tapped bus stop's route and station, for the card's buttons. */
        val busRouteID: Long? = null,
        val linkedStationID: StationID? = null,
    )

    // endregion

    // region What a tap reads

    /** The ground's height, in metres, at a scene point (`Map3DPick.Ground`). */
    fun interface Ground {
        fun height(x: Float, z: Float): Float
    }

    /** What is under a tap (`Map3DPick.Hit`): in the scene's metres, and in world units seen from above. */
    data class Hit(val point: Point, val plan: CatalogPlanPoint) {
        val row: Long get() = plan.y / LandBlocksEngine.CELL_LENGTH
        val column: Long get() = plan.x / LandBlocksEngine.CELL_LENGTH
    }

    /** A model standing in a chunk, by its name in the catalogue, and its place, column by column. */
    class Prop(val model: String, val transform: FloatArray)

    data class Chunk(val minimum: Point, val maximum: Point, val props: List<Prop>)

    /** A building of the real footprints (`Map3DFootprints.Building`), its rings in world units. */
    data class Footprint(val rings: List<List<CatalogWorldVector>>, val use: Int, val storeys: Int) {
        /** The storeys it is drawn with: two where they are not known. */
        val drawnStoreys: Int get() = if (storeys > 0) storeys else 2
    }

    /** What of the built scene a tap reads (`Map3DScene`). */
    interface Scene {
        val space: Space

        /** The ground as the scene draws it (`Map3DPick.ground(of:world:)`). */
        val ground: Ground
        val chunks: List<Chunk> get() = emptyList()

        /** The real footprints in [region], in their order, or `null` with no footprint tiles. */
        fun footprints(region: WorldRegion): List<Footprint>? = null
    }

    data class RealRouteStop(val stopName: String, val routeName: String, val point: CatalogPlanPoint, val distanceMetres: Double)

    /** What of the real bus stops a tap reads (`RealBusLibrary`). */
    interface RealBuses {
        /** The name of the stop nearest [point] within [metres] (`stops(around:frame:within:).nearest(to:within:)`). */
        fun nearestStopName(point: CatalogPlanPoint, metres: Double): String?

        fun routeStops(point: CatalogPlanPoint, metres: Double): List<RealRouteStop>
    }

    /** Where a saved route's stops stand by the road, its station last when it has one (`BusRoads.way(ofSaved:station:).stops`). */
    fun interface BusRoads {
        fun stops(saved: List<LandBlockPosition>, station: CatalogPlanPoint?): List<CatalogPlanPoint>
    }

    /** `StationLandmarks.Kind`, with the storeys and metres its buildings usually have. */
    enum class LandmarkKind(val floors: Int, val heightMetres: Float) {
        UNIVERSITY(5, 18f),
        SCHOOL(4, 14f),
        HOSPITAL(8, 27f),
        PARK(1, 4f),
        MARKET(2, 7f),
        MALL(6, 22f),
    }

    /** `PlaceNames.Name`. */
    data class PlaceName(val chinese: String, val english: String? = null, val japanese: String? = null) {
        fun name(language: DisplayLanguage): String = when (language) {
            DisplayLanguage.JAPANESE -> if (japanese.isNullOrEmpty()) english ?: chinese else japanese
            DisplayLanguage.ENGLISH -> english ?: chinese
            DisplayLanguage.TRADITIONAL_CHINESE -> chinese
        }
    }

    /** A named place, and how far off it is; [area] in square metres, 0 when not known. */
    data class NearLandmark(
        val name: PlaceName,
        val kind: LandmarkKind,
        val coordinate: Coordinate,
        val area: Double,
        val metres: Double,
    )

    /** The map's landmarks within some metres of a place, the nearest first (`StationLandmarks.landmarks(near:within:)`). */
    fun interface Landmarks {
        fun near(coordinate: Coordinate, metres: Double): List<NearLandmark>
    }

    /** `RealWorldFrame(world:)`: `null` on a made-up map. */
    fun frame(world: GameWorldEngine.GameWorld): WorldFrame? =
        world.geoAnchor?.let { WorldFrame.of(it, world.geoAnchorBounds ?: world.bounds) }

    // endregion

    // region Storeys, metres and kinds

    const val STOREY_HEIGHT: Float = 3.2f

    /** The whole storeys of a building [heightMetres] tall, at least 1. */
    fun estimateFloors(heightMetres: Float, storeyHeight: Float = STOREY_HEIGHT): Int {
        if (!(heightMetres.isFinite() && storeyHeight.isFinite() && heightMetres > 0f && storeyHeight > 0f)) return 1
        return maxOf(1, Math.toIntExact(wholeOf(heightMetres / storeyHeight)))
    }

    /** The metres of [floors] storeys; [storeyHeight] itself where either is no use, as in Swift. */
    fun estimateHeight(floors: Int, storeyHeight: Float = STOREY_HEIGHT): Float {
        if (!(floors > 0 && storeyHeight.isFinite() && storeyHeight > 0f)) return storeyHeight
        return floors.toFloat() * storeyHeight
    }

    private fun wholeOf(value: Float): Long = whole(rounded(value).toDouble())

    fun formatMetrics(floors: Int, estimated: Boolean, heightMetres: Float, language: DisplayLanguage): String {
        val storeys = maxOf(1, floors)
        val metres = maxOf(1L, if (heightMetres.isFinite()) wholeOf(heightMetres) else 3L)
        return if (estimated) {
            language.pick("~$storeys floors · $metres m", "約 $storeys 層 · $metres 公尺", "約${storeys}階建て · $metres m")
        } else {
            language.pick("$storeys floors · $metres m", "$storeys 層 · $metres 公尺", "${storeys}階建て · $metres m")
        }
    }

    fun category(use: CityBuildingUse): Category = when (use) {
        CityBuildingUse.RESIDENTIAL -> Category.RESIDENTIAL
        CityBuildingUse.COMMERCIAL, CityBuildingUse.OFFICE -> Category.COMMERCIAL
        CityBuildingUse.INDUSTRIAL, CityBuildingUse.AGRICULTURAL -> Category.INDUSTRIAL
        CityBuildingUse.CIVIC -> Category.CIVIC
        CityBuildingUse.LEISURE, CityBuildingUse.PARK -> Category.LANDMARK
    }

    /** The category of a footprint's use code. */
    fun footprintCategory(use: Int, storeys: Int): Category = when (use) {
        1, 6, 9 -> Category.INDUSTRIAL
        2, 4, 7, 8, 12 -> Category.CIVIC
        3, 5 -> Category.COMMERCIAL
        10 -> Category.TEMPLE
        13 -> Category.TRANSPORT
        else -> if (storeys > 0) Category.RESIDENTIAL else Category.OTHER
    }

    /** The category of a PLATEAU city tile's usage code. */
    fun tileCategory(usage: Int): Category = when (usage) {
        in 401..404 -> Category.COMMERCIAL
        413, 414 -> Category.RESIDENTIAL
        421, 422 -> Category.CIVIC
        431 -> Category.TRANSPORT
        441 -> Category.INDUSTRIAL
        454 -> Category.TEMPLE
        else -> Category.OTHER
    }

    data class Dimensions(val floors: Int, val heightMetres: Float)

    /** The storeys and metres the card gives a company's building; not GameCore's storeys of the same kind. */
    fun estimatedDimensions(kind: CityPlacedBuildingKind): Dimensions = when (kind) {
        CityPlacedBuildingKind.HOUSE -> Dimensions(3, 9.6f)
        CityPlacedBuildingKind.SHOP -> Dimensions(2, 7.2f)
        CityPlacedBuildingKind.OFFICE -> Dimensions(8, 26f)
        CityPlacedBuildingKind.DEPARTMENT_STORE -> Dimensions(7, 24f)
        CityPlacedBuildingKind.HOTEL -> Dimensions(10, 32f)
        CityPlacedBuildingKind.SCHOOL -> Dimensions(4, 14f)
        CityPlacedBuildingKind.HOSPITAL -> Dimensions(6, 20f)
        CityPlacedBuildingKind.TEMPLE -> Dimensions(2, 10f)
        CityPlacedBuildingKind.NIGHT_MARKET -> Dimensions(1, 5f)
        CityPlacedBuildingKind.RAILWAY_MUSEUM -> Dimensions(3, 12f)
        CityPlacedBuildingKind.MORNING_MARKET -> Dimensions(1, 10.5f)
        CityPlacedBuildingKind.OFFICE_TOWER -> Dimensions(12, 44f)
        CityPlacedBuildingKind.LEISURE_FARM -> Dimensions(1, 13.6f)
        CityPlacedBuildingKind.THEATRE -> Dimensions(3, 18.5f)
        CityPlacedBuildingKind.SPORTS_ARENA -> Dimensions(3, 18f)
        CityPlacedBuildingKind.AMUSEMENT_PARK -> Dimensions(3, 14f)
        CityPlacedBuildingKind.WHARF -> Dimensions(2, 7.5f)
        CityPlacedBuildingKind.MARINA -> Dimensions(2, 7f)
        CityPlacedBuildingKind.PARK -> Dimensions(1, 4f)
    }

    /** `PlacedBuildingKind.title(in:)`. */
    fun title(kind: CityPlacedBuildingKind, language: DisplayLanguage): String = when (kind) {
        CityPlacedBuildingKind.HOUSE -> language.pick("House", "小住宅", "住宅")
        CityPlacedBuildingKind.SHOP -> language.pick("Shop", "商店", "商店")
        CityPlacedBuildingKind.OFFICE -> language.pick("Office block", "辦公大樓", "オフィスビル")
        CityPlacedBuildingKind.WHARF -> language.pick("Wharf", "漁人碼頭", "波止場")
        CityPlacedBuildingKind.MARINA -> language.pick("Marina", "遊艇港", "マリーナ")
        CityPlacedBuildingKind.DEPARTMENT_STORE -> language.pick("Department store", "百貨公司", "百貨店")
        CityPlacedBuildingKind.HOTEL -> language.pick("Hotel", "飯店", "ホテル")
        CityPlacedBuildingKind.AMUSEMENT_PARK -> language.pick("Amusement park", "遊樂園", "遊園地")
        CityPlacedBuildingKind.PARK -> language.pick("Park", "公園", "公園")
        CityPlacedBuildingKind.TEMPLE -> language.pick("Temple", "廟", "寺院")
        CityPlacedBuildingKind.SCHOOL -> language.pick("School", "學校", "学校")
        CityPlacedBuildingKind.HOSPITAL -> language.pick("Hospital", "醫院", "病院")
        CityPlacedBuildingKind.NIGHT_MARKET -> language.pick("Night market", "夜市", "夜市")
        CityPlacedBuildingKind.RAILWAY_MUSEUM -> language.pick("Railway museum", "鐵道博物館", "鉄道博物館")
        CityPlacedBuildingKind.MORNING_MARKET -> language.pick("Morning market", "早市", "朝市")
        CityPlacedBuildingKind.OFFICE_TOWER -> language.pick("Office tower", "玻璃商辦", "オフィスタワー")
        CityPlacedBuildingKind.LEISURE_FARM -> language.pick("Leisure farm", "休閒農場", "観光農園")
        CityPlacedBuildingKind.THEATRE -> language.pick("Theatre", "劇場", "劇場")
        CityPlacedBuildingKind.SPORTS_ARENA -> language.pick("Sports arena", "體育館", "アリーナ")
    }

    /** Whether ([x], [z]) is inside [polygon], seen from above. */
    fun pointInPolygon(x: Float, z: Float, polygon: List<Point>): Boolean {
        if (polygon.size < 3) return false
        var inside = false
        var b = polygon[polygon.lastIndex]
        for (a in polygon) {
            if ((a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x) inside = !inside
            b = a
        }
        return inside
    }

    // endregion

    // region Stations and buildings

    private fun flat(space: Space, plan: CatalogPlanPoint): Point = space.point(WorldCoordinate(plan.x, plan.y))

    /** The card of the player's station [id]. */
    fun inspectStation(
        id: StationID,
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
    ): Card? {
        val station = GameWorldEngine.station(world, id) ?: return null
        val base = flat(space, station.location)
        val y = ground.height(base.x, base.z)
        val platforms = maxOf(1, GameWorldEngine.trackPlatforms(world, id).size)
        val width = if (station.isDepot) 28f else minOf(48, 18 + platforms * 4).toFloat()
        val depth = if (station.isDepot) 20f else minOf(32, 14 + platforms * 3).toFloat()
        val floors = if (station.expansion != null) 3 else if (station.commerce != null) 2 else 1
        val height = if (station.isDepot) 8.5f else floors.toFloat() * 3.8f + 2.5f
        return Card(
            id = "station-${id.rawValue}",
            title = station.name,
            category = Category.STATION,
            categoryLabel = Category.STATION.label(language),
            floors = floors,
            floorsEstimated = true,
            heightMetres = height,
            metricsText = formatMetrics(floors, true, height, language),
            subtitle = if (station.isDepot) {
                language.pick("Depot", "機廠", "車両基地")
            } else {
                language.pick("$platforms platforms", "$platforms 座月台", "${platforms}面のホーム")
            },
            anchor = Point(base.x, y + height, base.z),
            wireframe = buildWireframe(rectangleFootprint(base.x, base.z, width, depth), y, height),
        )
    }

    /** The card of a building the company placed; in the warning's colours when a track draft clears it. */
    fun inspectPlacedBuilding(
        building: PlacedBldg,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
        demolitionCost: Money? = null,
        isDemolitionPreview: Boolean = false,
        currency: DisplayCurrency = DisplayCurrency.TWD,
    ): Card {
        val centre = flat(space, building.centre)
        val y = ground.height(centre.x, centre.z)
        val side = most(4f, (building.kind.side.toDouble() / Map3DFollowEngine.METRE).toFloat())
        val (floors, height) = estimatedDimensions(building.kind)
        val residents = building.residents
        val jobs = building.jobs
        return Card(
            id = "placed-${building.id}${if (isDemolitionPreview) "-demolish" else ""}",
            title = title(building.kind, language),
            category = Category.COMPANY_BUILDING,
            categoryLabel = Category.COMPANY_BUILDING.label(language),
            floors = floors,
            floorsEstimated = true,
            heightMetres = height,
            metricsText = formatMetrics(floors, true, height, language),
            subtitle = when {
                residents > 0L && jobs > 0L -> language.pick(
                    "$residents residents · $jobs jobs",
                    "居民 $residents 人 · 就業 $jobs 人",
                    "住民${residents}人 · 雇用${jobs}人",
                )
                residents > 0L -> language.pick("$residents residents", "居民 $residents 人", "住民${residents}人")
                jobs > 0L -> language.pick("$jobs jobs", "就業 $jobs 人", "雇用${jobs}人")
                else -> null
            },
            demolitionNotice = if (isDemolitionPreview) willBeDemolished(demolitionCost, currency, language) else null,
            isDemolitionPreview = isDemolitionPreview,
            anchor = Point(centre.x, y + height, centre.z),
            wireframe = buildWireframe(
                rectangleFootprint(centre.x, centre.z, side, side),
                y,
                height,
                if (isDemolitionPreview) Style.DEMOLITION_PREVIEW else Style.SELECTION,
            ),
        )
    }

    private fun willBeDemolished(cost: Money?, currency: DisplayCurrency, language: DisplayLanguage): String {
        if (cost == null || cost.amount <= 0L) {
            return language.pick("Will be demolished by track", "鋪軌將拆遷此建物", "線路敷設で解体予定")
        }
        val money = currency.moneyText(cost)
        return language.pick(
            "Will be demolished by track (est. $money)",
            "鋪軌將拆遷此建物（拆遷費 $money）",
            "線路敷設で解体予定（解体費 約$money）",
        )
    }

    /** The card of a real building; `null` when its [footprint] is no shape. A [landmarkName] makes it a landmark. */
    fun inspectRealBuilding(
        footprint: List<Point>,
        ground: Float,
        heightMetres: Float,
        storeys: Int?,
        category: Category,
        landmarkName: String? = null,
        id: String,
        language: DisplayLanguage,
    ): Card? {
        val height = most(3f, if (heightMetres.isFinite()) heightMetres else 3f)
        val wireframe = buildWireframe(footprint, ground, height)
        if (wireframe.isEmpty) return null
        val known = storeys?.takeIf { it > 0 }
        val floors = known ?: estimateFloors(height)
        val shown = if (landmarkName != null) Category.LANDMARK else category
        val (cx, cz) = middle(footprint)
        return Card(
            id = id,
            title = landmarkName ?: shown.defaultTitle(language),
            category = shown,
            categoryLabel = shown.label(language),
            floors = floors,
            floorsEstimated = known == null,
            heightMetres = height,
            metricsText = formatMetrics(floors, known == null, height, language),
            anchor = Point(cx, ground + height, cz),
            wireframe = wireframe,
        )
    }

    /** The card of the city's own building on [cell]. */
    fun inspectCityBuilding(
        building: CityBuilding,
        cell: CityBuildingCell,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
    ): Card {
        val length = LandBlocksEngine.CELL_LENGTH.toDouble()
        val worldX = whole(DisplayTextEngine.swiftRounded((cell.column.toDouble() + 0.5) * length))
        val worldY = whole(DisplayTextEngine.swiftRounded((cell.row.toDouble() + 0.5) * length))
        val centre = space.point(WorldCoordinate(worldX, worldY))
        val y = ground.height(centre.x, centre.z)
        val floors = maxOf(1, Math.toIntExact(building.density.floors))
        val height = estimateHeight(floors)
        val category = category(building.use)
        return Card(
            id = "city-${cell.row}-${cell.column}",
            title = category.defaultTitle(language),
            category = category,
            categoryLabel = category.label(language),
            floors = floors,
            floorsEstimated = false,
            heightMetres = height,
            metricsText = formatMetrics(floors, false, height, language),
            anchor = Point(centre.x, y + height, centre.z),
            wireframe = buildWireframe(rectangleFootprint(centre.x, centre.z, 42f, 42f), y, height),
        )
    }

    /** The card of the buildings a track draft clears, all of their lines in one; `null` when it clears none. */
    fun demolitionPreview(
        cleared: List<PlacedBldg>,
        cost: Money? = null,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
        currency: DisplayCurrency = DisplayCurrency.TWD,
    ): Card? {
        if (cleared.isEmpty()) return null
        if (cleared.size == 1) return inspectPlacedBuilding(cleared.first(), space, ground, language, cost, true, currency)
        val cards = cleared.map { inspectPlacedBuilding(it, space, ground, language, isDemolitionPreview = true) }
        val floors = cards.maxOf { it.floors }
        val height = highest(cards.map { it.heightMetres })
        val (x, z) = middle(cards.map { it.anchor })
        val count = cleared.size
        val names = cleared.take(3).joinToString(language.pick(", ", "、", "、")) { title(it.kind, language) }
        val money = cost?.takeIf { it.amount > 0L }?.let { currency.moneyText(it) }
        return Card(
            id = "demolition-${cleared.joinToString("-") { it.id.toString() }}",
            title = language.pick("Demolition Preview ($count)", "拆遷預覽（$count 棟）", "解体プレビュー（${count}棟）"),
            category = Category.COMPANY_BUILDING,
            categoryLabel = Category.COMPANY_BUILDING.label(language),
            floors = floors,
            floorsEstimated = true,
            heightMetres = height,
            metricsText = formatMetrics(floors, true, height, language),
            subtitle = if (count > 3) {
                // As iOS shows it: its Japanese counts railway lines.
                language.pick("$names and ${count - 3} more", "$names 等 $count 棟", "${names}ほか${count - 3}路線")
            } else {
                names
            },
            demolitionNotice = if (money != null) {
                language.pick(
                    "Track draft clears $count buildings (est. $money)",
                    "鋪軌預覽將拆遷 $count 棟建物（拆遷費 $money）",
                    "線路案で建物${count}棟を解体予定（解体費 約$money）",
                )
            } else {
                language.pick("Track draft clears $count buildings", "鋪軌預覽將拆遷 $count 棟建物", "線路案で建物${count}棟を解体予定")
            },
            isDemolitionPreview = true,
            anchor = Point(x, highest(cards.map { it.anchor.y }), z),
            wireframe = Mesh.merging(cards.map { it.wireframe }, Style.DEMOLITION_PREVIEW),
        )
    }

    /** Swift's `max()`: the first of equals. */
    private fun highest(values: List<Float>): Float = values.reduce { best, next -> if (best < next) next else best }

    // endregion

    // region Bus stops

    /** The catalogue's names of a bus stop's pole or shelter, in every region. */
    val BUS_STOP_MODELS: Set<String> = setOf("prop-busStop", "scenery-busStopPole", "jp-bus-stop", "fi-bus-stop", "fi-shelter")

    const val PLAYER_STOP_REACH_METRES: Double = 30.0
    const val REAL_STOP_REACH_METRES: Double = 24.0
    const val NEAR_STATION_METRES: Long = 220L

    /** `BusRouteText.name(_:city:in:)`. */
    fun routeName(route: Long, city: Boolean, language: DisplayLanguage): String = if (city) {
        language.pick("City bus $route", "市區公車 $route 號", "市内バス${route}系統")
    } else {
        language.pick("Feeder bus $route", "接駁公車 $route 號", "フィーダーバス${route}系統")
    }

    /**
     * `BusRouteText.stops(_:)` as iOS shows it: in Japanese the railway's word
     * for its stations, and English for one. `buses(_:)` is English everywhere.
     */
    private fun stopsText(count: Int, language: DisplayLanguage): String =
        if (count == 1) language.pick("1 stop", "共 1 個站牌", "1 stop") else language.pick("$count stops", "共 $count 個站牌", "${count}駅")

    private fun busesText(count: Long): String = if (count == 1L) "1 bus" else "$count buses"

    private fun routes(world: GameWorldEngine.GameWorld): List<BusRouteEngine.BusRoute> =
        world.busRoutes.map { BusRouteEngine.BusRoute.fromJson(it.raw) }

    /** The card of a stop of the player's bus [route] at [stop]. */
    fun inspectPlayerBusStop(
        route: BusRouteEngine.BusRoute,
        stop: CatalogPlanPoint,
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        realBuses: RealBuses? = null,
        language: DisplayLanguage,
    ): Card {
        val at = flat(space, stop)
        val y = ground.height(at.x, at.z)
        val name = routeName(route.id, route.station == null, language)
        val realName = if (frame(world) == null) null else realBuses?.nearestStopName(stop, 80.0)
        val headway = route.headway
        val linked = (route.station ?: route.transfer?.station)?.let { StationID(it) }
        val station = linked?.let { GameWorldEngine.station(world, it) }
        return Card(
            id = "bus-route-${route.id}-${stop.x}-${stop.y}",
            title = realName ?: name,
            category = Category.TRANSPORT,
            categoryLabel = busStopText(language),
            floors = 1,
            floorsEstimated = false,
            heightMetres = 3.2f,
            metricsText = if (headway != null) {
                language.pick(
                    "$name · every $headway min · ${busesText(route.buses)}",
                    "$name · 每 $headway 分 · ${route.buses} 輛車",
                    "$name · ${headway}分間隔 · ${busesText(route.buses)}",
                )
            } else {
                language.pick("$name · no buses", "$name · 停駛中", "$name · バスなし")
            },
            subtitle = if (station != null) {
                language.pick("Transfer: ${station.name}", "轉乘：${station.name}", "乗り換え：${station.name}")
            } else {
                stopsText(route.stops.size, language)
            },
            anchor = Point(at.x, y + 3.2f, at.z),
            wireframe = buildWireframe(rectangleFootprint(at.x, at.z, 4.4f, 4.4f), y, 3.2f),
            busRouteID = route.id,
            linkedStationID = linked,
        )
    }

    private fun busStopText(language: DisplayLanguage): String = language.pick("Bus Stop", "公車站牌", "バス停")

    private fun nearText(station: Station, language: DisplayLanguage): String =
        language.pick("Near ${station.name}", "鄰近 ${station.name}", "${station.name}付近")

    /** Where [route]'s stops stand: by the road where [busRoads] says so for each, else the middles of their cells. */
    fun stopPoints(
        route: BusRouteEngine.BusRoute,
        world: GameWorldEngine.GameWorld,
        busRoads: BusRoads? = null,
    ): List<CatalogPlanPoint> {
        if (busRoads != null) {
            val station = route.station?.let { GameWorldEngine.station(world, StationID(it)) }?.location
            val stops = busRoads.stops(route.stops, station)
            val snapped = if (station == null) stops else stops.dropLast(1)
            if (snapped.size == route.stops.size) return snapped
        }
        return route.stops.map { BusRouteEditorEngine.middle(it) }
    }

    /** The card of the bus stop at [hit]: the player's within 30 m, a real one within 24 m, or a pole within 14 m. */
    fun inspectBusStop(
        hit: Hit,
        world: GameWorldEngine.GameWorld,
        scene: Scene,
        busRoads: BusRoads? = null,
        realBuses: RealBuses? = null,
        language: DisplayLanguage,
    ): Card? =
        playerStopNear(hit, world, busRoads)?.let { (route, stop) ->
            inspectPlayerBusStop(route, stop, world, scene.space, scene.ground, realBuses, language)
        }
            ?: realBuses?.let { inspectRealBusStop(hit, world, scene, it, language) }
            ?: inspectBusStopPole(hit, world, scene, realBuses, language)

    private fun playerStopNear(
        hit: Hit,
        world: GameWorldEngine.GameWorld,
        busRoads: BusRoads?,
    ): Pair<BusRouteEngine.BusRoute, CatalogPlanPoint>? {
        val reach = PLAYER_STOP_REACH_METRES * Map3DFollowEngine.METRE
        var best: Pair<BusRouteEngine.BusRoute, CatalogPlanPoint>? = null
        var nearest = Double.POSITIVE_INFINITY
        for (route in routes(world)) {
            for (stop in stopPoints(route, world, busRoads)) {
                val dx = Math.subtractExact(hit.plan.x, stop.x).toDouble()
                val dy = Math.subtractExact(hit.plan.y, stop.y).toDouble()
                val squared = dx * dx + dy * dy
                if (squared <= reach * reach && squared < nearest) {
                    best = route to stop
                    nearest = squared
                }
            }
        }
        return best
    }

    private fun inspectRealBusStop(
        hit: Hit,
        world: GameWorldEngine.GameWorld,
        scene: Scene,
        realBuses: RealBuses,
        language: DisplayLanguage,
    ): Card? {
        if (frame(world) == null) return null
        val nearby = realBuses.routeStops(hit.plan, REAL_STOP_REACH_METRES)
        val nearest = nearby.minByOrNull { it.distanceMetres } ?: return null
        val names = nearby.filter { it.stopName == nearest.stopName }.map { it.routeName }.filter { it.isNotEmpty() }.distinct()
        val shown = names.take(4).joinToString(" / ")
        val at = flat(scene.space, nearest.point)
        val y = scene.ground.height(at.x, at.z)
        val station = nearStation(world, nearest.point)
        return Card(
            id = "real-bus-stop-${nearest.point.x}-${nearest.point.y}",
            title = nearest.stopName,
            category = Category.TRANSPORT,
            categoryLabel = busStopText(language),
            floors = 1,
            floorsEstimated = false,
            heightMetres = 3f,
            metricsText = when {
                names.isEmpty() -> language.pick("City bus stop", "市區公車站牌", "市内バス停")
                names.size > 4 -> language.pick(
                    "$shown +${names.size - 4} more",
                    "$shown 等 ${names.size} 線",
                    "$shown ほか${names.size - 4}",
                )
                else -> shown
            },
            subtitle = station?.let { nearText(it, language) },
            anchor = Point(at.x, y + 3f, at.z),
            wireframe = buildWireframe(rectangleFootprint(at.x, at.z, 3.6f, 3.6f), y, 3f),
            linkedStationID = station?.id,
        )
    }

    private fun nearStation(world: GameWorldEngine.GameWorld, point: CatalogPlanPoint): Station? =
        GameWorldEngine.stationNear(world, point, NEAR_STATION_METRES * WorldCoordinate.UNITS_PER_METRE)

    private fun inspectBusStopPole(
        hit: Hit,
        world: GameWorldEngine.GameWorld,
        scene: Scene,
        realBuses: RealBuses?,
        language: DisplayLanguage,
    ): Card? {
        var best: Point? = null
        var nearest = Float.POSITIVE_INFINITY
        for (chunk in scene.chunks) {
            val isNear = hit.point.x >= chunk.minimum.x - 16f && hit.point.x <= chunk.maximum.x + 16f &&
                hit.point.z >= chunk.minimum.z - 16f && hit.point.z <= chunk.maximum.z + 16f
            if (!isNear) continue
            for (prop in chunk.props) {
                if (prop.model !in BUS_STOP_MODELS || prop.transform.size < 15) continue
                val at = Point(prop.transform[12], prop.transform[13], prop.transform[14])
                val dx = at.x - hit.point.x
                val dz = at.z - hit.point.z
                val squared = dx * dx + dz * dz
                if (squared <= 14f * 14f && squared < nearest) {
                    best = at
                    nearest = squared
                }
            }
        }
        val at = best ?: return null
        val realName = if (frame(world) == null) null else realBuses?.nearestStopName(hit.plan, 100.0)
        val station = nearStation(world, hit.plan)
        return Card(
            id = "prop-bus-stop-${wholeOf(at.x)}-${wholeOf(at.z)}",
            title = realName ?: busStopText(language),
            category = Category.TRANSPORT,
            categoryLabel = busStopText(language),
            floors = 1,
            floorsEstimated = false,
            heightMetres = 3f,
            metricsText = language.pick("Street bus stop", "街道公車站牌", "路上バス停"),
            subtitle = station?.let { nearText(it, language) },
            anchor = Point(at.x, at.y + 3f, at.z),
            wireframe = buildWireframe(rectangleFootprint(at.x, at.z, 3.6f, 2.6f), at.y, 3f),
            linkedStationID = station?.id,
        )
    }

    // endregion

    // region Whatever is under a tap

    /** The bus stop, building or landmark under [hit]; `null` on empty ground, water or open space. */
    fun inspect(
        hit: Hit,
        world: GameWorldEngine.GameWorld,
        scene: Scene,
        landmarks: Landmarks? = null,
        busRoads: BusRoads? = null,
        realBuses: RealBuses? = null,
        language: DisplayLanguage,
    ): Card? {
        inspectBusStop(hit, world, scene, busRoads, realBuses, language)?.let { return it }

        val margin = 4L * WorldCoordinate.UNITS_PER_METRE
        val placed = world.placedBuildings.firstOrNull { building ->
            val half = building.kind.side / 2L + margin
            Math.absExact(Math.subtractExact(hit.plan.x, building.centre.x)) <= half &&
                Math.absExact(Math.subtractExact(hit.plan.y, building.centre.y)) <= half
        }
        if (placed != null) return inspectPlacedBuilding(placed, scene.space, scene.ground, language)

        val frame = frame(world)
        if (frame != null) {
            val here = frame.coordinate(hit.plan.x.toDouble(), hit.plan.y.toDouble())
            val landmark = landmarks?.near(here, 42.0)?.firstOrNull()
            val building = footprintAt(hit, scene)
            if (building != null) return inspectFootprint(building, scene, landmark, language)
            if (landmark != null && landmark.metres <= 35.0) return inspectLandmark(landmark, frame, scene, language)
        }

        val building = world.buildings.building(hit.row, hit.column) ?: return null
        if (building.use == CityBuildingUse.PARK) return null
        return inspectCityBuilding(building, CityBuildingCell(hit.row, hit.column), scene.space, scene.ground, language)
    }

    private data class Outlined(val building: Footprint, val outline: List<Point>)

    /** The first footprint the tap is in, else the one whose corners' middle is nearest within 8 m. */
    private fun footprintAt(hit: Hit, scene: Scene): Outlined? {
        val span = (50L * WorldCoordinate.UNITS_PER_METRE).toDouble()
        val x = hit.plan.x.toDouble()
        val y = hit.plan.y.toDouble()
        val footprints = scene.footprints(WorldRegion(x - span, y - span, x + span, y + span)) ?: return null
        var fallback: Outlined? = null
        var nearest = Float.POSITIVE_INFINITY
        for (building in footprints) {
            val ring = building.rings.firstOrNull() ?: continue
            if (ring.size < 3) continue
            val outline = ring.map { at ->
                val corner = WorldCoordinate(whole(DisplayTextEngine.swiftRounded(at.x)), whole(DisplayTextEngine.swiftRounded(at.y)))
                scene.space.point(corner)
            }
            if (pointInPolygon(hit.point.x, hit.point.z, outline)) return Outlined(building, outline)
            val (cx, cz) = middle(outline)
            val dx = cx - hit.point.x
            val dz = cz - hit.point.z
            val squared = dx * dx + dz * dz
            if (squared <= 64f && squared < nearest) {
                fallback = Outlined(building, outline)
                nearest = squared
            }
        }
        return fallback
    }

    private fun inspectFootprint(found: Outlined, scene: Scene, landmark: NearLandmark?, language: DisplayLanguage): Card? {
        val (cx, cz) = middle(found.outline)
        val storeys = found.building.drawnStoreys
        return inspectRealBuilding(
            footprint = found.outline,
            ground = scene.ground.height(cx, cz),
            heightMetres = estimateHeight(storeys),
            storeys = found.building.storeys.takeIf { it > 0 },
            category = footprintCategory(found.building.use, storeys),
            landmarkName = landmark?.name?.name(language),
            id = "footprint-${wholeOf(cx)}-${wholeOf(cz)}",
            language = language,
        )
    }

    /** A named landmark with no footprint under the tap: a square as large as it is. */
    private fun inspectLandmark(landmark: NearLandmark, frame: WorldFrame, scene: Scene, language: DisplayLanguage): Card? {
        val (worldX, worldY) = frame.worldPosition(landmark.coordinate.latitude, landmark.coordinate.longitude)
        val corner = WorldCoordinate(whole(DisplayTextEngine.swiftRounded(worldX)), whole(DisplayTextEngine.swiftRounded(worldY)))
        val at = scene.space.point(corner)
        val side = if (landmark.area > 0.0) least(64f, most(18f, StrictMath.sqrt(landmark.area).toFloat())) else 24f
        return inspectRealBuilding(
            footprint = rectangleFootprint(at.x, at.z, side, side),
            ground = scene.ground.height(at.x, at.z),
            heightMetres = landmark.kind.heightMetres,
            storeys = null,
            category = Category.LANDMARK,
            landmarkName = landmark.name.name(language),
            id = "landmark-${wholeOf(at.x)}-${wholeOf(at.z)}",
            language = language,
        )
    }

    // endregion

    // region The pins over the player's bus stops (`Map3DBusStopProjection`)

    data class StopAnchor(
        val id: String,
        val routeID: Long,
        val stopPoint: CatalogPlanPoint,
        val label: String,
        val lineID: GameWorldEngine.LineID?,
        val position: Point,
    )

    /** A pin on the screen; [named] shows its stop's name beside it. */
    data class PlacedStop(val anchor: StopAnchor, val x: Float, val y: Float, val named: Boolean) {
        val id: String get() = anchor.id
    }

    const val LIFT_METRES: Float = 8f
    const val MAX_DISTANCE_METRES: Float = 2_400f
    const val NAMED_WITHIN_METRES: Float = 650f
    const val MAX_VISIBLE: Int = 18
    const val MIN_SEPARATION_POINTS: Float = 22f

    /** A pin over every stop of the player's bus routes. */
    fun stopAnchors(
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        busRoads: BusRoads? = null,
        realBuses: RealBuses? = null,
        language: DisplayLanguage,
    ): List<StopAnchor> {
        val isReal = frame(world) != null
        return routes(world).flatMap { route ->
            val line = route.station?.let { id -> world.lines.firstOrNull { StationID(id) in it.stops }?.id }
            val fallback = routeName(route.id, route.station == null, language)
            stopPoints(route, world, busRoads).mapIndexed { index, stop ->
                val at = flat(space, stop)
                StopAnchor(
                    id = "bus-${route.id}-$index",
                    routeID = route.id,
                    stopPoint = stop,
                    label = (if (isReal) realBuses?.nearestStopName(stop, 80.0) else null) ?: "$fallback #${index + 1}",
                    lineID = line,
                    position = Point(at.x, ground.height(at.x, at.z) + LIFT_METRES, at.z),
                )
            }
        }
    }

    /** The pins [camera] shows, the nearest first, none within [MIN_SEPARATION_POINTS] of a nearer one. */
    fun layoutStops(
        anchors: List<StopAnchor>,
        camera: Camera,
        clearTop: Float = 76f,
        clearBottom: Float = 76f,
        clearLeading: Float = 16f,
        clearTrailing: Float = 16f,
        maxDistance: Float = MAX_DISTANCE_METRES,
        namedWithin: Float = NAMED_WITHIN_METRES,
        limit: Int = MAX_VISIBLE,
    ): List<PlacedStop> {
        if (anchors.isEmpty() || !(camera.viewport.width > 0f && camera.viewport.height > 0f)) return emptyList()
        val matrix = camera.viewProjection
        val eye = camera.eye
        val maxX = camera.viewport.width - clearTrailing
        val maxY = camera.viewport.height - clearBottom
        val candidates = anchors.mapNotNull { anchor ->
            val distance = (anchor.position - eye).length
            if (!(distance <= maxDistance)) return@mapNotNull null
            val at = camera.screenPoint(anchor.position, matrix) ?: return@mapNotNull null
            if (!(at.x >= clearLeading && at.x <= maxX && at.y >= clearTop && at.y <= maxY)) return@mapNotNull null
            distance to PlacedStop(anchor, rounded(at.x), rounded(at.y), distance < namedWithin)
        }.sortedBy { it.first }
        val placed = ArrayList<PlacedStop>()
        for ((_, pin) in candidates) {
            if (placed.size >= limit) break
            val overlaps = placed.any { other ->
                val dx = other.x - pin.x
                val dy = other.y - pin.y
                dx * dx + dy * dy < MIN_SEPARATION_POINTS * MIN_SEPARATION_POINTS
            }
            if (!overlaps) placed.add(pin)
        }
        return placed
    }

    // endregion
}
