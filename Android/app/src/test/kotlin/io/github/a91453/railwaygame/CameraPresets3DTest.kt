package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.math.abs

/** Decision 1838: the 3D camera's presets are places of the live world's own map. */
class CameraPresets3DTest {
    private val shotPresets = CameraPreset3D.entries - CameraPreset3D.LIVE_TRAIN
    private val overseas = listOf("hongKong", "jp-kansai", "fukuoka", "rovaniemi")
    private val folders = listOf("values", "values-zh-rTW", "values-ja")

    /** A new game's world, as `NewWorldRegion` lays it. */
    private fun region(id: String): WorldRegionInfo {
        val map = LaunchRegions.FALLBACK.first { it.regionId == id }
        return WorldRegionInfo(id, map.countryCode == "JP", true, map.widthUnits, map.heightUnits, map.anchorLatE7, map.anchorLonE7, 0, 0)
    }

    private fun blank(latitudeE7: Long = 0, longitudeE7: Long = 0) =
        WorldRegionInfo(null, false, false, 640_000, 640_000, latitudeE7, longitudeE7, 0, 0)

    private fun station(index: Int, x: Float, y: Float, z: Float, depot: Boolean = false, latitude: Double = 0.0, longitude: Double = 0.0) =
        StationPlace("S$index", longitude, latitude, depot, x, y, z, index)

    private val stringNames: Map<Int, String> =
        R.string::class.java.fields.associate { it.getInt(null) to it.name }

    private fun texts(folder: String): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings.xml")).getElementsByTagName("string")
        return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
    }

    /** Everything the camera pill and panel say on the map [regionId], in [folder]'s language. */
    private fun shownTexts(regionId: String?, folder: String): List<String> {
        val strings = texts(folder)
        return (CameraPresets3D.labels(regionId).flatMap { listOf(it.title, it.description) } + CameraPresets3D.panelSubtitle(regionId))
            .map { strings.getValue(stringNames.getValue(it)) }
    }

    private fun assertFinite(shot: CameraShot3D, message: String) {
        val numbers = listOf(shot.targetX, shot.targetY, shot.targetZ, shot.yawDeg, shot.pitchDeg, shot.distance) +
            listOf(shot.corridorX.toDouble(), shot.corridorZ.toDouble())
        assertTrue("$message: $shot", numbers.all { it.isFinite() })
        // The controller's own limits.
        assertTrue(message, shot.distance in 110.0..5200.0)
        assertTrue(message, shot.pitchDeg > 0 && shot.pitchDeg < 90)
        assertTrue(message, shot.targetY > 0)
    }

    @Test
    fun taiwan_keepsItsPlacesToTheNumber() {
        val somewhere = listOf(station(0, 900f, 80f, -700f, latitude = 24.0, longitude = 121.0))
        for (stations in listOf(emptyList(), somewhere)) {
            fun shot(preset: CameraPreset3D) = CameraPresets3D.shot(preset, region("taiwan"), stations)
            assertEquals(CameraShot3D(480.0, 18.0, 180.0, -22.0, 64.0, 2200.0, 0f, 0f), shot(CameraPreset3D.OVERVIEW))
            assertEquals(CameraShot3D(195.0, 24.0, 125.0, -32.0, 27.0, 580.0, 0f, 0f), shot(CameraPreset3D.TAIPEI))
            assertEquals(CameraShot3D(5075.0, 145.0, 1640.0, -46.0, 25.0, 860.0, 2500f, 1000f), shot(CameraPreset3D.TAIPEI_101))
            assertNull(shot(CameraPreset3D.LIVE_TRAIN))
        }
        // Buying or closing a line never moves the camera there.
        assertEquals(CameraPresets3D.sceneKey(region("taiwan"), emptyList()), CameraPresets3D.sceneKey(region("taiwan"), somewhere))

        val titles = CameraPresets3D.labels("taiwan").map { stringNames[it.title] }
        assertEquals(listOf("preset_overview", "preset_taipei", "preset_101", "preset_train"), titles)
        val zh = shownTexts("taiwan", "values-zh-rTW")
        assertTrue("台北車站" in zh && "台北 101" in zh)
        val en = shownTexts("taiwan", "values")
        assertTrue("Taipei Stn" in en && "Taipei 101" in en)
    }

    @Test
    fun everyMap_hasFiniteShotsAndAllFourLabels() {
        val worlds = LaunchRegions.IDS.map(::region) + listOf(null, blank(), blank(356_812_000, 1_397_671_000))
        val broken = listOf(station(0, Float.NaN, Float.NaN, Float.NaN, latitude = Double.NaN, longitude = Double.NaN))
        val some = listOf(station(0, 0f, 6f, 0f, latitude = 35.0, longitude = 135.0), station(1, 4000f, 40f, -900f, latitude = 35.01, longitude = 135.04))
        for (world in worlds) {
            for (stations in listOf(emptyList(), some, broken)) for (preset in shotPresets) {
                val shot = CameraPresets3D.shot(preset, world, stations)
                assertNotNull("${world?.regionId} $preset", shot)
                assertFinite(shot!!, "${world?.regionId} $preset ${stations.size}")
            }
            val labels = CameraPresets3D.labels(world?.regionId)
            assertEquals(CameraPreset3D.entries.toList(), labels.map { it.preset })
            assertEquals("four different names", 4, labels.map { it.title }.toSet().size)
        }
    }

    @Test
    fun onlyTaiwan_namesTaipei() {
        val taipei = Regex("台北|臺北|Taipei|101|信義|Xinyi", RegexOption.IGNORE_CASE)
        for (id in overseas + listOf(null, "", "jp-tokyo", "nowhere")) for (folder in folders) {
            for (text in shownTexts(id, folder)) {
                assertTrue("$id in $folder is empty", text.isNotBlank())
                assertFalse("$id in $folder says $text", taipei.containsMatchIn(text))
            }
        }
        // Each of the four has names of its own, and none is the plain map's.
        val named = overseas.map { id -> CameraPresets3D.labels(id).slice(1..2).map { it.title } }
        assertEquals(8, named.flatten().toSet().size)
        val generic = CameraPresets3D.labels(null).map { it.title }
        assertTrue(named.flatten().none { it in generic })
        assertEquals(listOf("起點站", "地圖中心"), shownTexts(null, "values-zh-rTW").let { listOf(it[2], it[4]) })
    }

    @Test
    fun regionNames_areReadAsGameCoreReadsThem() {
        val names = mapOf(
            CameraMapRegion.TAIWAN to listOf("taiwan", "tw"),
            CameraMapRegion.HONG_KONG to listOf("hongKong", "hongkong", "hk"),
            CameraMapRegion.KANSAI to listOf("jp-kansai", "kansai"),
            CameraMapRegion.KYUSHU to listOf("fukuoka", "kyushu"),
            CameraMapRegion.ROVANIEMI to listOf("rovaniemi"),
            CameraMapRegion.GENERIC to listOf(null, "", "jp-tokyo"),
        )
        for ((region, ids) in names) for (id in ids) assertEquals("$id", region, CameraMapRegion.of(id))
        // Every map a new game can start on has places of its own.
        for (id in LaunchRegions.IDS) assertNotEquals(id, CameraMapRegion.GENERIC, CameraMapRegion.of(id))
    }

    /**
     * GameCoreC's own answers (`WorldFrame.planPoint` less the middle of the
     * map, in metres) for each map's two places in a new, empty game.
     */
    @Test
    fun places_standWhereGameCoreCLaysThem() {
        val expected = mapOf(
            "hongKong" to listOf(2148.2265625, 7716.2578125, 3298.3671875, 6762.8671875),
            "jp-kansai" to listOf(-21400.0390625, 30745.8046875, -18619.9140625, 32423.5078125),
            "fukuoka" to listOf(-35030.8515625, -81612.921875, -8335.1484375, 5936.4375),
            "rovaniemi" to listOf(-30774.421875, 5917.25, -29136.578125, 5377.3125),
        )
        for ((id, at) in expected) {
            val world = region(id)
            val first = CameraPresets3D.shot(CameraPreset3D.TAIPEI, world, emptyList())!!
            val second = CameraPresets3D.shot(CameraPreset3D.TAIPEI_101, world, emptyList())!!
            val overview = CameraPresets3D.shot(CameraPreset3D.OVERVIEW, world, emptyList())!!
            // A world unit is 1/64 m.
            for ((got, want) in listOf(first.targetX, first.targetZ, second.targetX, second.targetZ).zip(at)) {
                assertEquals(id, want, got, 0.02)
            }
            assertEquals(first.targetX, overview.targetX, 0.0)
            assertEquals(first.targetZ, overview.targetZ, 0.0)
            for (shot in listOf(first, second)) {
                assertTrue("$id is on its map", abs(shot.targetX) < world.boundsWidth / 128.0 && abs(shot.targetZ) < world.boundsHeight / 128.0)
                assertEquals(shot.targetX.toFloat(), shot.corridorX)
                assertEquals(shot.targetZ.toFloat(), shot.corridorZ)
            }
        }
    }

    @Test
    fun places_followTheSceneOrigin_whichIsStation0() {
        val world = region("hongKong")
        val (hongKong, tsimShaTsui) = CameraPresets3D.placesOf(CameraMapRegion.HONG_KONG)!!
        // Station 0 at Hong Kong Station: the scene is counted from there.
        val stations = listOf(
            station(1, 1150.14f, 4f, -953.39f, latitude = tsimShaTsui.latitude, longitude = tsimShaTsui.longitude),
            station(0, 0f, 9f, 0f, latitude = hongKong.latitude, longitude = hongKong.longitude),
        )
        val first = CameraPresets3D.shot(CameraPreset3D.TAIPEI, world, stations)!!
        assertEquals(0.0, first.targetX, 0.01)
        assertEquals(0.0, first.targetZ, 0.01)
        // The ground is that station's.
        assertEquals(9.0 + 18.0, first.targetY, 1e-9)
        val second = CameraPresets3D.shot(CameraPreset3D.TAIPEI_101, world, stations)!!
        assertEquals(1150.140625, second.targetX, 0.02)
        assertEquals(-953.390625, second.targetZ, 0.02)
        // Without station 0 in the list, any other gives the same origin back.
        val other = CameraPresets3D.shot(CameraPreset3D.TAIPEI, world, stations.take(1))!!
        assertEquals(0.0, other.targetX, 0.05)
        assertEquals(0.0, other.targetZ, 0.05)

        // The key asks for the shot again when the origin or the map changes, not for one more station.
        val key = CameraPresets3D.sceneKey(world, stations)
        val more = stations + station(2, 500f, 5f, 500f, latitude = 22.28, longitude = 114.163)
        assertEquals(key, CameraPresets3D.sceneKey(world, more))
        assertNotEquals(key, CameraPresets3D.sceneKey(world, emptyList()))
        assertNotEquals(key, CameraPresets3D.sceneKey(region("taiwan"), stations))
        assertNotEquals(CameraPresets3D.sceneKey(null, emptyList()), CameraPresets3D.sceneKey(region("taiwan"), emptyList()))
    }

    @Test
    fun plainMap_looksAtItsFirstStationAndItsMiddle() {
        val stations = listOf(
            station(0, 0f, 6f, 0f, depot = true),
            station(1, 1000f, 30f, -2000f),
            station(2, 5000f, 6f, 4000f),
        )
        val start = CameraPresets3D.shot(CameraPreset3D.TAIPEI, blank(), stations)!!
        assertEquals("the depot is no station to look at", 1000.0, start.targetX, 0.0)
        assertEquals(-2000.0, start.targetZ, 0.0)
        assertEquals(30.0 + 18.0, start.targetY, 0.0)
        val middle = CameraPresets3D.shot(CameraPreset3D.TAIPEI_101, blank(), stations)!!
        assertEquals(2500.0, middle.targetX, 0.0)
        assertEquals(1000.0, middle.targetZ, 0.0)
        // No station yet: the scene is counted from the middle of the map.
        val empty = CameraPresets3D.shot(CameraPreset3D.TAIPEI, blank(), emptyList())!!
        assertEquals(0.0, empty.targetX, 0.0)
        assertEquals(0.0, empty.targetZ, 0.0)
        // A place on the Earth outside the five maps: its middle is its anchor.
        val placed = listOf(station(0, 0f, 6f, 0f, latitude = 35.6812, longitude = 139.7571))
        val anchored = CameraPresets3D.shot(CameraPreset3D.TAIPEI_101, blank(356_812_000, 1_397_671_000), placed)!!
        assertEquals(904.2, anchored.targetX, 1.0)
        assertEquals(0.0, anchored.targetZ, 0.01)
    }

    @Test
    fun corridor_isAskedForAgainAfterAnotherWorldTookTheScreen() {
        val request = CorridorRequest3D()
        assertFalse("the first corridor is drawn round the origin already", request.shouldRequest(100f, 100f))
        assertTrue(request.shouldRequest(2148f, 7716f))
        // The one drawn at start arrives late: ours is still to come.
        assertFalse(request.arrived(0f, 0f))
        assertFalse(request.arrived(2148f, 7716f))
        assertFalse(request.shouldRequest(2200f, 7700f))
        // A new game: GameSession draws round the origin again, unasked.
        assertTrue(request.arrived(0f, 0f))
        assertTrue(request.shouldRequest(2148f, 7716f))
        // The same corridor drawn anew after a line was bought asks for nothing.
        assertFalse(request.arrived(2148f, 7716f))
        assertFalse(request.arrived(2148f, 7716f))
    }

    @Test
    fun screens_takeTheLiveMapsPresets() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertEquals(2, Regex("""remember\(regionId\) \{ CameraPresets3D\.labels\(regionId\) \}""").findAll(screen).count())
        assertTrue(screen.contains("stringResource(CameraPresets3D.panelSubtitle(regionId))"))
        for (name in listOf("preset_taipei", "preset_101", "camera_desc_taipei", "camera_desc_101")) {
            assertFalse("$name is named by the screen itself", Regex("""R\.string\.$name\b""").containsMatchIn(screen))
        }
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("LaunchedEffect(controller, preset, trackedTrainId, sceneKey)"))
        assertTrue(map.contains("CameraPresets3D.shot(preset, presetRegion, stations)"))
    }
}
