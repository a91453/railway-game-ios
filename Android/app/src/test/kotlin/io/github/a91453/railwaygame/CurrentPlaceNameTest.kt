package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 1907 (iOS decision 1903): the map says the station or the township
 * the camera looks at, whatever it follows; never a village, a ward or a road.
 */
class CurrentPlaceNameTest {
    private val asset = File(StringsAndWiringTestSources.mainDir(), "../../build/generated/placeNames/$TAIWAN_TOWNSHIPS_ASSET")
    private val townships = asset.useLines { Townships.parse(it) }

    /** Taiwan with its scene counted from Taipei's Xinyi district. */
    private val region = WorldRegionInfo(
        regionId = "taiwan", isJapan = false, isOpenForGameplay = true, boundsWidth = 1L, boundsHeight = 1L,
        anchorLatitudeE7 = 250_330_000L, anchorLongitudeE7 = 1_215_654_000L, portalCount = 0, neighbourCount = 0,
    )
    private val geo = SceneGeoFrame.of(region, emptyList())!!

    private fun station(name: String, x: Double, z: Double, index: Int = 0) = StationPlace(
        name = name, longitude = geo.longitude(x), latitude = geo.latitude(z), isDepot = false,
        sceneX = x.toFloat(), sceneZ = z.toFloat(), index = index,
    )

    private fun finder(vararg stations: StationPlace, language: CreditLanguage = CreditLanguage.CHINESE) =
        CurrentPlaceFinder(stations.toList(), geo, townships, language)

    private fun CurrentPlaceFinder.township(latitude: Double, longitude: Double): String? =
        at(geo.sceneX(longitude), geo.sceneZ(latitude))?.also { assertEquals(CurrentPlaceName.Kind.TOWNSHIP, it.kind) }?.name

    @Test
    fun awayFromAStation_theNameIsTheTownshipOrDistrict() {
        val chinese = finder()
        assertEquals("信義", chinese.township(25.0330, 121.5654)) // Taipei 101
        assertEquals("板橋", chinese.township(25.0143, 121.4637)) // Banqiao
        assertEquals("左營", chinese.township(22.6873, 120.3086)) // Zuoying
        assertEquals("Xinyi", finder(language = CreditLanguage.ENGLISH).township(25.0330, 121.5654))
        // The data has no Japanese names; iOS shows the English ones too.
        assertEquals("Xinyi", finder(language = CreditLanguage.JAPANESE).township(25.0330, 121.5654))
        // At sea.
        assertNull(chinese.township(24.0, 119.5))
        assertNull(chinese.at(Double.NaN, Double.NaN))
    }

    @Test
    fun aStationWithin350MetresComesFirst() {
        val near = finder(station("市政府", 300.0, 0.0), station("世貿", 0.0, -200.0, index = 1))
        assertEquals(CurrentPlaceName("世貿", CurrentPlaceName.Kind.STATION), near.at(0.0, 0.0))
        assertEquals("市政府", near.at(650.0, 0.0)?.name)
        assertEquals("信義", near.at(-100.0, 151.0)?.name)
        // Equally near: the one built first. A station with no name is not one to show.
        assertEquals("甲", finder(station("甲", 100.0, 0.0), station("乙", -100.0, 0.0, index = 1)).at(0.0, 0.0)?.name)
        assertEquals("信義", finder(station(" ", 0.0, 0.0)).at(0.0, 0.0)?.name)
        // A blank map has its stations and nothing else.
        val blank = CurrentPlaceFinder(listOf(station("起點", 0.0, 0.0)), null, townships, CreditLanguage.CHINESE)
        assertEquals("起點", blank.at(10.0, 0.0)?.name)
        assertNull(blank.at(5_000.0, 0.0))
    }

    @Test
    fun theAppCarriesNoVillageOrWard_soNoneCanBeShown() {
        val source = StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/RealWorld/taiwan_place_names.json").readText()
        @Suppress("UNCHECKED_CAST")
        val json = StyleJson.parse(source) as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val names = (json["townships"] as List<Map<String, Any?>>).map { it["name"] }
        assertEquals(names, townships.map { it.chinese })
        assertTrue((json["wards"] as List<*>).isNotEmpty())
        val kinds = asset.useLines { lines -> lines.filterNot { it.startsWith("#") }.map { it.substringBefore(' ') }.toSet() }
        assertEquals(setOf("scale", "township", "ring"), kinds)
        assertEquals(listOf(CurrentPlaceName.Kind.STATION, CurrentPlaceName.Kind.TOWNSHIP), CurrentPlaceName.Kind.entries)
    }

    @Test
    fun aHoleInATownshipIsNotInIt() {
        val ring = Townships.parse(
            sequenceOf(
                "# a comment", "scale 10", "township 外\tOuter", "ring 0 0 0 100 100 0 0 -100", "ring 40 40 0 20 20 0 0 -20",
                "township 內\t", "ring 40 40 0 20 20 0 0 -20",
            ),
        )
        assertTrue(ring[0].contains(1.0, 1.0))
        assertFalse(ring[0].contains(5.0, 5.0))
        assertTrue(ring[1].contains(5.0, 5.0))
        assertEquals("內", ring[1].name(CreditLanguage.ENGLISH))
        assertEquals("Outer", ring[0].name(CreditLanguage.ENGLISH))
    }

    @Test
    fun aFileOutOfShapeIsRefused() {
        for (bad in listOf(
            listOf("ring 0 0 1 1 2 2"), listOf("scale 0"), listOf("scale 1", "township 甲"),
            listOf("scale 1", "township 甲", "ring 0 0 1 1"), listOf("scale 1", "township 甲", "ring 0 0 1 1 2"), listOf("village 乙"),
        )) assertThrows(bad.toString(), IllegalArgumentException::class.java) { Townships.parse(bad.asSequence()) }
    }

    @Test
    fun theCameraIsLookedUpAgainOnlyAfter500Metres() {
        var asked = 0
        val tracker = CurrentPlaceTracker { x, _ -> asked += 1; CurrentPlaceName("$x", CurrentPlaceName.Kind.TOWNSHIP) }
        assertEquals("0.0", tracker.update(MiniMapPoint(0.0, 0.0))?.name)
        assertEquals("0.0", tracker.update(MiniMapPoint(499.0, 0.0))?.name)
        assertEquals("0.0", tracker.update(MiniMapPoint(Double.NaN, 0.0))?.name)
        assertEquals(1, asked)
        assertEquals("500.0", tracker.update(MiniMapPoint(500.0, 0.0))?.name)
        assertEquals(2, asked)
        assertEquals(1_000L, CurrentPlaceName.MINIMUM_INTERVAL_MILLIS)
    }

    @Test
    fun bothMapsShowTheOneName_whateverIsFollowed() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val lookup = screen.substring(screen.indexOf("private fun rememberCurrentPlaceName("), screen.indexOf("fun GameHudOverlay("))
        for (word in listOf("follow", "speedKmh", "isHighSpeed")) assertFalse(word, lookup.substringBefore("points.conflate()").contains(word, ignoreCase = true))
        assertEquals(2, Regex("""rememberCurrentPlaceName\(""").findAll(screen).count())
        assertTrue(screen.contains("currentPlace = currentPlace,"))
        assertTrue(screen.contains("CurrentPlace2DHudSlot(currentPlace, hudSecondRowWidth, activePanel"))
    }
}
