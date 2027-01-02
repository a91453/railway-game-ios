package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RailDiscoveryEngine.Region

/*
 * Decision 2584: "View now" on the seasonal specials' cards (iOS
 * `SeasonalTourismVisit.swift`): follow the special's train if one is
 * running, otherwise fly to the first of its stations on the map; where a
 * special cannot be seen the card says why. Pure Kotlin.
 */

/** Where a special can be seen on the real maps: its map, and its stations' places in running order. */
internal data class SeasonalTourismRoute(val map: Region, val places: List<Place>) {
    data class Place(val latitude: Double, val longitude: Double)

    companion object {
        /** The route of each special on a map of the game. A special not here has stations no map has yet. */
        val ROUTES: Map<String, SeasonalTourismRoute> = mapOf(
            "tw-pingxi-lantern-extras" to SeasonalTourismRoute(
                Region.TAIWAN,
                listOf(
                    Place(25.108976, 121.80655),
                    Place(25.041055, 121.7752),
                    Place(25.025673, 121.740198),
                    Place(25.023976, 121.723901),
                ),
            ),
            "tw-shanlan-rice-waves" to SeasonalTourismRoute(
                Region.TAIWAN,
                listOf(
                    Place(23.992667, 121.600862),
                    Place(23.666401, 121.42098),
                    Place(23.497744, 121.376599),
                    Place(23.331557, 121.311564),
                    Place(23.126317, 121.219434),
                ),
            ),
            "tw-midsummer-formosa-steam" to SeasonalTourismRoute(
                Region.TAIWAN,
                listOf(
                    Place(23.331557, 121.311564),
                    Place(23.126317, 121.219434),
                    Place(23.045617, 121.164506),
                    Place(22.793468, 121.122361),
                ),
            ),
            "tw-blue-train-south-link" to SeasonalTourismRoute(
                Region.TAIWAN,
                listOf(
                    Place(22.368247, 120.595286),
                    Place(22.365479, 120.900655),
                    Place(22.531328, 120.9675),
                    Place(22.618985, 121.004662),
                    Place(22.793468, 121.122361),
                ),
            ),
            "jp-aso-boy-highlands" to SeasonalTourismRoute(
                Region.KYUSHU,
                listOf(
                    Place(32.789872, 130.688538),
                    Place(32.877413, 130.865937),
                    Place(32.937391, 131.080056),
                ),
            ),
            "hk-mid-autumn-overnight" to SeasonalTourismRoute(
                Region.HONG_KONG,
                listOf(
                    Place(22.29718, 114.172169),
                    Place(22.27932, 114.165338),
                    Place(22.280087, 114.184014),
                    Place(22.282231, 114.191849),
                ),
            ),
            "fi-christmas-night-train" to SeasonalTourismRoute(
                Region.ROVANIEMI,
                listOf(
                    Place(66.498014, 25.705335),
                    Place(66.617959, 26.687584),
                    Place(66.724271, 27.40377),
                ),
            ),
        )

        /** The trains that also run on other lines: the special's only where the line calls at two of its stations. */
        val SHARED_TRAIN_KEYS: Set<String> = setOf("dieselRailcar", "mtrUrbanLine")
    }
}

/** Whether a special can be seen now. */
enum class SeasonalTourismVisit(val rawValue: String) {
    /** There is a train or a station to go to. */
    READY("ready"),

    /** No map of the game has it yet. */
    NOT_OPEN("notOpen"),

    /** It is on another map than the one being played. */
    OTHER_MAP("otherMap"),

    /** It is on this map, but past the part that is open. */
    OUTSIDE_MAP("outsideMap"),
    ;

    /** Why the button is off; `null` when it is on. */
    val note: SeasonalTourismText?
        get() = when (this) {
            READY -> null
            NOT_OPEN -> SeasonalTourismText("This route is not open yet", "這條路線還沒有開放", "この路線はまだ開放されていません")
            OTHER_MAP -> SeasonalTourismText("This route is on another map", "這條路線在另一張地圖上", "この路線は別のマップにあります")
            OUTSIDE_MAP -> SeasonalTourismText("This route is outside your map for now", "這條路線在目前的地圖範圍外", "この路線は今のマップの範囲外です")
        }

    companion object {
        /** The button's title. */
        val BUTTON_TITLE = SeasonalTourismText("View now", "現在去看", "今すぐ見に行く")

        /** iOS `SeasonalTourismVisit.of(_:hasTrain:hasStation:map:hasPlace:)`. */
        internal fun of(spec: SeasonalTourismSpecialSpec, hasTrain: Boolean, hasStation: Boolean, map: Region?, hasPlace: Boolean): SeasonalTourismVisit {
            val route = SeasonalTourismRoute.ROUTES[spec.id] ?: return NOT_OPEN
            if (hasTrain || hasStation) return READY
            if (route.map != map) return OTHER_MAP
            return if (hasPlace) READY else OUTSIDE_MAP
        }
    }
}

/** A train on the track, as the live frame has it. */
data class SeasonalTourismTrain(val id: Long, val lineIndex: Int, val isDeadheading: Boolean)

/** What "View now" does. */
sealed interface SeasonalTourismDestination {
    data class Train(val id: Long) : SeasonalTourismDestination
    data class Station(val station: StationPlace) : SeasonalTourismDestination
}

/**
 * The game as "View now" reads it. Android knows a line's train set only
 * where the player dressed the line ([wornSetKeys], by line index) or where
 * the set is the line's everyday one ([SeasonalTourismRoute.SHARED_TRAIN_KEYS]);
 * for any other special it goes to the station.
 */
internal class SeasonalTourismScene(
    private val region: WorldRegionInfo?,
    private val stations: List<StationPlace>,
    private val trains: List<SeasonalTourismTrain>,
    private val wornSetKeys: Map<Int, String>,
    private val stopsByLineIndex: Map<Int, List<Int>>,
) {
    private val map: Region? = CabAnnouncerFollowCoordinator.regionOf(region?.regionId)
    private val stationsByIndex by lazy { stations.associateBy { it.index } }

    /** The train to follow: the one whose line calls at most of the special's stations, then the lowest number. */
    fun train(spec: SeasonalTourismSpecialSpec): Long? {
        if (spec.id !in SeasonalTourismRoute.ROUTES) return null
        val isShared = spec.trainKey in SeasonalTourismRoute.SHARED_TRAIN_KEYS
        val callsOfLine = HashMap<Int, Int>()
        return trains
            .filter { train ->
                if (train.isDeadheading) return@filter false
                val worn = wornSetKeys[train.lineIndex]
                val calls = callsOfLine.getOrPut(train.lineIndex) { calls(spec, train.lineIndex) }
                when {
                    isShared -> calls >= 2 && (worn == null || worn == spec.trainKey)
                    worn == null -> false
                    else -> worn == spec.trainKey ||
                        (TourTrain.BY_SET_KEY[worn] == TourTrain.FINLAND_NIGHT && TourTrain.BY_SET_KEY[spec.trainKey] == TourTrain.FINLAND_NIGHT)
                }
            }
            .minWithOrNull(compareBy<SeasonalTourismTrain> { -(callsOfLine[it.lineIndex] ?: 0) }.thenBy { it.id })
            ?.id
    }

    private fun calls(spec: SeasonalTourismSpecialSpec, lineIndex: Int): Int {
        val names = stopsByLineIndex[lineIndex].orEmpty().mapNotNull { stationsByIndex[it]?.name }
        val keys = SeasonalTourismSpecialEngine.stationKeys(names)
        return spec.stations.count { it.matches(keys) }
    }

    /** The first station of `spec` the company has. */
    fun builtStation(spec: SeasonalTourismSpecialSpec): StationPlace? {
        if (spec.id !in SeasonalTourismRoute.ROUTES) return null
        return spec.stations.firstNotNullOfOrNull { stop ->
            stations.firstOrNull { !it.isDepot && stop.matches(setOf(SeasonalTourismStationKey.stationKey(it.name))) }
        }
    }

    /** On its own map, the first place of its stations within the map, as a station to fly to. */
    fun place(spec: SeasonalTourismSpecialSpec): StationPlace? {
        val route = SeasonalTourismRoute.ROUTES[spec.id] ?: return null
        val world = region ?: return null
        if (route.map != map) return null
        val geo = SceneGeoFrame.of(world, stations) ?: return null
        val middleX = geo.sceneX(world.anchorLongitudeE7 / 1e7)
        val middleZ = geo.sceneZ(world.anchorLatitudeE7 / 1e7)
        val at = route.places.indexOfFirst { place ->
            kotlin.math.abs(geo.sceneX(place.longitude) - middleX) <= world.boundsWidth / UNITS_PER_METRE / 2 &&
                kotlin.math.abs(geo.sceneZ(place.latitude) - middleZ) <= world.boundsHeight / UNITS_PER_METRE / 2
        }
        if (at < 0) return null
        val place = route.places[at]
        return StationPlace(
            name = spec.stations[at].nameZH,
            longitude = place.longitude,
            latitude = place.latitude,
            isDepot = false,
            sceneX = geo.sceneX(place.longitude).toFloat(),
            sceneZ = geo.sceneZ(place.latitude).toFloat(),
            index = -1,
        )
    }

    fun visit(spec: SeasonalTourismSpecialSpec): SeasonalTourismVisit {
        val isBuilt = builtStation(spec) != null
        val hasPlace = isBuilt || place(spec) != null
        return SeasonalTourismVisit.of(
            spec,
            hasTrain = !hasPlace && train(spec) != null,
            hasStation = isBuilt,
            map = map,
            hasPlace = hasPlace,
        )
    }

    fun destination(spec: SeasonalTourismSpecialSpec): SeasonalTourismDestination? =
        train(spec)?.let { SeasonalTourismDestination.Train(it) }
            ?: (builtStation(spec) ?: place(spec))?.let { SeasonalTourismDestination.Station(it) }

    companion object {
        /** World units a metre (`WorldCoordinate.unitsPerMetre`). */
        private const val UNITS_PER_METRE = 64.0

        /** The trains of a live frame, each on the line [trainLines] gives it (a train on none left out). */
        fun trainsOf(trains3d: FloatArray, count: Int, trainLines: Map<Long, Int>): List<SeasonalTourismTrain> {
            val rows = minOf(count, trains3d.size / GameCoreNative.TRAIN_3D_STRIDE)
            return (0 until rows).mapNotNull { row ->
                val id = trainIdAt(trains3d, row)
                val state = trains3d[row * GameCoreNative.TRAIN_3D_STRIDE + 5].toInt()
                trainLines[id]?.let { SeasonalTourismTrain(id, it, isDeadheading = (state and 2) != 0) }
            }
        }
    }
}
