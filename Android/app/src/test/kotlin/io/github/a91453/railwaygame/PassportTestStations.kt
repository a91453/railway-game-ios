package io.github.a91453.railwaygame

/** Decision 2507: the app's own real stations, for the passport's tests. */
internal object PassportTestStations {
    private val files = RealRailwayFiles { map, name ->
        StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/${map.folder?.let { "MapPacks/$it" } ?: "RealRailways"}/$name")
            .takeIf { it.isFile }?.readBytes()
    }

    fun of(map: RealRailwayMap): List<RealRailwayData.Station> = RealRailwayData.stations { files.read(map, it) }

    val taiwanStations: List<RealRailwayData.Station> by lazy { of(RealRailwayMap.TAIWAN) }
    val taiwan: RealStationIndex by lazy { RealStationIndex(taiwanStations) }
}
