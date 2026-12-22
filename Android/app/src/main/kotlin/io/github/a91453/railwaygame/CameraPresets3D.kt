package io.github.a91453.railwaygame

import androidx.annotation.StringRes
import java.util.Locale
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.atanh
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToLong
import kotlin.math.sin
import kotlin.math.sinh

// Decision 1838: what the 3D map's camera presets are called and where
// they look, by the live world's map. [CameraPreset3D]'s names stay (the launch
// arguments and the previews use them): TAIPEI is each map's first place (its
// core station) and TAIPEI_101 its second (a landmark or area). Pure Kotlin.

/** The maps with camera places of their own; every other world is [GENERIC]. */
enum class CameraMapRegion {
    TAIWAN,
    HONG_KONG,
    KANSAI,
    KYUSHU,
    ROVANIEMI,
    GENERIC,
    ;

    companion object {
        /** GameCore's region ids and short names, as its `NewWorldRegion.named` reads them; `null` or any other is [GENERIC]. */
        fun of(regionId: String?): CameraMapRegion = when (regionId?.lowercase(Locale.ROOT)) {
            "taiwan", "tw" -> TAIWAN
            "hongkong", "hk", "hong-kong" -> HONG_KONG
            "kansai", "jp-kansai", "osaka" -> KANSAI
            "kyushu", "jp-kyushu", "fukuoka" -> KYUSHU
            "rovaniemi", "fi-rovaniemi", "finland" -> ROVANIEMI
            else -> GENERIC
        }
    }
}

/** One camera preset as the pill (its [title]) and the camera panel (with [description]) show it. */
data class CameraPresetLabel(
    val preset: CameraPreset3D,
    @param:StringRes val title: Int,
    @param:StringRes val description: Int,
)

/** Where the orbit camera looks, in scene metres, and the point the drawn corridor is asked for round. */
data class CameraShot3D(
    val targetX: Double,
    val targetY: Double,
    val targetZ: Double,
    val yawDeg: Double,
    val pitchDeg: Double,
    val distance: Double,
    val corridorX: Float = targetX.toFloat(),
    val corridorZ: Float = targetZ.toFloat(),
)

/** A real place a preset looks at: degrees, and the camera's framing of it ([lift]: metres over the ground there). */
data class CameraPlace(
    val latitude: Double,
    val longitude: Double,
    val lift: Double,
    val yawDeg: Double,
    val pitchDeg: Double,
    val distance: Double,
)

/**
 * Longitude/latitude to scene metres, exactly as GameCoreC lays a world out:
 * `WorldFrame.planPoint` (a world metre is a Web Mercator metre at the
 * anchor's latitude, x east and z south) from `Scene3DBuilder.sceneOrigin`
 * (station 0, else the middle of the map, which is the anchor).
 */
class SceneGeoFrame private constructor(
    private val metresPerRadian: Double,
    private val originLongitude: Double,
    private val originMercator: Double,
) {
    fun sceneX(longitude: Double): Double = (radians(longitude) - originLongitude) * metresPerRadian

    fun sceneZ(latitude: Double): Double = (originMercator - mercator(latitude)) * metresPerRadian

    /** The longitude at scene [x], degrees: [sceneX] turned back (decision 1842). */
    fun longitude(x: Double): Double = (originLongitude + x / metresPerRadian) * 180 / PI

    /** The latitude at scene [z], degrees: [sceneZ] turned back (decision 1842). */
    fun latitude(z: Double): Double = atan(sinh(originMercator - z / metresPerRadian)) * 180 / PI

    /** The scene origin's latitude and longitude, to about a metre: another world, or station 0 gone or built, changes it. */
    val originKey: Pair<Long, Long>
        get() = Pair(
            (atan(sinh(originMercator)) * 180 / PI * 100_000).roundToLong(),
            (originLongitude * 180 / PI * 100_000).roundToLong(),
        )

    companion object {
        /** `RealWorldFrame`'s and `WorldFrame`'s Earth radius, metres. */
        private const val EARTH_RADIUS = 6_378_137.0

        private fun radians(degrees: Double): Double = degrees * PI / 180

        private fun mercator(latitude: Double): Double = atanh(sin(radians(latitude.coerceIn(-85.0, 85.0))))

        /** `null` without a region, or for a map with no place on the Earth (anchor 0, 0). */
        fun of(region: WorldRegionInfo?, stations: List<StationPlace>): SceneGeoFrame? {
            if (region == null || (region.anchorLatitudeE7 == 0L && region.anchorLongitudeE7 == 0L)) return null
            val anchorLatitude = region.anchorLatitudeE7 / 1e7
            val metresPerRadian = EARTH_RADIUS * cos(radians(anchorLatitude))
            if (!(metresPerRadian > 0.0)) return null
            // Station 0 is the origin itself; any other station gives it back from its own scene point.
            val first = stations.filter(::isPlaced).minByOrNull { it.index }
                ?: return SceneGeoFrame(metresPerRadian, radians(region.anchorLongitudeE7 / 1e7), mercator(anchorLatitude))
            return SceneGeoFrame(
                metresPerRadian,
                radians(first.longitude) - first.sceneX / metresPerRadian,
                mercator(first.latitude) + first.sceneZ / metresPerRadian,
            )
        }

        private fun isPlaced(station: StationPlace): Boolean =
            station.longitude.isFinite() && station.latitude.isFinite() &&
                station.sceneX.isFinite() && station.sceneZ.isFinite()
    }
}

object CameraPresets3D {
    /** GameCoreC's ground height where the ground is not mapped (`Scene3DBuilder.groundHeightMetres`). */
    private const val DEFAULT_GROUND = 6.0

    /** How near a station must stand for its ground height to be taken for a place's. */
    private const val GROUND_STATION_RADIUS = 3_000.0

    /** The camera's framing of a core station: Taipei Main Station's own. */
    private const val STATION_LIFT = 18.0
    private const val STATION_YAW = -32.0
    private const val STATION_PITCH = 27.0
    private const val STATION_DISTANCE = 580.0

    // Taiwan's three, as they were before decision 1838, to the number: the
    // bundled Taipei landmarks are laid out in the scene of that world.
    private val TAIWAN_SHOTS = mapOf(
        CameraPreset3D.OVERVIEW to CameraShot3D(480.0, 18.0, 180.0, -22.0, 64.0, 2200.0, 0f, 0f),
        CameraPreset3D.TAIPEI to CameraShot3D(195.0, 24.0, 125.0, -32.0, 27.0, 580.0, 0f, 0f),
        CameraPreset3D.TAIPEI_101 to CameraShot3D(5075.0, 145.0, 1640.0, -46.0, 25.0, 860.0, 2500f, 1000f),
    )

    private fun station(latitude: Double, longitude: Double) =
        CameraPlace(latitude, longitude, STATION_LIFT, STATION_YAW, STATION_PITCH, STATION_DISTANCE)

    /** Each map's core station and its landmark; every point is one the game already has (sources in decision 1838). */
    private val PLACES: Map<CameraMapRegion, Pair<CameraPlace, CameraPlace>> = mapOf(
        // `MapPacks/hongkong/hkmtr.json`, the Airport Express's Hong Kong; `Map3DHongKongLandmark.tsimShaTsuiClockTower`.
        CameraMapRegion.HONG_KONG to Pair(
            station(22.285016, 114.158366),
            CameraPlace(22.2935845, 114.1695373, 24.0, -46.0, 25.0, 700.0),
        ),
        // `jp-station-osaka`; `kansai-osaka-castle-keep`.
        CameraMapRegion.KANSAI to Pair(
            station(34.7024960, 135.4953782),
            CameraPlace(34.6873729, 135.5258584, 34.0, -46.0, 25.0, 640.0),
        ),
        // `hakata-station`; `kumamoto-castle-keep`.
        CameraMapRegion.KYUSHU to Pair(
            station(33.5895973, 130.4203736),
            CameraPlace(32.8061532, 130.7058624, 30.0, -46.0, 25.0, 640.0),
        ),
        // `OverseasMap.rovaniemi.arrival`; `rovaniemi-candle-bridge`.
        CameraMapRegion.ROVANIEMI to Pair(
            station(66.498045, 25.705274),
            CameraPlace(66.5029052, 25.7422479, 24.0, -46.0, 25.0, 760.0),
        ),
    )

    /** The map's core station ([CameraPreset3D.TAIPEI]) and landmark ([CameraPreset3D.TAIPEI_101]); `null` for Taiwan and [CameraMapRegion.GENERIC]. */
    fun placesOf(region: CameraMapRegion): Pair<CameraPlace, CameraPlace>? = PLACES[region]

    /** The four presets of the map [regionId] names, in the order the pill and the camera panel show them. */
    fun labels(regionId: String?): List<CameraPresetLabel> {
        val region = CameraMapRegion.of(regionId)
        val overview = if (region == CameraMapRegion.TAIWAN) R.string.camera_desc_overview else R.string.camera_desc_overview_region
        val (first, second) = when (region) {
            CameraMapRegion.TAIWAN -> Pair(
                R.string.preset_taipei to R.string.camera_desc_taipei,
                R.string.preset_101 to R.string.camera_desc_101,
            )
            CameraMapRegion.HONG_KONG -> Pair(
                R.string.preset_hong_kong_station to R.string.camera_desc_hong_kong_station,
                R.string.preset_tsim_sha_tsui to R.string.camera_desc_tsim_sha_tsui,
            )
            CameraMapRegion.KANSAI -> Pair(
                R.string.preset_osaka_station to R.string.camera_desc_osaka_station,
                R.string.preset_osaka_castle to R.string.camera_desc_osaka_castle,
            )
            CameraMapRegion.KYUSHU -> Pair(
                R.string.preset_hakata_station to R.string.camera_desc_hakata_station,
                R.string.preset_kumamoto_castle to R.string.camera_desc_kumamoto_castle,
            )
            CameraMapRegion.ROVANIEMI -> Pair(
                R.string.preset_rovaniemi_station to R.string.camera_desc_rovaniemi_station,
                R.string.preset_candle_bridge to R.string.camera_desc_candle_bridge,
            )
            CameraMapRegion.GENERIC -> Pair(
                R.string.preset_first_station to R.string.camera_desc_first_station,
                R.string.preset_map_centre to R.string.camera_desc_map_centre,
            )
        }
        return listOf(
            CameraPresetLabel(CameraPreset3D.OVERVIEW, R.string.preset_overview, overview),
            CameraPresetLabel(CameraPreset3D.TAIPEI, first.first, first.second),
            CameraPresetLabel(CameraPreset3D.TAIPEI_101, second.first, second.second),
            CameraPresetLabel(CameraPreset3D.LIVE_TRAIN, R.string.preset_train, R.string.camera_desc_train),
        )
    }

    /** The camera panel's line under its title. */
    @StringRes
    fun panelSubtitle(regionId: String?): Int =
        if (CameraMapRegion.of(regionId) == CameraMapRegion.TAIWAN) R.string.panel_camera_subtitle
        else R.string.panel_camera_subtitle_region

    /**
     * Where [preset] looks in the live world; `null` for [CameraPreset3D.LIVE_TRAIN],
     * which goes with its train. Always finite: a map of no known region, or
     * one with no place on the Earth, looks at its first station and the
     * middle of the map.
     */
    fun shot(preset: CameraPreset3D, region: WorldRegionInfo?, stations: List<StationPlace>): CameraShot3D? {
        if (preset == CameraPreset3D.LIVE_TRAIN) return null
        val map = CameraMapRegion.of(region?.regionId)
        if (map == CameraMapRegion.TAIWAN) return TAIWAN_SHOTS.getValue(preset)
        val frame = SceneGeoFrame.of(region, stations)
        val places = PLACES[map]
        if (places == null || frame == null) return genericShot(preset, region, frame, stations)
        val place = if (preset == CameraPreset3D.TAIPEI_101) places.second else places.first
        val x = frame.sceneX(place.longitude)
        val z = frame.sceneZ(place.latitude)
        return if (preset == CameraPreset3D.OVERVIEW) overview(x, z, stations) else shotAt(x, z, stations, place)
    }

    /**
     * Changes when the scene's metres are another map's or are counted from
     * another origin, so a preset's shot must be taken again. Constant in
     * Taiwan, whose shots are fixed.
     */
    fun sceneKey(region: WorldRegionInfo?, stations: List<StationPlace>): Any {
        val map = CameraMapRegion.of(region?.regionId)
        return if (map == CameraMapRegion.TAIWAN) map else Pair(map, SceneGeoFrame.of(region, stations)?.originKey)
    }

    private fun genericShot(
        preset: CameraPreset3D,
        region: WorldRegionInfo?,
        frame: SceneGeoFrame?,
        stations: List<StationPlace>,
    ): CameraShot3D {
        val placed = stations.filter { it.sceneX.isFinite() && it.sceneZ.isFinite() }
        val (centreX, centreZ) = when {
            // The anchor is the middle of the map.
            frame != null && region != null ->
                Pair(frame.sceneX(region.anchorLongitudeE7 / 1e7), frame.sceneZ(region.anchorLatitudeE7 / 1e7))
            placed.isNotEmpty() -> Pair(
                (placed.minOf { it.sceneX }.toDouble() + placed.maxOf { it.sceneX }) / 2,
                (placed.minOf { it.sceneZ }.toDouble() + placed.maxOf { it.sceneZ }) / 2,
            )
            // No station: the scene is counted from the middle of the map.
            else -> Pair(0.0, 0.0)
        }
        val first = placed.filter { !it.isDepot }.minByOrNull { it.index }
        val startX = first?.sceneX?.toDouble() ?: centreX
        val startZ = first?.sceneZ?.toDouble() ?: centreZ
        val framing = station(0.0, 0.0)
        return when (preset) {
            CameraPreset3D.OVERVIEW -> overview(startX, startZ, stations)
            CameraPreset3D.TAIPEI_101 -> shotAt(centreX, centreZ, stations, framing.copy(yawDeg = -46.0, distance = 860.0))
            else -> shotAt(startX, startZ, stations, framing)
        }
    }

    /** Taiwan's overview framing over ([x], [z]). */
    private fun overview(x: Double, z: Double, stations: List<StationPlace>): CameraShot3D =
        CameraShot3D(x, groundNear(x, z, stations) + 12.0, z, -22.0, 64.0, 2200.0)

    private fun shotAt(x: Double, z: Double, stations: List<StationPlace>, place: CameraPlace): CameraShot3D =
        CameraShot3D(x, groundNear(x, z, stations) + place.lift, z, place.yawDeg, place.pitchDeg, place.distance)

    /** The ground under the station nearest ([x], [z]) within [GROUND_STATION_RADIUS] ([StationPlace.sceneY]), else [DEFAULT_GROUND]. */
    private fun groundNear(x: Double, z: Double, stations: List<StationPlace>): Double {
        var best = GROUND_STATION_RADIUS
        var ground = DEFAULT_GROUND
        for (station in stations) {
            if (!station.sceneX.isFinite() || !station.sceneY.isFinite() || !station.sceneZ.isFinite()) continue
            val away = hypot(station.sceneX - x, station.sceneZ - z)
            if (away < best) {
                best = away
                ground = station.sceneY.toDouble()
            }
        }
        return ground
    }
}

/**
 * Which part of the world the 3D map last asked [GameSession] to draw round.
 * [GameSession] goes back to the scene's origin by itself when another world
 * takes the screen, so a corridor nobody asked for means the camera's own must
 * be asked for again.
 */
internal class CorridorRequest3D {
    private var centerX = 0f
    private var centerZ = 0f
    private var waiting = false

    /** Whether ([x], [z]) is far enough from the last request to ask again; it is then the last request. */
    fun shouldRequest(x: Float, z: Float): Boolean {
        val dx = x - centerX
        val dz = z - centerZ
        if (dx * dx + dz * dz <= SPACING * SPACING) return false
        centerX = x
        centerZ = z
        waiting = true
        return true
    }

    /** A corridor drawn round ([x], [z]) came; `true` when it was not the one asked for, and none is still to come. */
    fun arrived(x: Float, z: Float): Boolean {
        if (x == centerX && z == centerZ) {
            waiting = false
            return false
        }
        if (waiting) return false
        centerX = x
        centerZ = z
        return true
    }

    private companion object {
        const val SPACING = 2500f
    }
}
