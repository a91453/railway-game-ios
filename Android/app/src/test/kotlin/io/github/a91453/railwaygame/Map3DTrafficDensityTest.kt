package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2330: the 3D map's street traffic setting: its four densities as
 * iOS's (`Map3DTraffic.swift`), the choice kept on the device, and the
 * settings' three languages and wiring.
 */
class Map3DTrafficDensityTest {
    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText()

    @Test
    fun theFourDensitiesAreIOSs() {
        val cases = Regex("""case (\w+) = (\d+)""").findAll(swift("Map3DTraffic.swift").substringBefore("enum Map3DTaxis"))
            .map { it.groupValues[1] to it.groupValues[2].toInt() }.toList()
        assertEquals(listOf("none" to 0, "sparse" to 16, "normal" to 40, "busy" to 60), cases)
        assertEquals(cases, Map3DTrafficDensity.entries.map { trafficDensityToStorageKey(it) to it.level })
        assertEquals(listOf(0f, 0.4f, 1f, 1.5f), Map3DTrafficDensity.entries.map { it.multiplier })

        val streets = swift("Map3DStreetLife.swift")
        assertTrue("static let busSpacing: Float = 17" in streets)
        assertTrue("Int(length / 9))" in streets)
        assertEquals(17f, Map3DTrafficDensity.BUS_SPACING)
        assertEquals(9f, Map3DTrafficDensity.LEAST_SPACING)
    }

    /** The same table as iOS's `testTheVehiclesOfARoadAtEachDensity`. */
    @Test
    fun theVehiclesOfARoadAtEachDensityAreIOSs() {
        val rows = mutableListOf<String>()
        for (length in listOf(45f, 333f, 2_000f)) {
            for (perHundred in listOf(1.2f, 4f, 11f)) {
                for (buses in listOf(false, true)) {
                    rows += Map3DTrafficDensity.entries.joinToString(" ") { "${it.places(length, perHundred, buses)?.count ?: 0}" }
                }
            }
        }
        assertEquals(ROADS, rows)
        val table = StringsAndWiringTestSources
            .repositoryFile("Tests/GamePresentationStandaloneTests/Map3DStreetRegionalTrafficTests.swift").readText()
        assertTrue("the iOS test holds the same table", ROADS.joinToString(", ") { "\"$it\"" } in table.replace(Regex("""\s+"""), " "))

        assertNull(Map3DTrafficDensity.NONE.places(2_000f, 4f, buses = false))
        assertEquals(25f, Map3DTrafficDensity.NORMAL.places(2_000f, 4f, buses = false)?.spacing)
    }

    /** The device's limit is as before for all but none, whose streets are empty and the player's buses still run. */
    @Test
    fun theDensityAndTheMotionBudget() {
        for (tier in Map3DDeviceTier.entries + null) {
            for (step in Map3DLoadStep.entries) {
                val budget = Map3DMotionBudget(tier = tier, step = step, trainTriangles = 200_000)
                for (routeBuses in listOf(0, 7)) {
                    val normal = budget.limits(routeBuses)
                    for (density in Map3DTrafficDensity.entries) {
                        val limits = budget.limits(routeBuses, density)
                        assertEquals("the people are not traffic", normal.people, limits.people)
                        if (density == Map3DTrafficDensity.NONE) {
                            assertEquals(Map3DStreetLimits(normal.people, vehicles = routeBuses, buses = routeBuses), limits)
                        } else {
                            assertEquals(normal, limits)
                        }
                    }
                }
            }
        }
    }

    @Test
    fun theChoiceIsKeptByName() {
        for (density in Map3DTrafficDensity.entries) assertEquals(density, parseTrafficDensity(trafficDensityToStorageKey(density)))
        for (raw in listOf(null, "", "40", "BUSY", "heavy")) assertEquals("$raw", Map3DTrafficDensity.NORMAL, parseTrafficDensity(raw))

        val prefs = StringsAndWiringTestSources.source("AppPreferences.kt")
        assertTrue("parseTrafficDensity(prefs.getString(KEY_TRAFFIC_DENSITY, null))" in prefs)
        assertTrue("putString(KEY_TRAFFIC_DENSITY, trafficDensityToStorageKey(density))" in prefs)
        assertTrue("const val KEY_TRAFFIC_DENSITY = \"traffic_density_3d\"" in prefs)
    }

    @Test
    fun theSettingIsSaidInThreeLanguages_asOnIOS_andWired() {
        val names = listOf(
            "settings_traffic_density_heading", "traffic_density_none", "traffic_density_sparse", "traffic_density_normal", "traffic_density_busy",
        )
        val expected = mapOf(
            "values" to listOf("Street Traffic", "Off", "Sparse", "Standard", "Heavy"),
            "values-zh-rTW" to listOf("道路車流", "關閉", "稀疏", "標準", "繁忙"),
            "values-ja" to listOf("道路の交通量", "オフ", "少なめ", "標準", "多め"),
        )
        val notes = mutableSetOf<String>()
        for ((folder, words) in expected) {
            val texts = StringsAndWiringTestSources.mainDir().resolve("res/$folder/strings.xml").readText()
            fun text(name: String) = Regex("""<string name="$name">(.*)</string>""").find(texts)?.groupValues?.get(1).orEmpty()
            assertEquals(folder, words, names.map(::text))
            notes += text("settings_traffic_density_sub").also { assertTrue(folder, it.isNotBlank()) }
        }
        assertEquals(3, notes.size)
        // The same words as iOS's.
        val traffic = swift("Map3DTraffic.swift")
        for ((english, chinese) in expected.getValue("values").zip(expected.getValue("values-zh-rTW"))) {
            assertTrue(english, "language.text(\"$english\", \"$chinese\")" in traffic)
        }

        val panels = StringsAndWiringTestSources.source("ui/panels/InteractivePanels.kt")
        assertTrue("TrafficDensitySettingsSection(density = trafficDensity, onChange = onTrafficDensityChange)" in panels)
        val section = StringsAndWiringTestSources.source("ui/panels/TrafficDensitySettings.kt")
        for (name in names + "settings_traffic_density_sub") assertTrue(name, "R.string.$name" in section)
        assertTrue("AlongSegmentedControl(" in section)
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        for (way in listOf(
            "miniMapPrefs?.loadTrafficDensity() ?: Map3DTrafficDensity.NORMAL", "miniMapPrefs?.saveTrafficDensity(density)",
            "onTrafficDensityChange = setTrafficDensity,", "onTrafficDensityChange = onTrafficDensityChange,",
            "trafficDensity = ops.trafficDensity,", "onTrafficDensityChange = ops.onTrafficDensityChange,",
        )) assertTrue(way, way in screen)
    }

    /**
     * Decision 2335: the choice goes to the 3D map, which draws as much traffic
     * at once, and the setting's line no longer says that there is none yet.
     */
    @Test
    fun theMapDrawsTheChosenTraffic_andTheSettingSaysWhere() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val call = screen.substringAfter("FilamentMap3D(\n").substringBefore("\n                    )")
        assertTrue("trafficDensity = trafficDensity," in call)

        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        val effect = map.substringAfter("LaunchedEffect(controller, streetRoads, landmarkBoxes, streetArea, trafficDensity) {").substringBefore("\n    }\n")
        assertTrue("told before anything is worked out", effect.trimStart().startsWith("controller.setTrafficDensity(trafficDensity)"))
        val roads = effect.substringAfter("withContext(Dispatchers.Default) {").substringBefore("\n        }")
        assertTrue("who drives where is worked out off the main thread", "Map3DStreetLifeEngine.Streets(" in roads && "trafficDensity" in roads)
        assertTrue("controller.driveStreets(streets)" in effect)
        assertTrue("Map3DMotionBudget(" in map)
        assertTrue("budget.limits(trafficDensity = density)" in StringsAndWiringTestSources.source("StreetTraffic3D.kt"))

        val notes = mapOf(
            "values" to ("no street traffic yet" to "3D map"), "values-zh-rTW" to ("目前還沒有" to "3D 地圖"), "values-ja" to ("まだ走っていません" to "3D地図"),
        )
        for ((folder, words) in notes) {
            val texts = StringsAndWiringTestSources.mainDir().resolve("res/$folder/strings.xml").readText()
            val note = Regex("""<string name="settings_traffic_density_sub">(.*)</string>""").find(texts)?.groupValues?.get(1).orEmpty()
            assertFalse(folder, words.first in note)
            assertTrue(folder, words.second in note)
        }
    }

    private companion object {
        val ROADS = listOf(
            "0 0 1 1", "0 0 1 1", "0 1 2 3", "0 1 2 2", "0 2 5 5", "0 2 5 5",
            "0 2 4 6", "0 2 4 6", "0 5 13 20", "0 5 13 19", "0 15 37 37", "0 15 37 37",
            "0 10 24 36", "0 10 24 36", "0 32 80 120", "0 32 80 117", "0 88 220 222", "0 88 220 222",
        )
    }
}
