package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotEngine.Geo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.RailPassportStampCatalogue as Stamps
import io.github.a91453.railwaygame.RailPassportStationMapper as Mapper
import io.github.a91453.railwaygame.StationPassportRegion as Region

/**
 * Decision 2323: which stamp a station counts for, on every real station of the five maps, held to
 * what iOS's own code (`RailPassportStationMapper.swift`, decision 2322) answered.
 */
class RailPassportStationMapperTest {
    private companion object {
        val folders = mapOf(
            Region.TAIWAN to "RealRailways", Region.HONG_KONG to "MapPacks/hongkong", Region.KYUSHU_YAMAGUCHI to "MapPacks/fukuoka",
            Region.KANSAI to "MapPacks/kansai", Region.ROVANIEMI to "MapPacks/rovaniemi",
        )

        val stations: Map<Region, List<RealRailwayData.Station>> = folders.mapValues { (_, folder) ->
            RealRailwayData.stations { StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/$folder/$it").readBytes() }
        }
    }

    private fun hash(text: String) = PhotoPassportQuestions.fnv1a64(text).toULong(16)

    /** Each map's stations and their stamps, added up in whatever order; iOS's own sums. */
    @Test
    fun everyRealStationCountsForTheStampItDoesOnIos() {
        val sums = stations.map { (region, list) ->
            val sum = list.fold(0uL) { sum, station ->
                assertEquals(station.chinese, region, Mapper.region(station.system, station.chinese))
                sum + hash("${station.system}|${station.chinese}|${Mapper.stampID(station) ?: "-"}|${SeasonalTourismStationKey.stationKey(station.chinese)}")
            }
            "${region.rawValue} ${list.size} ${sum.toString(16)}"
        }
        assertEquals(
            listOf(
                "taiwan 544 a59cb4c87ecdc54f", "hongKong 97 5294d4596bb45137", "kyushuYamaguchi 242 d30742ef3747a647",
                "kansai 295 6cb70e87af1fd6d4", "rovaniemi 4 6a91f4e1c4f755ee",
            ),
            sums,
        )
    }

    /** A grid of some 1 km over each map of several cities, sea and all: every line is drawn where iOS's is. */
    @Test
    fun theBordersAreIosOwn() {
        val ids = Stamps.stamps.map { it.id }
        fun grid(region: Region, south: Double, west: Double, rows: Int, columns: Int, step: Double): String {
            val text = StringBuilder()
            for (row in 0 until rows) for (column in 0 until columns) {
                val stamp = Mapper.stampID(Geo(south + row * step, west + column * step), region)
                text.append(if (stamp == null) "-" else ids.indexOf(stamp).toString(16))
            }
            return PhotoPassportQuestions.fnv1a64(text.toString())
        }
        assertEquals("282842f1910bba77", grid(Region.TAIWAN, 21.5, 119.5, 400, 280, 0.01))
        assertEquals("57239a003347a239", grid(Region.HONG_KONG, 22.1, 113.8, 100, 140, 0.005))
        assertEquals("551bc64d4bd6070b", grid(Region.KYUSHU_YAMAGUCHI, 30.8, 128.5, 370, 380, 0.01))
        assertEquals("1b4fd08b5d292f89", grid(Region.KANSAI, 34.0, 134.6, 190, 160, 0.01))
    }

    @Test
    fun allFifteenStampsHaveStationsToSpare() {
        val names = HashMap<String, MutableSet<String>>()
        for (station in stations.values.flatten()) {
            names.getOrPut(Mapper.stampID(station) ?: continue) { HashSet() } += SeasonalTourismStationKey.stationKey(station.chinese)
        }
        assertEquals(15, Stamps.stamps.size)
        assertEquals(Stamps.stamps.map { it.id }.toSet(), names.keys)
        for (stamp in Stamps.stamps) assertTrue(stamp.id, names.getValue(stamp.id).size >= stamp.requiredStationStops)
    }

    @Test
    fun noPlaceIsInTwoCities() {
        assertEquals(Region.entries.toSet() - Region.ROVANIEMI, Mapper.areas.keys)
        for ((region, cities) in Mapper.areas) {
            for (city in cities) assertEquals(region, Stamps.stamp(city.stampID)?.region)
            val corners = cities.flatMap { it.outline }
            var inTwo = 0
            var latitude = corners.minOf { it.latitude } + 0.0013
            while (latitude < corners.maxOf { it.latitude }) {
                var longitude = corners.minOf { it.longitude } + 0.0017
                while (longitude < corners.maxOf { it.longitude }) {
                    if (cities.count { Mapper.holds(it.outline, Geo(latitude, longitude)) } > 1) inTwo++
                    longitude += 0.01
                }
                latitude += 0.01
            }
            assertEquals("$region", 0, inTwo)
        }
    }

    @Test
    fun placesInsideAndOutsideTheCities() {
        fun stamp(latitude: Double, longitude: Double, region: Region) = Mapper.stampID(Geo(latitude, longitude), region)
        for ((place, region, stamp) in listOf(
            Triple(25.0478 to 121.5170, Region.TAIWAN, "tw:city:north"), Triple(24.1371 to 120.6867, Region.TAIWAN, "tw:city:central"),
            Triple(22.6394 to 120.3022, Region.TAIWAN, "tw:city:south"), Triple(23.9930 to 121.6010, Region.TAIWAN, "tw:city:east"),
            Triple(22.2819 to 114.1581, Region.HONG_KONG, "hk:city:island-kowloon"), Triple(22.4440 to 114.0222, Region.HONG_KONG, "hk:city:nt-lantau"),
            Triple(33.5897 to 130.4207, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka"), Triple(33.9508 to 130.9217, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:fukuoka"),
            Triple(32.7527 to 129.8697, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:nagasaki"), Triple(31.5840 to 130.5417, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:kagoshima"),
            Triple(33.2795 to 131.5003, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:beppu-oita"), Triple(32.7900 to 130.6885, Region.KYUSHU_YAMAGUCHI, "jp-kyushu:city:kumamoto"),
            Triple(34.7025 to 135.4959, Region.KANSAI, "jp-kansai:city:osaka"), Triple(34.9858 to 135.7588, Region.KANSAI, "jp-kansai:city:kyoto"),
            Triple(34.6795 to 135.1780, Region.KANSAI, "jp-kansai:city:kobe"), Triple(66.4979 to 25.7051, Region.ROVANIEMI, "fi-rovaniemi:city:rovaniemi"),
        )) assertEquals(stamp, stamp(place.first, place.second, region))
        assertNull("Nara", stamp(34.6810, 135.8197, Region.KANSAI))
        assertNull("Wakayama", stamp(34.2325, 135.1910, Region.KANSAI))
        assertNull("Saga", stamp(33.2643, 130.2976, Region.KYUSHU_YAMAGUCHI))
        assertNull(stamp(0.0, 0.0, Region.TAIWAN))
        assertNull(stamp(Double.NaN, Double.NaN, Region.TAIWAN))
        // One railway on two maps: each station's own.
        assertEquals(Region.KYUSHU_YAMAGUCHI, Mapper.region("sanyoshinkansen", "博多"))
        assertEquals(Region.KANSAI, Mapper.region("sanyoshinkansen", "新大阪"))
    }

    @Test
    fun stationsOfOneNameInTwoCitiesAreTwo() {
        val all = stations.values.flatten()
        val shared = all.filter { Mapper.stampID(it) != null }.groupBy { SeasonalTourismStationKey.stationKey(it.chinese) }
            .mapValues { (_, list) -> list.mapNotNull(Mapper::stampID).toSet() }.filter { it.value.size > 1 }
        assertFalse(shared.isEmpty())
        for ((key, stamps) in shared) {
            val both = Mapper.progress(all.filter { SeasonalTourismStationKey.stationKey(it.chinese) == key })
            assertEquals(stamps.associateWith { setOf(key) }, both.stations)
        }
    }

    /** A game's stations are the real ones of their name where they stand, in any of its languages. */
    @Test
    fun aGamesStationCountsByItsNameWhereItStands() {
        val index = RealStationIndex(stations.getValue(Region.TAIWAN))
        val taipei = stations.getValue(Region.TAIWAN).first { it.system == "tra_sched" && it.chinese == "臺北" }
        fun call(name: String, north: Double = 0.0) = PassportStation(name, taipei.point.latitude + north, taipei.point.longitude)
        val counted = RailPassportProgress.of(mapOf("tw:city:north" to setOf("台北")))
        for (name in listOf("臺北", "台北車站", taipei.name(AdvisorLanguage.ENGLISH))) assertEquals(name, counted, Mapper.progress(listOf(call(name)), index))
        assertEquals("one name twice is one station", counted, Mapper.progress(listOf(call("臺北"), call("台北")), index))
        assertEquals("a kilometre off is another place", RailPassportProgress.EMPTY, Mapper.progress(listOf(call("臺北", 0.009)), index))
        assertEquals(RailPassportProgress.EMPTY, Mapper.progress(listOf(call("車站 9"), call("")), index))
        assertEquals(RailPassportProgress.EMPTY, Mapper.progress(emptyList(), index))
    }
}
