package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DSkylineBeaconsEngine as Beacons
import java.io.File
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2357: the tallest landmarks past the built land, on the same numbers as iOS's
 * `Map3DSkylineBeaconsTests`: its rows ([golden], [goldenAir]) are held here to 1e-4.
 */
class Map3DSkylineBeaconsEngineTest {
    private val swift by lazy { StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DSkylineBeacons.swift").readText() }

    // region The same as iOS

    @Test fun theListAndTheNumbersAreIos() {
        val rows = Regex("""Beacon\("([^"]+)", "([^"]+)", ([\d.]+), ([\d.]+), height: ([\d.]+), floor: ([\d.]+)\)""").findAll(swift).map {
            val (id, map, latitude, longitude, height, floor) = it.destructured
            Beacons.Beacon(id, map, latitude.toDouble(), longitude.toDouble(), height.toFloat(), floor.toFloat())
        }.toList()
        assertEquals(21, rows.size)
        assertEquals(rows, Beacons.catalog)
        assertTrue(Beacons.catalog.all { it.height >= Beacons.LEAST_HEIGHT })
        for (line in listOf(
            "leastHeight: Float = 120", "mostOnAMap = 18", "mostTriangles = 16_000", "clearTo: Float = 1_500", "airScale: Float = 7_250",
            "fadesFrom: Float = 11_000", "farthest: Float = 12_000", "(1_000, 2_500)", "looksTo: Float = 12_500", "mistSlope: Float = 0.03",
        )) assertTrue(line, line in swift)
        assertEquals(listOf(120f, 1_500f, 7_250f, 11_000f, 12_000f, 1_000f, 2_500f, 12_500f, 0.03f), listOf(
            Beacons.LEAST_HEIGHT, Beacons.CLEAR_TO, Beacons.AIR_SCALE, Beacons.FADES_FROM, Beacons.FARTHEST,
            Beacons.OWN_AIR_FROM, Beacons.OWN_AIR_WHOLE, Beacons.LOOKS_TO, Beacons.MIST_SLOPE,
        ))
        assertEquals(18, Beacons.MOST_ON_A_MAP)
        assertEquals(16_000, Beacons.MOST_TRIANGLES)
        assertEquals(null, Beacons.beacon("grandHotel"))
        val packs = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/AndroidScene3DRegionalPacks.swift").readText()
        assertTrue("static let skylinePrefix = \"${Beacons.MESH_PREFIX}\"" in packs)
    }

    private class Golden(
        val latitude: Double, val longitude: Double, val to: String, val eyeHeight: Float, val fogFar: Float,
        val x: Double, val z: Double, val away: Double, val bearing: Double, val clarity: Float, val fog: Float, val shows: Boolean,
    )

    private val golden = listOf(
        Golden(GRAND_HOTEL_LATITUDE, GRAND_HOTEL_LONGITUDE, "taipei101", 60f, 1f, 3860.738261, 4965.792145, 6290.023175, 142.136122, 0.5164934f, 0.6174123f, true),
        Golden(GRAND_HOTEL_LATITUDE, GRAND_HOTEL_LONGITUDE, "taipei101", 60f, 0.76f, 3860.738261, 4965.792145, 6290.023175, 142.136122, 0.27385333f, 0.79714566f, true),
        Golden(GRAND_HOTEL_LATITUDE, GRAND_HOTEL_LONGITUDE, "shinKongLifeTower", 60f, 0.84f, -1104.289384, 3625.926762, 3790.356174, 196.938308, 0.5862293f, 0.5657561f, true),
        Golden(25.033946307135494, 121.56455513294843, "taipei101", 60f, 1f, 0.000000, 0.000000, 0.000000, 0.000000, 1.0f, 0.9f, true),
        Golden(22.2937, 114.1688, "hk-landmark-two-ifc", 20f, 1f, -980.514618, 935.335631, 1355.087325, 226.350881, 1.0f, 0.80928105f, true),
        Golden(22.2937, 114.1688, "hk-landmark-nina-tower", 20f, 1f, -5772.623721, -8317.473920, 10124.404034, 325.237972, 0.30435118f, 0.77455467f, true),
        Golden(35.6812, 139.7671, "jp-landmark-tokyo-skytree", 40f, 1f, 3945.493136, -3215.733975, 5089.976531, 50.818595, 0.6094678f, 0.5485424f, true),
        Golden(34.7025, 135.4959, "kansai-abeno-harukas", 40f, 0.76f, 1694.746605, 6315.906284, 6539.330107, 164.979649, 0.19514553f, 0.85544777f, true),
        Golden(66.5039, 25.7294, "taipei101", 40f, 1f, 4253316.982998, 2845117.751654, 5117167.222071, 123.779253, 0.0f, 0.9f, false),
    )

    @Test fun goldenPoints() {
        for (row in golden) {
            val beacon = Beacons.beacon(row.to)!!
            val way = Beacons.offset(row.latitude, row.longitude, beacon.latitude, beacon.longitude)
            val away = hypot(way.x, way.z)
            val visibility = Beacons.visibility(row.fogFar)
            assertEquals(row.to, row.x, way.x, 1e-4)
            assertEquals(row.to, row.z, way.z, 1e-4)
            assertEquals(row.to, row.away, away, 1e-4)
            assertEquals(row.to, row.bearing, Beacons.bearing(way.x, way.z), 1e-4)
            assertEquals(row.to, row.clarity, Beacons.clarity(away.toFloat(), visibility), 1e-4f)
            assertEquals(row.to, row.fog, Beacons.fog(0.9f, away.toFloat(), -0.01f, visibility), 1e-4f)
            assertEquals(row.to, row.shows, Beacons.shows(away.toFloat(), row.eyeHeight, beacon.floor, beacon.height, visibility))
        }
    }

    /** Distance, the ray's slope, the fog's end; then clarity, overMist, and the fog over a land of 0.95. */
    internal val goldenAir = listOf(
        floatArrayOf(0f, 0.02f, 1f, 1.000000f, 1.000000f, 0.950000f),
        floatArrayOf(0f, -0.012f, 0.84f, 1.000000f, 0.648000f, 0.950000f),
        floatArrayOf(0f, 0f, 0.76f, 1.000000f, 1.000000f, 0.950000f),
        floatArrayOf(900f, 0.02f, 1f, 1.000000f, 1.000000f, 0.950000f),
        floatArrayOf(900f, -0.012f, 0.84f, 1.000000f, 0.648000f, 0.950000f),
        floatArrayOf(900f, 0f, 0.76f, 0.992008f, 1.000000f, 0.950000f),
        floatArrayOf(1700f, 0.02f, 1f, 0.972791f, 1.000000f, 0.534676f),
        floatArrayOf(1700f, -0.012f, 0.84f, 0.882126f, 0.648000f, 0.715233f),
        floatArrayOf(1700f, 0f, 0.76f, 0.819498f, 1.000000f, 0.603669f),
        floatArrayOf(2600f, 0.02f, 1f, 0.859225f, 1.000000f, 0.140775f),
        floatArrayOf(2600f, -0.012f, 0.84f, 0.739817f, 0.648000f, 0.520599f),
        floatArrayOf(2600f, 0f, 0.76f, 0.661011f, 1.000000f, 0.338989f),
        floatArrayOf(3000f, 0.02f, 1f, 0.813104f, 1.000000f, 0.186896f),
        floatArrayOf(3000f, -0.012f, 0.84f, 0.684173f, 0.648000f, 0.556656f),
        floatArrayOf(3000f, 0f, 0.76f, 0.600793f, 1.000000f, 0.399207f),
        floatArrayOf(4400f, 0.02f, 1f, 0.670320f, 1.000000f, 0.329680f),
        floatArrayOf(4400f, -0.012f, 0.84f, 0.520369f, 0.648000f, 0.662801f),
        floatArrayOf(4400f, 0f, 0.76f, 0.430063f, 1.000000f, 0.569937f),
        floatArrayOf(6290f, 0.02f, 1f, 0.516495f, 1.000000f, 0.483505f),
        floatArrayOf(6290f, -0.012f, 0.84f, 0.359631f, 0.648000f, 0.766959f),
        floatArrayOf(6290f, 0f, 0.76f, 0.273855f, 1.000000f, 0.726145f),
        floatArrayOf(8000f, 0.02f, 1f, 0.407974f, 1.000000f, 0.592026f),
        floatArrayOf(8000f, -0.012f, 0.84f, 0.189138f, 0.648000f, 0.877438f),
        floatArrayOf(8000f, 0f, 0.76f, 0.000000f, 1.000000f, 0.950000f),
        floatArrayOf(10000f, 0.02f, 1f, 0.309619f, 1.000000f, 0.690381f),
        floatArrayOf(10000f, -0.012f, 0.84f, 0.000000f, 0.648000f, 0.950000f),
        floatArrayOf(10000f, 0f, 0.76f, 0.000000f, 1.000000f, 0.950000f),
        floatArrayOf(11500f, 0.02f, 1f, 0.125876f, 1.000000f, 0.874124f),
        floatArrayOf(11500f, -0.012f, 0.84f, 0.000000f, 0.648000f, 0.950000f),
        floatArrayOf(11500f, 0f, 0.76f, 0.000000f, 1.000000f, 0.950000f),
        floatArrayOf(12000f, 0.02f, 1f, 0.000000f, 1.000000f, 0.950000f),
        floatArrayOf(12000f, -0.012f, 0.84f, 0.000000f, 0.648000f, 0.950000f),
        floatArrayOf(12000f, 0f, 0.76f, 0.000000f, 1.000000f, 0.950000f),
    )

    @Test fun goldenAirToWhereNothingIsLeft() {
        for ((row, values) in goldenAir.withIndex()) {
            val visibility = Beacons.visibility(values[2])
            assertEquals("$row", values[3], Beacons.clarity(values[0], visibility), 1e-4f)
            assertEquals("$row", values[4], Beacons.overMist(values[1]), 1e-4f)
            assertEquals("$row", values[5], Beacons.fog(0.95f, values[0], values[1], visibility), 1e-4f)
        }
    }

    @Test fun taipei101FromTheGrandHotel() {
        val tower = Beacons.beacon("taipei101")!!
        val way = Beacons.offset(GRAND_HOTEL_LATITUDE, GRAND_HOTEL_LONGITUDE, tower.latitude, tower.longitude)
        assertTrue("to the south-east: z grows southward", way.x > 0 && way.z > 0)
        assertEquals(6_290.0, hypot(way.x, way.z), 15.0)
        assertTrue(Beacons.clarity(hypot(way.x, way.z).toFloat()) in 0.35f..0.65f)
        // As the frame draws it: from the land round the hotel, the tower far past it.
        val placed = Beacons.Placed(tower.id, way.x, way.z, tower.floor, tower.height, 6_000)
        val clear = 1 - Beacons.haze(placed, land(), 0.0, 60.0, 0.0, 1f)
        assertTrue("$clear", clear in 0.35f..0.65f)
        fun looking(x: Double, z: Double) =
            Beacons.drawn(listOf(placed), 0.0, 60.0, 0.0, 1f, { Beacons.isAhead(it.x, it.z, 0.0, 0.0, x, z) }) { false }
        assertEquals("looking south-east", listOf(0), looking(300.0, 380.0))
        assertEquals("looking away from it", emptyList<Int>(), looking(-300.0, -380.0))
        // The land's own fades would have taken it whole.
        assertTrue(Beacons.landFog(land(), way.x, way.z, 6_290f, 6_293f, 200f, 60f) > 0.99f)
    }

    // endregion
    // region What is not a number, and nothing at all

    @Test fun noNumberAndNoLandmarkIsSafe() {
        for (bad in listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)) {
            assertEquals(0f, Beacons.clarity(bad), 0f)
            assertEquals(0f, Beacons.clarity(5_000f, bad), 0f)
            assertEquals(0f, Beacons.overMist(bad), 0f)
            assertFalse(Beacons.shows(bad, 10f, 0f, 500f))
            assertFalse(Beacons.shows(5_000f, bad, 0f, 500f))
            assertEquals(1f, Beacons.visibility(bad), 0f)
            assertTrue(Beacons.edge(bad, 0.0, 0.0).reach.isFinite())
        }
        assertEquals(0f, Beacons.clarity(5_000f, 0f), 0f)
        assertEquals(0f, Beacons.clarity(5_000f, -1f), 0f)
        assertEquals(1f, Beacons.clarity(-5f), 0f)
        assertTrue(Beacons.shows(0f, 508f, 0f, 508f))
        assertEquals(0.0, Beacons.bearing(0.0, 0.0), 0.0)
        assertEquals(0.0, Beacons.bearing(Double.NaN, 1.0), 0.0)
        assertTrue(Beacons.offset(95.0, 0.0, -95.0, 0.0).z.isFinite())
        assertEquals(emptyList<Int>(), draw(emptyList()))
        assertEquals(emptyList<Int>(), draw(listOf(tower(-5_000.0)), visibility = 0f))
        assertEquals(emptyList<Int>(), draw(listOf(tower(-5_000.0)), visibility = Float.NaN))
        // The eye on the very middle of one, and on land not built yet.
        assertTrue(Beacons.haze(tower(0.0), land(), 0.0, 250.0, 0.0, 1f).isFinite())
        assertTrue(Beacons.haze(tower(-5_000.0), land(reach = 0f), 0.0, 60.0, 0.0, 1f) in 0f..1f)
    }

    @Test fun theWeatherIsIos() {
        val weather = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DWeather.swift").readText()
        assertTrue("fogNear: 0.84, fogFar: ${Beacons.RAIN_FOG_FAR})" in weather)
        assertTrue("fogNear: 0.9, fogFar: ${Beacons.SNOW_FOG_FAR})" in weather)
        assertEquals(1f, Beacons.fogFar(0f, isSnow = false, daylight = 1f), 0f)
        assertEquals(0.76f, Beacons.fogFar(1f, isSnow = false, daylight = 1f), 1e-6f)
        assertEquals(0.84f, Beacons.fogFar(1f, isSnow = true, daylight = 1f), 1e-6f)
        assertEquals(1 - 0.24f * 0.45f, Beacons.fogFar(1f, isSnow = false, daylight = 0f), 1e-6f)
        val streets = NightStreets3D()
        streets.step(falls = false, second = 0, isPaused = false, elapsed = 0f)
        assertEquals(1f, streets.visibility(1f), 0f)
        val wet = NightStreets3D()
        wet.step(falls = true, second = 0, isPaused = false, elapsed = 0f)
        assertEquals(0.5776f, wet.visibility(1f), 1e-5f)
        assertTrue(wet.visibility(0f) > wet.visibility(1f))
    }

    // endregion
    // region Which are drawn

    private fun tower(z: Double, x: Double = 0.0, triangles: Int = 12) = Beacons.Placed("taipei101", x, z, 0f, 500f, triangles)

    private fun land(reach: Float = Map3DEdgeFade.BUILT_REACH) = Beacons.Land(0.0, 0.0, reach, 2_600f, 6_200f, 1f, 0.92f)

    /** Looking north from 60 m up. */
    private fun draw(all: List<Beacons.Placed>, visibility: Float = 1f, isDrawn: (Beacons.Placed) -> Boolean = { false }) =
        Beacons.drawn(all, 0.0, 60.0, 0.0, visibility, { Beacons.isAhead(it.x, it.z, 0.0, 0.0, 0.0, -300.0) }, isDrawn)

    @Test fun theLandOrTheLayerNeverBothAndNeverNeither() {
        var metres = 2_000.0
        while (metres <= 11_000) {
            for (held in listOf(true, false)) {
                assertEquals("$metres $held", 1, draw(listOf(tower(-metres))) { held }.size + if (held) 1 else 0)
            }
            metres += 100
        }
    }

    @Test fun onlyWhatIsAheadWithinTheBudget() {
        assertEquals(emptyList<Int>(), draw(listOf(tower(5_000.0))))
        assertEquals(emptyList<Int>(), draw(listOf(tower(-12_501.0))))
        assertEquals(listOf(1, 0), draw(listOf(tower(-8_000.0), tower(-5_000.0, 100.0))))
        assertEquals(Beacons.MOST_ON_A_MAP, draw(List(30) { tower(-4_000.0 - it * 100) }).size)
        assertEquals(listOf(0, 1, 2), draw(List(6) { tower(-4_000.0 - it * 100, triangles = 4_500) }))
    }

    // endregion
    // region The haze in the material

    /** The sum `map3d_vertex.mat` works out for `edgeFade`, for a point far enough from the eye. */
    private fun shown(edge: Beacons.Edge, x: Double, z: Double) =
        Map3DEdgeFade.amount(max(abs(x - edge.x), abs(z - edge.z)).toFloat(), edge.reach, 5_000f, 0.02f)

    @Test fun theMaterialDissolvesAllOfOneAlike() {
        for (x in listOf(-90_000.0, -4_000.0, 0.0, 5_080.0, 60_000.0)) for (step in 0..100) {
            val amount = step / 100f
            val edge = Beacons.edge(amount, x, -3_000.0)
            assertEquals("$x $amount", amount, shown(edge, x, -3_000.0), 0.002f)
            // From one side of a wide landmark to the other.
            for (off in listOf(-75.0, 75.0)) assertEquals("$x $amount $off", amount, shown(edge, x + off, -3_000.0 + off), 0.02f)
            assertTrue("$x", abs(edge.x) <= max(abs(x), 32_768.0) && edge.reach < 65_504f)
        }
    }

    @Test fun theHazeComesOnEvenly() {
        var was = Beacons.haze(tower(-300.0), land(), 0.0, 60.0, 0.0, 1f)
        assertTrue("near the eye it is as it was: $was", was < 0.01f)
        var metres = 300.0
        while (metres <= 12_600) {
            val now = Beacons.haze(tower(-metres), land(), 0.0, 60.0, 0.0, 1f)
            assertTrue("$metres: $was to $now", now in 0f..1f && abs(now - was) < 0.02f)
            was = now
            metres += 25
        }
        assertEquals("nothing is left", 1f, was, 1e-5f)
        // Rain takes more of it, and from high up, over the haze, what is far is gone.
        val dry = Beacons.haze(tower(-6_290.0), land(), 0.0, 60.0, 0.0, 1f)
        assertTrue(Beacons.haze(tower(-6_290.0), land(), 0.0, 60.0, 0.0, 0.5776f) > dry + 0.15f)
        assertEquals(1f, Beacons.haze(tower(-8_000.0), land(), 0.0, 2_000.0, 0.0, 1f), 1e-5f)
    }

    // endregion
    // region The packs

    @Test fun theBundledMeshComesApartWhole() {
        val mesh = Scene3DAsset.loadPack(File(StringsAndWiringTestSources.mainDir(), "assets/${Scene3DAsset.TAIPEI_PACK_PATH}"))
            .getValue("taipei_landmarks")
        val apart = Beacons.bundled(mesh)
        assertEquals(listOf("shinKongLifeTower", "taipei101"), apart.parts.map { it.beacon.id })
        assertEquals(listOf(3_426, 6_000), apart.parts.map { it.placed.triangles })
        // Every triangle once.
        val runs = (apart.parts.map { it.run } + apart.rest).sortedBy { it.offset }
        assertEquals(0, runs.first().offset)
        for ((one, next) in runs.zipWithNext()) assertEquals(one.offset + one.count, next.offset)
        assertEquals(mesh.indexCount, runs.last().offset + runs.last().count)
        assertEquals(3, apart.rest.size)
        val tower = apart.parts.last()
        assertEquals(514f, tower.high[1], 0.1f)
        assertTrue(tower.high[0] - tower.low[0] in 40f..160f)
        assertTrue("the two are within a frame's triangles", apart.parts.sumOf { it.placed.triangles } < Beacons.MOST_TRIANGLES)
    }

    private fun packOf(vararg meshes: Pair<String, Int>): RegionalLandmarkPack {
        val anchors = listOf("hk-landmark-central-plaza", "hk-kai-tak-stadium").map { RegionalLandmarkAnchor(it, 22.28, 114.17, 0f) }
        return RegionalLandmarkPack(RegionalM3daPack.HONG_KONG, RegionalPackSource.OnDisk(RegionalM3daPack.HONG_KONG, File("none")), anchors, meshes.toMap())
    }

    @Test fun aPackGivesTheFarModelsItHas() {
        assertEquals(listOf("hk-landmark-central-plaza"), packOf("hk-landmark-central-plaza" to 5_794, "skyline-hk-landmark-central-plaza" to 2_474).skyline.map { it.name })
        assertEquals("a pack from before", emptyList<String>(), packOf("hk-landmark-central-plaza" to 5_794).skyline.map { it.name })
        assertEquals("a map with none", emptyList<String>(), packOf("hk-kai-tak-stadium" to 900).skyline.map { it.name })
    }

    @Test fun theMapDrawsThem() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        for (line in listOf(
            "controller.standSkyline(landmarkFrame, meshes)",
            "skylineVisibility = nightStreets.visibility(daylight)",
            "fun isHeld(one: Map3DSkylineBeaconsEngine.Placed) = one.id in regionalLandmarks ||",
            ".fog(landmark.haze == null)",
            "inst.setParameter(\"edgeFade\", edge.x, edge.z, edge.reach, skyShown)",
        )) assertTrue(line, line in map)
        assertTrue("the far plane holds them", Map3DShaderContract.CAMERA_FAR > Beacons.LOOKS_TO)
    }

    // endregion

    private companion object {
        const val GRAND_HOTEL_LATITUDE = 25.0785629
        const val GRAND_HOTEL_LONGITUDE = 121.5262637
    }
}
