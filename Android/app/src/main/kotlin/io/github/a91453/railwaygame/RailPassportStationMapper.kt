package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine.Geo
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2323: which city stamp ([RailPassportStampCatalogue]) a real station counts for, the same
 * as iOS's decision 2322 (`Sources/GamePresentation/RailPassportStationMapper.swift`). By where the
 * station stands, never by its name, so two stations of one name in two cities are two stations.
 *
 * A stamp reaches as far as the place its name says: a prefecture's its whole prefecture, Kobe's Kobe
 * City, Taiwan's four its counties, all of the island. A real station outside them all (Nara's,
 * Wakayama's, Saga's) counts for no stamp. Change iOS first: the tests hold every real station and a
 * grid over each map to its answers.
 */
internal object RailPassportStationMapper {
    class City(val stampID: String, val outline: List<Geo>)

    // region One station

    /** The stamp [station] counts for. */
    fun stampID(station: RealRailwayData.Station): String? = region(station.system, station.chinese)?.let { stampID(station.point, it) }

    /** The stamp of the city round [point], on the map of [region]. */
    fun stampID(point: Geo, region: StationPassportRegion): String? = when (region) {
        // One stamp for the whole map.
        StationPassportRegion.ROVANIEMI -> "fi-rovaniemi:city:rovaniemi"
        StationPassportRegion.HONG_KONG -> if (holds(islandAndKowloon, point)) "hk:city:island-kowloon" else "hk:city:nt-lantau"
        else -> areas[region]?.firstOrNull { holds(it.outline, point) }?.stampID
    }

    /** The region the station [name] of the railway [system] is in; `null` for one the passport does not cover. */
    fun region(system: String, name: String): StationPassportRegion? = when (ExplorationBountyOverseasMap.mapOfSystem(system, name)) {
        null -> StationPassportRegion.TAIWAN
        ExplorationBountyOverseasMap.HONG_KONG -> StationPassportRegion.HONG_KONG
        ExplorationBountyOverseasMap.FUKUOKA -> StationPassportRegion.KYUSHU_YAMAGUCHI
        ExplorationBountyOverseasMap.KANSAI -> StationPassportRegion.KANSAI
        ExplorationBountyOverseasMap.ROVANIEMI -> StationPassportRegion.ROVANIEMI
        ExplorationBountyOverseasMap.TOKYO -> null
    }

    // endregion

    /**
     * The passport's part of the calls passenger trains made at [calls] of a game, each a station's
     * own name and where it stands. Each on its own: a station of the same name elsewhere is another.
     */
    fun progress(calls: List<PassportStation>, stations: RealStationIndex): RailPassportProgress =
        progress(calls.mapNotNull { stations.named(it.name, Geo(it.latitude, it.longitude)).firstOrNull() })

    fun progress(stations: List<RealRailwayData.Station>): RailPassportProgress {
        val calls = LinkedHashMap<String, MutableSet<String>>()
        for (station in stations) {
            calls.getOrPut(stampID(station) ?: continue) { LinkedHashSet() } += SeasonalTourismStationKey.stationKey(station.chinese)
        }
        return RailPassportProgress.of(calls)
    }

    // region The cities' outlines

    fun holds(outline: List<Geo>, point: Geo): Boolean {
        var inside = false
        var before = outline.last()
        for (corner in outline) {
            if ((corner.latitude > point.latitude) != (before.latitude > point.latitude) &&
                point.longitude < (before.longitude - corner.longitude) * (point.latitude - corner.latitude) / (before.latitude - corner.latitude) + corner.longitude
            ) {
                inside = !inside
            }
            before = corner
        }
        return inside
    }

    private fun at(latitude: Double, longitude: Double) = Geo(latitude, longitude)

    // Drawn by hand to a kilometre or so along the counties' and prefectures' borders, closer where a
    // station stands near one. Where two cities meet, both use one line.

    /** East Taiwan's side of the mountains, from the north coast to where the north and the centre meet. */
    private val eastAndNorth: List<Geo> = listOf(
        at(25.03, 122.05), at(25.003, 122.0), at(24.985, 121.96), at(24.975, 121.91), at(24.925, 121.85), at(24.87, 121.79), at(24.82, 121.72),
        at(24.81, 121.63), at(24.74, 121.6), at(24.67, 121.465), at(24.59, 121.47), at(24.5, 121.38), at(24.43, 121.33),
    )
    /** On from there, to where the centre and the south meet. */
    private val eastAndCentral: List<Geo> = listOf(
        at(24.43, 121.33), at(24.38, 121.36), at(24.31, 121.46), at(24.18, 121.3), at(24.12, 121.28), at(23.98, 121.28), at(23.8, 121.26),
        at(23.62, 121.17), at(23.48, 121.05),
    )
    /** On from there, to the south-east coast. */
    private val eastAndSouth: List<Geo> = listOf(
        at(23.48, 121.05), at(23.3, 121.01), at(23.23, 120.97), at(23.05, 120.95), at(22.9, 120.86), at(22.72, 120.84), at(22.55, 120.76),
        at(22.4, 120.78), at(22.27, 120.83), at(22.23, 120.86), at(22.2, 120.93),
    )
    /** Hsinchu's side and Miaoli's, from the west coast. */
    private val northAndCentral: List<Geo> = listOf(
        at(24.76, 120.8), at(24.742, 120.89), at(24.68, 120.975), at(24.62, 121.045), at(24.53, 121.09), at(24.47, 121.18), at(24.43, 121.33),
    )
    /** Yunlin's and Nantou's side and Chiayi's, from the west coast. */
    private val centralAndSouth: List<Geo> = listOf(
        at(23.48, 120.05), at(23.5, 120.13), at(23.515, 120.17), at(23.505, 120.22), at(23.54, 120.265), at(23.565, 120.29), at(23.58, 120.33),
        at(23.625, 120.375), at(23.622, 120.42), at(23.63, 120.44), at(23.628, 120.48), at(23.64, 120.5), at(23.6, 120.535), at(23.588, 120.55),
        at(23.582, 120.6), at(23.572, 120.65), at(23.573, 120.7), at(23.6, 120.725), at(23.6, 120.79), at(23.535, 120.805), at(23.521, 120.812),
        at(23.5145, 120.818), at(23.512, 120.83), at(23.475, 120.87), at(23.47, 120.95), at(23.48, 121.05),
    )
    /** Fukuoka's side and Oita's, from the Inland Sea. */
    private val fukuokaAndOita: List<Geo> = listOf(
        at(33.75, 131.16), at(33.615, 131.175), at(33.595, 131.18), at(33.54, 131.16), at(33.48, 131.03), at(33.42, 130.92), at(33.32, 130.9),
        at(33.25, 130.86), at(33.1, 130.87),
    )
    /** Fukuoka's side and Kumamoto's, on from there to the Ariake Sea. */
    private val fukuokaAndKumamoto: List<Geo> = listOf(
        at(33.1, 130.87), at(33.14, 130.75), at(33.14, 130.65), at(33.09, 130.575), at(33.03, 130.555), at(33.0, 130.52), at(32.97, 130.4),
    )
    /** Oita's side and Kumamoto's, from where Fukuoka meets them. */
    private val oitaAndKumamoto: List<Geo> = listOf(
        at(33.1, 130.87), at(33.08, 131.05), at(33.0, 131.18), at(32.9, 131.22), at(32.83, 131.33),
    )
    /** The sea between Nagasaki and Kumamoto. */
    private val nagasakiAndKumamoto: List<Geo> = listOf(
        at(32.8, 130.42), at(32.62, 130.38), at(32.58, 130.3), at(32.56, 130.0),
    )
    /** Kagoshima's side and Kumamoto's, from the sea. */
    private val kagoshimaAndKumamoto: List<Geo> = listOf(
        at(32.2, 129.95), at(32.2, 130.2), at(32.16, 130.34), at(32.15, 130.42), at(32.08, 130.6), at(32.05, 130.75),
    )
    /** Osaka's side and Kyoto's, from the north. */
    private val osakaAndKyoto: List<Geo> = listOf(
        at(34.955, 135.5), at(34.93, 135.56), at(34.92, 135.6), at(34.895, 135.665), at(34.88, 135.676), at(34.868, 135.684), at(34.845, 135.7),
        at(34.82, 135.735), at(34.79, 135.745), at(34.765, 135.72), at(34.72, 135.705),
    )
    /** Taipei, New Taipei, Keelung, Taoyuan and Hsinchu. */
    private val northTaiwan: List<Geo> = listOf(at(25.4, 121.3), at(25.4, 122.2), at(25.03, 122.2)) + eastAndNorth + northAndCentral.reversed() + listOf(at(24.76, 120.6))
    /** Miaoli, Taichung, Changhua, Nantou and Yunlin. */
    private val centralTaiwan: List<Geo> = northAndCentral + eastAndCentral + centralAndSouth.reversed() + listOf(at(23.48, 119.9), at(24.76, 120.6))
    /** Chiayi, Tainan, Kaohsiung and Pingtung. */
    private val southTaiwan: List<Geo> = centralAndSouth + eastAndSouth + listOf(at(21.8, 120.95), at(21.8, 120.2), at(23.0, 119.9), at(23.48, 119.9))
    /** Yilan, Hualien and Taitung. */
    private val eastTaiwan: List<Geo> = eastAndNorth + eastAndCentral + eastAndSouth + listOf(at(22.0, 121.0), at(21.9, 121.7), at(24.0, 121.9), at(25.0, 122.3))
    /** Hong Kong Island, and Kowloon to the hills behind it, without Lamma. */
    private val islandAndKowloon: List<Geo> = listOf(
        at(22.335, 114.118), at(22.343, 114.13), at(22.345, 114.15), at(22.352, 114.17), at(22.355, 114.2), at(22.345, 114.222),
        at(22.315, 114.235), at(22.295, 114.248), at(22.27, 114.27), at(22.19, 114.27), at(22.19, 114.16), at(22.235, 114.135),
        at(22.26, 114.11),
    )
    /** Fukuoka Prefecture, with Shimonoseki across the strait. */
    private val fukuoka: List<Geo> = listOf(at(34.35, 130.75), at(34.38, 131.1), at(34.12, 131.12), at(34.02, 131.08), at(33.93, 131.02)) + fukuokaAndOita + fukuokaAndKumamoto + listOf(
        at(33.1, 130.38), at(33.16, 130.35), at(33.21, 130.36), at(33.25, 130.42), at(33.31, 130.48), at(33.355, 130.535), at(33.4, 130.55),
        at(33.435, 130.53), at(33.44, 130.42), at(33.46, 130.28), at(33.48, 130.08), at(33.6, 129.95),
    )
    /** Nagasaki Prefecture, with its islands. */
    private val nagasaki: List<Geo> = listOf(
        at(33.36, 129.72), at(33.24, 129.79), at(33.17, 129.84), at(33.1, 129.93), at(33.05, 129.98), at(32.98, 130.1), at(32.92, 130.22),
    ) + nagasakiAndKumamoto + listOf(at(32.5, 128.5), at(33.5, 128.9), at(34.8, 129.1), at(34.8, 129.6), at(33.9, 129.9))
    /** Kagoshima Prefecture's mainland. */
    private val kagoshima: List<Geo> = kagoshimaAndKumamoto + listOf(
        at(31.92, 130.85), at(31.75, 130.98), at(31.65, 131.05), at(31.58, 131.08), at(31.52, 131.15), at(31.43, 131.2), at(30.9, 131.2),
        at(30.9, 130.0), at(31.6, 129.5),
    )
    /** Oita Prefecture. */
    private val oita: List<Geo> = fukuokaAndOita + oitaAndKumamoto + listOf(at(32.73, 131.6), at(32.75, 131.85), at(32.8, 132.15), at(33.75, 131.8))
    /** Kumamoto Prefecture. */
    private val kumamoto: List<Geo> = fukuokaAndKumamoto + nagasakiAndKumamoto + kagoshimaAndKumamoto +
        listOf(at(32.15, 130.97), at(32.35, 131.05), at(32.7, 131.18)) + oitaAndKumamoto.reversed()
    /** Osaka Prefecture. */
    private val osaka: List<Geo> = listOf(at(35.05, 135.38), at(35.05, 135.45)) + osakaAndKyoto + listOf(
        at(34.69, 135.67), at(34.6, 135.655), at(34.45, 135.67), at(34.37, 135.6), at(34.34, 135.5), at(34.315, 135.35), at(34.28, 135.25),
        at(34.284, 135.2), at(34.283, 135.07), at(34.65, 135.38), at(34.7125, 135.432), at(34.7125, 135.445), at(34.73, 135.452),
        at(34.755, 135.465), at(34.785, 135.452), at(34.8, 135.435), at(34.83, 135.415), at(34.87, 135.43), at(34.93, 135.42), at(34.96, 135.37),
    )
    /** Kyoto Prefecture. */
    private val kyoto: List<Geo> = listOf(at(35.05, 135.45)) + osakaAndKyoto + listOf(
        at(34.72, 135.82), at(34.75, 135.95), at(34.72, 136.05), at(34.8, 136.05), at(34.95, 135.82), at(35.05, 135.8), at(35.2, 135.85),
        at(35.8, 135.3), at(35.65, 134.9), at(35.45, 135.04), at(35.27, 135.1), at(35.2, 135.26), at(35.12, 135.36), at(35.05, 135.38),
    )
    /** Kobe City, without the cities east and west of it. */
    private val kobe: List<Geo> = listOf(
        at(34.625, 135.035), at(34.675, 135.035), at(34.69, 134.96), at(34.74, 134.95), at(34.76, 135.03), at(34.81, 135.06), at(34.83, 135.15),
        at(34.89, 135.17), at(34.87, 135.24), at(34.8, 135.27), at(34.74, 135.3), at(34.6, 135.3),
    )

    /** The outlines of the regions with several cities; no two overlap. */
    val areas: Map<StationPassportRegion, List<City>> = mapOf(
        StationPassportRegion.TAIWAN to listOf(
            City("tw:city:north", northTaiwan), City("tw:city:central", centralTaiwan), City("tw:city:south", southTaiwan), City("tw:city:east", eastTaiwan),
        ),
        StationPassportRegion.KANSAI to listOf(City("jp-kansai:city:osaka", osaka), City("jp-kansai:city:kyoto", kyoto), City("jp-kansai:city:kobe", kobe)),
        StationPassportRegion.KYUSHU_YAMAGUCHI to listOf(
            City("jp-kyushu:city:fukuoka", fukuoka), City("jp-kyushu:city:nagasaki", nagasaki), City("jp-kyushu:city:kagoshima", kagoshima),
            City("jp-kyushu:city:beppu-oita", oita), City("jp-kyushu:city:kumamoto", kumamoto),
        ),
        StationPassportRegion.HONG_KONG to listOf(City("hk:city:island-kowloon", islandAndKowloon)),
    )

    // endregion
}

/**
 * The real stations of the map in play (decision 2323): read once, off the game's thread, and kept
 * until another map's are asked for. Called on the game's thread.
 */
internal class RealStationReader(
    private val files: RealRailwayFiles,
    private val background: (() -> Unit) -> Unit,
    private val problem: (String) -> Unit = {},
) {
    private class Loaded(val map: RealRailwayMap, val stations: RealStationIndex)

    private val lock = Any()
    private var loaded: Loaded? = null
    private var loading: RealRailwayMap? = null

    /**
     * The stations of the map GameCore calls [regionId]. `null` for a map that is no real one, and
     * while they are being read: [done] is then called, on any thread, once they are in. Files that
     * are not on the device yet are looked for again the next time.
     */
    fun stations(regionId: String?, done: () -> Unit): RealStationIndex? {
        val map = map(regionId) ?: return null
        synchronized(lock) {
            loaded?.takeIf { it.map == map }?.let { return it.stations }
            if (loading == map) return null
            loading = map
        }
        background {
            val read = try {
                RealStationIndex(RealRailwayData.stations { files.read(map, it) })
            } catch (wrong: Exception) {
                problem("${map.name}: ${wrong.message}")
                null
            }
            val isWanted = synchronized(lock) {
                // Another map was opened meanwhile.
                if (loading != map) return@synchronized false
                loading = null
                if (read != null) loaded = Loaded(map, read)
                read != null
            }
            if (isWanted) done()
        }
        return null
    }

    companion object {
        fun map(regionId: String?): RealRailwayMap? = when (DistrictJournalPresenter.homeRegion(regionId)) {
            PassportRegionCode.TAIWAN -> RealRailwayMap.TAIWAN
            PassportRegionCode.HONG_KONG -> RealRailwayMap.HONG_KONG
            PassportRegionCode.KYUSHU -> RealRailwayMap.KYUSHU
            PassportRegionCode.KANSAI -> RealRailwayMap.KANSAI
            PassportRegionCode.ROVANIEMI -> RealRailwayMap.ROVANIEMI
            else -> null
        }
    }
}

/** A map's real stations by any of their names (iOS's `RealRailways.stations(named:near:)`). */
internal class RealStationIndex(stations: List<RealRailwayData.Station>) {
    /** Decision 2507: every stamp there is to collect on the map, each station once, none of them collected. */
    val stamps: List<StationStampRecord> by lazy {
        stations.mapNotNull { StationStampRecord.of(it.chinese, it.point, this, 0) }
            .groupBy { it.place }.values.map { same -> same.reduce(StationStampRecord::merging) }
    }

    private val byKey = HashMap<String, MutableList<RealRailwayData.Station>>().apply {
        for (station in stations) {
            val names = listOfNotNull(station.chinese, station.english, station.name(AdvisorLanguage.ENGLISH), station.japanese)
            for (key in names.map(SeasonalTourismStationKey::stationKey).toSet()) if (key.isNotEmpty()) getOrPut(key) { ArrayList() } += station
        }
    }

    /** The stations called [name], in any language and spelling, that lie closer to [point] than a transfer does; in the files' order. */
    fun named(name: String, point: Geo): List<RealRailwayData.Station> =
        byKey[SeasonalTourismStationKey.stationKey(name)].orEmpty().filter { metres(point, it.point) < REACH }

    private companion object {
        /** Metres: the same name farther away is another place (iOS's `RealStationTransfers.maximumDistanceMetres`). */
        const val REACH = 450.0

        /** iOS's `RealStationTransfers.distanceMetres`. */
        fun metres(a: Geo, b: Geo): Double {
            val north = sin(Math.toRadians(b.latitude - a.latitude) / 2)
            val east = sin(Math.toRadians(b.longitude - a.longitude) / 2)
            val x = north * north + cos(Math.toRadians(a.latitude)) * cos(Math.toRadians(b.latitude)) * east * east
            return 2 * 6_371_000.0 * asin(sqrt(x))
        }
    }
}
