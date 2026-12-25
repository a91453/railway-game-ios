package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.EventVenueKind.ARENA
import io.github.a91453.railwaygame.EventVenueKind.EXHIBITION_HALL
import io.github.a91453.railwaygame.EventVenueKind.STADIUM
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.truncate

/*
 * Decision 2126: the Android copy of iOS's `EventVenueCatalog.swift`
 * (decisions 768 and 1975): the real venues concerts, matches and
 * exhibitions are held at, in Taiwan, Hong Kong and Kansai. The places come
 * from OpenStreetMap (ODbL 1.0), through `tools/event-venues/event_venues.json`;
 * the seats are the venues' usual capacities, rounded.
 *
 * Also here, for this catalogue, `FestivalCatalog.kt` and
 * `RealLineDemoSpec.kt`: how a world lies over the Earth (iOS `GeoAnchor`,
 * `WorldBounds` and `RealWorldFrame`), as far as they need it.
 *
 * Data and pure functions only: which events are held, and when, is
 * GameCore's. `CatalogsAndRealLineDemoSpecTest` holds it all to the Swift.
 */

// MARK: - How a world lies over the Earth

/** A place on the Earth in ten-millionths of a degree (iOS `GeoAnchor`): made by [of] or [ofDegrees]. */
internal data class CatalogGeoAnchor(val latitude: Long, val longitude: Long) {
    init {
        require(isValid(latitude, longitude)) { "Not a place on the Earth: $latitude, $longitude" }
    }

    /** Degrees, north positive. */
    val latitudeDegrees: Double get() = latitude / UNITS_PER_DEGREE

    /** Degrees, east positive. */
    val longitudeDegrees: Double get() = longitude / UNITS_PER_DEGREE

    companion object {
        const val UNITS_PER_DEGREE = 10_000_000.0

        /** 90°: a pole. */
        const val MAXIMUM_LATITUDE = 900_000_000L

        /** 180°, itself out of range: 180° east is 180° west. */
        const val LONGITUDE_LIMIT = 1_800_000_000L

        private fun isValid(latitude: Long, longitude: Long): Boolean =
            latitude in -MAXIMUM_LATITUDE..MAXIMUM_LATITUDE && longitude in -LONGITUDE_LIMIT until LONGITUDE_LIMIT

        /** The anchor, or `null` when either number is out of range. */
        fun of(latitude: Long, longitude: Long): CatalogGeoAnchor? =
            if (isValid(latitude, longitude)) CatalogGeoAnchor(latitude, longitude) else null

        /**
         * The anchor nearest these degrees, the longitude brought into −180°
         * up to 180°; `null` beyond ±90° or for a value that is not a number.
         */
        fun ofDegrees(latitude: Double, longitude: Double): CatalogGeoAnchor? {
            if (!latitude.isFinite() || !longitude.isFinite() || abs(latitude) > 90) return null
            val turn = 360 * UNITS_PER_DEGREE
            var east = roundedHalfAway(longitude * UNITS_PER_DEGREE).rem(turn)
            if (east >= turn / 2) east -= turn
            if (east < -turn / 2) east += turn
            return of(roundedHalfAway(latitude * UNITS_PER_DEGREE).toLong(), east.toLong())
        }
    }
}

/** A world's extent in world units, 64 to a metre (iOS `WorldBounds`): each side 1 to [MAXIMUM_SIDE]. */
internal data class CatalogWorldBounds(val width: Long, val height: Long) {
    init {
        require(width in 1..MAXIMUM_SIDE && height in 1..MAXIMUM_SIDE) { "Not a world's size: $width by $height" }
    }

    /** Whether the world point ([x], [y]) lies in the world. */
    fun contains(x: Double, y: Double): Boolean = x >= 0 && y >= 0 && x < width.toDouble() && y < height.toDouble()

    companion object {
        /** 2^25 units, 524,288 m. */
        const val MAXIMUM_SIDE = 1L shl 25

        /** A new game's world: 2^20 units, 16,384 m, a side. */
        val STANDARD = CatalogWorldBounds(1L shl 20, 1L shl 20)
    }
}

/** A whole point of the plan, in world units (iOS `PlanPoint`). */
internal data class CatalogPlanPoint(val x: Long, val y: Long)

/** A point of the plan, in world units (iOS `WorldVector`). */
internal data class CatalogWorldVector(val x: Double, val y: Double) {
    /** The nearest whole point, halves away from zero as Swift rounds. */
    val plan: CatalogPlanPoint get() = CatalogPlanPoint(roundedHalfAway(x).toLong(), roundedHalfAway(y).toLong())
}

/**
 * How a real-world game's world lies over the Earth (iOS `RealWorldFrame`):
 * the middle of [bounds] at [anchor], x east and y south, Web Mercator at a
 * metre of the world to a metre at the anchor's latitude.
 */
internal data class CatalogWorldFrame(val anchor: CatalogGeoAnchor, val bounds: CatalogWorldBounds) {
    val middleX: Double get() = bounds.width.toDouble() / 2
    val middleY: Double get() = bounds.height.toDouble() / 2

    /** The world point at [latitude]° north, [longitude]° east. */
    fun worldPosition(latitude: Double, longitude: Double): CatalogWorldVector {
        val anchorLatitude = anchor.latitudeDegrees
        val pointsPerMetre = WORLD_POINTS / (2 * PI * EARTH_RADIUS * cos(anchorLatitude * PI / 180))
        val east = (mercatorX(longitude) - mercatorX(anchor.longitudeDegrees)) / pointsPerMetre
        val south = (mercatorY(latitude) - mercatorY(anchorLatitude)) / pointsPerMetre
        return CatalogWorldVector(middleX + east * UNITS_PER_METRE, middleY + south * UNITS_PER_METRE)
    }

    companion object {
        /** World units in a metre (iOS `WorldCoordinate.unitsPerMetre`). */
        const val UNITS_PER_METRE = 64.0

        /** Web Mercator map points a side, 2^28. */
        const val WORLD_POINTS = 268_435_456.0

        /** The Earth's equatorial radius in metres (WGS-84). */
        const val EARTH_RADIUS = 6_378_137.0

        fun mercatorX(longitude: Double): Double = (longitude + 180) / 360 * WORLD_POINTS

        fun mercatorY(latitude: Double): Double {
            val sine = sin(latitude * PI / 180)
            return (0.5 - ln((1 + sine) / (1 - sine)) / (4 * PI)) * WORLD_POINTS
        }
    }
}

/** Swift's `rounded()`: to the nearest whole number, halves away from zero (Kotlin's `round` takes them to even). */
internal fun roundedHalfAway(value: Double): Double {
    val whole = truncate(value)
    return when {
        abs(value - whole) < 0.5 -> whole
        value < 0 -> whole - 1
        else -> whole + 1
    }
}

// MARK: - The venues

/** What a venue holds (iOS `EventVenueKind`). */
internal enum class EventVenueKind(val rawValue: String) {
    /** An open or domed stadium or ballpark: matches and the largest concerts. */
    STADIUM("stadium"),

    /** An indoor arena or a concert hall: concerts and indoor matches. */
    ARENA("arena"),

    /** An exhibition hall: exhibitions. */
    EXHIBITION_HALL("exhibitionHall"),
}

/** A real venue on the map (iOS `EventVenue`). */
internal data class EventVenue(
    /** Its key in [EventVenueCatalog], which names it. */
    val id: String,
    val kind: EventVenueKind,
    val point: CatalogPlanPoint,
    /** The people it holds, which weighs how often its events come. */
    val seats: Long,
)

internal object EventVenueCatalog {
    /** One venue: its key, names, kind, seats and degrees. */
    data class Venue(
        val id: String,
        val name: String,
        val englishName: String,
        val kind: EventVenueKind,
        val seats: Long,
        val latitude: Double,
        val longitude: Double,
        /** Its Japanese where iOS's translation table has one; iOS shows the English name otherwise. */
        val japaneseName: String = englishName,
    ) {
        /** Its name in [language]. */
        fun title(language: AdvisorLanguage): String = language.pick(englishName, name, japaneseName)
    }

    val venues: List<Venue> = listOf(
        Venue("tw01", "臺北大巨蛋", "Taipei Dome", STADIUM, 40_000, 25.042388, 121.559582, "台北ドーム"),
        Venue("tw02", "臺北小巨蛋", "Taipei Arena", ARENA, 15_000, 25.050717, 121.550127, "台北アリーナ"),
        Venue("tw03", "臺北田徑場", "Taipei Municipal Stadium", STADIUM, 20_000, 25.049596, 121.551736, "台北陸上競技場"),
        Venue("tw04", "天母棒球場", "Tianmu Baseball Stadium", STADIUM, 10_000, 25.113699, 121.533047, "天母野球場"),
        Venue("tw05", "臺北和平籃球館", "Taipei Heping Basketball Gymnasium", ARENA, 7_000, 25.021591, 121.545517, "台北和平バスケットボール体育館"),
        Venue("tw06", "臺北流行音樂中心", "Taipei Music Center", ARENA, 5_000, 25.052381, 121.599535, "台北流行音楽センター"),
        Venue("tw07", "新莊棒球場", "Xinzhuang Baseball Stadium", STADIUM, 12_000, 25.041085, 121.447772, "新荘野球場"),
        Venue("tw08", "新莊體育館", "Xinzhuang Gymnasium", ARENA, 6_500, 25.040767, 121.451667, "新荘体育館"),
        Venue("tw09", "林口體育館", "Linkou Arena", ARENA, 15_000, 25.034582, 121.383495, "林口アリーナ"),
        Venue("tw10", "桃園國際棒球場", "Taoyuan International Baseball Stadium", STADIUM, 20_000, 25.000947, 121.200405, "桃園国際野球場"),
        Venue("tw11", "桃園巨蛋", "Taoyuan Arena", ARENA, 15_000, 24.995174, 121.323055, "桃園アリーナ"),
        Venue("tw12", "新竹市立棒球場", "Hsinchu Baseball Stadium", STADIUM, 10_000, 24.806758, 120.960844, "新竹市立野球場"),
        Venue("tw13", "臺中洲際棒球場", "Taichung Intercontinental Baseball Stadium", STADIUM, 20_000, 24.199348, 120.685009, "台中洲際野球場"),
        Venue("tw15", "斗六棒球場", "Douliu Baseball Stadium", STADIUM, 15_000, 23.717517, 120.536453, "斗六野球場"),
        Venue("tw16", "臺南市立棒球場", "Tainan Municipal Baseball Stadium", STADIUM, 11_000, 22.980392, 120.206224, "台南市立野球場"),
        Venue("tw17", "澄清湖棒球場", "Chengcing Lake Baseball Stadium", STADIUM, 20_000, 22.654474, 120.35891, "澄清湖野球場"),
        Venue("tw18", "國家體育場", "National Stadium", STADIUM, 55_000, 22.702825, 120.294969, "国家体育場"),
        Venue("tw19", "高雄巨蛋", "Kaohsiung Arena", ARENA, 15_000, 22.66866, 120.301905, "高雄アリーナ"),
        Venue("tw20", "高雄流行音樂中心", "Kaohsiung Music Center", ARENA, 6_000, 22.617934, 120.289793, "高雄流行音楽センター"),
        Venue("tw21", "南港展覽館", "Taipei Nangang Exhibition Center", EXHIBITION_HALL, 30_000, 25.056543, 121.618176, "南港展覧館"),
        Venue("tw22", "臺北世貿中心展覽一館", "Taipei World Trade Center Exhibition Hall 1", EXHIBITION_HALL, 20_000, 25.034034, 121.562211, "台北世界貿易センター展示ホール1"),
        Venue("tw23", "高雄展覽館", "Kaohsiung Exhibition Center", EXHIBITION_HALL, 20_000, 22.607826, 120.298463, "高雄展覧館"),
        Venue("hk01", "啟德主場館", "Kai Tak Stadium", STADIUM, 50_000, 22.322213, 114.197356, "啓徳スタジアム"),
        Venue("hk02", "啟德體藝館", "Kai Tak Arena", ARENA, 10_000, 22.325818, 114.196869, "啓徳アリーナ"),
        Venue("hk03", "香港體育館", "Hong Kong Coliseum", ARENA, 12_500, 22.301283, 114.181958, "香港コロシアム"),
        Venue("hk04", "香港大球場", "Hong Kong Stadium", STADIUM, 40_000, 22.27318, 114.188947, "香港スタジアム"),
        Venue("hk05", "伊利沙伯體育館", "Queen Elizabeth Stadium", ARENA, 3_500, 22.275155, 114.178899, "クイーン・エリザベス・スタジアム"),
        Venue("hk06", "香港會議展覽中心", "Hong Kong Convention and Exhibition Centre", EXHIBITION_HALL, 20_000, 22.282636, 114.172466, "香港会議展覧中心"),
        Venue("hk07", "亞洲國際博覽館", "AsiaWorld-Expo", EXHIBITION_HALL, 14_000, 22.321438, 113.943248, "アジアワールド・エキスポ"),
        // Decision 1975: Kansai's.
        Venue("jp01", "京瓷巨蛋大阪", "Kyocera Dome Osaka", STADIUM, 55_000, 34.669302, 135.476093, "京セラドーム大阪"),
        Venue("jp02", "阪神甲子園球場", "Hanshin Koshien Stadium", STADIUM, 47_000, 34.721376, 135.361641, "阪神甲子園球場"),
    )

    /** The venue of key [id], or `null`. */
    fun venue(id: String): Venue? = venues.firstOrNull { it.id == id }

    /** The venues that lie inside [frame]'s world. */
    fun venues(frame: CatalogWorldFrame): List<EventVenue> = venues.mapNotNull { venue ->
        val position = frame.worldPosition(venue.latitude, venue.longitude)
        if (frame.bounds.contains(position.x, position.y)) EventVenue(venue.id, venue.kind, position.plan, venue.seats) else null
    }
}
