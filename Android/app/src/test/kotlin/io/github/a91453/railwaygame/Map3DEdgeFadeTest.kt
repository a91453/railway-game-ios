package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 1918: the last fifth of the built land dissolves into the sky, wherever its edge shows. */
class Map3DEdgeFadeTest {
    private val material: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText()
    }
    private val viewports = listOf(1080 to 2400, 2400 to 1080, 1800 to 2200)

    /** A camera looking at (0, 0) with the built land's middle [offsetX], [offsetZ] away. */
    private class Shot(val pitch: Double, val distance: Double, val viewport: Pair<Int, Int>, val offsetX: Double, val offsetZ: Double) {
        val view = CameraOrbitalState(0.0, 0.0, 0.0, 0.0, pitch, distance, viewport.first, viewport.second)
        val eyeY = distance * sin(Math.toRadians(pitch))
        val eyeZ = distance * cos(Math.toRadians(pitch))
        val reach = Map3DEdgeFade.reach(max(abs(offsetX), abs(offsetZ)).toFloat())

        fun shows(x: Double, z: Double): Boolean {
            val at = projectWorldPointToScreen(x, 0.0, z, view) ?: return false
            return at.x in 0f..viewport.first.toFloat() && at.y in 0f..viewport.second.toFloat()
        }

        fun fade(x: Double, z: Double): Float {
            val fromEye = sqrt(x * x + eyeY * eyeY + (z - eyeZ) * (z - eyeZ))
            val fromMiddle = max(abs(x - offsetX), abs(z - offsetZ))
            return Map3DEdgeFade.amount(fromMiddle.toFloat(), reach, fromEye.toFloat(), (-eyeY / fromEye).toFloat())
        }

        /** `horizonFade`'s share there, which was all there was before (the material's sum with the controller's numbers). */
        fun before(x: Double, z: Double): Float {
            val along = sqrt(x * x + (z - eyeZ) * (z - eyeZ))
            val inner = max(2_600.0, eyeZ + 1_400.0)
            fun step(lo: Double, hi: Double, v: Double): Double { val t = ((v - lo) / (hi - lo)).coerceIn(0.0, 1.0); return t * t * (3 - 2 * t) }
            val slope = eyeY / sqrt(along * along + eyeY * eyeY)
            return (step(inner, inner + 3_600.0, along) * max(1 - step(0.06, 0.30, slope), 1 - step(20.0, 45.0, pitch))).toFloat()
        }

        /** Points of the square `share` of [Map3DEdgeFade.BUILT_REACH] each way from the middle. */
        fun square(share: Double): List<Pair<Double, Double>> {
            val r = Map3DEdgeFade.BUILT_REACH * share
            return (-50..50).flatMap { i ->
                val t = i / 50.0 * r
                listOf(t to -r, t to r, -r to t, r to t)
            }.map { (x, z) -> x + offsetX to z + offsetZ }
        }
    }

    private fun shots(pitches: List<Double>, offsets: List<Pair<Double, Double>>) = pitches.flatMap { pitch ->
        listOf(110.0, 580.0, 1_200.0, 2_200.0, 3_500.0, 5_200.0).flatMap { distance ->
            viewports.flatMap { viewport -> offsets.map { (x, z) -> Shot(pitch, distance, viewport, x, z) } }
        }
    }

    /** As far as the camera may be from the middle of the land before the next is asked for (CorridorRequest3D). */
    private val offsets = listOf(0.0 to 0.0, 0.0 to 2_500.0, 0.0 to -2_500.0, 2_500.0 to 0.0, 1_700.0 to 1_700.0)

    @Test fun whereverTheEdgeShowsInALeaningView_itIsTheSkys() {
        var shown = 0
        var worst = 1f
        val pitches = listOf(10.0, 12.0, 24.0, 35.0, 45.0, 55.0, 64.0)
        // Over the middle from any distance; as far off it as the camera may go, from as far as a lean shows
        // (from 3.5 km and farther the edge can then lie almost straight below, where nothing fades).
        val views = shots(pitches, listOf(0.0 to 0.0)) +
            shots(pitches, offsets).filter { it.distance <= Map3DTilt.LEAN_GONE_FROM }
        for (shot in views) {
            for ((x, z) in shot.square(1.0)) if (shot.shows(x, z)) {
                shown += 1
                worst = minOf(worst, shot.fade(x, z))
            }
        }
        assertTrue("the edge is on the screen in these views", shown > 1_000)
        assertTrue("$worst", worst > 0.99f)
    }

    /** Decision 1973: pinched far out over the middle of the land, the plan shows no edge, or one that is the sky's. */
    @Test fun overThePlan_noHardEdgeShows() {
        for (orbit in listOf(12.0, 27.0, 64.0, 80.0)) for (distance in 2_400..5_200 step 200) for (viewport in viewports) {
            val shot = Shot(Map3DTilt(orbit).pitchDeg(distance.toDouble()), distance.toDouble(), viewport, 0.0, 0.0)
            for ((x, z) in shot.square(1.0)) if (shot.shows(x, z)) {
                assertTrue("$orbit at $distance in $viewport: ${shot.fade(x, z)}", shot.fade(x, z) > 0.95f)
            }
        }
    }

    @Test fun fromHighUp_theEdgeWasLeftWithItsOwnColour() {
        val shot = Shot(45.0, 5_200.0, 1080 to 2400, 0.0, 0.0)
        val ahead = 0.0 to -Map3DEdgeFade.BUILT_REACH.toDouble()
        assertTrue(shot.shows(ahead.first, ahead.second))
        assertEquals(0f, shot.before(ahead.first, ahead.second), 0.01f)
        assertEquals(1f, shot.fade(ahead.first, ahead.second), 0.001f)
    }

    @Test fun theMiddleOfTheLand_whatIsNear_andTheViewStraightDown_areAsBefore() {
        for (shot in shots(listOf(10.0, 27.0, 45.0, 64.0, 80.0), offsets)) {
            for (share in listOf(0.0, 0.3, 0.6, 0.79)) for ((x, z) in shot.square(share)) assertEquals(0f, shot.fade(x, z), 0f)
        }
        // What the camera looks at, however far it is from the middle.
        for (offset in 0..6_000 step 100) {
            val reach = Map3DEdgeFade.reach(offset.toFloat())
            assertEquals(0f, Map3DEdgeFade.amount(offset.toFloat(), reach, 5_000f, 0f), 0f)
        }
        assertEquals(0f, Map3DEdgeFade.amount(9_000f, 4_980f, 800f, 0f), 0f)
        assertEquals(1f, Map3DEdgeFade.amount(9_000f, 4_980f, 1_700f, 0f), 0f)
        assertEquals(0f, Map3DEdgeFade.amount(9_000f, 4_980f, 5_000f, -0.90f), 0f)
        assertEquals(1f, Map3DEdgeFade.amount(9_000f, 4_980f, 5_000f, -0.70f), 0f)
    }

    @Test fun itGrowsEvenly_andBadNumbersAreNoFade() {
        var last = 0f
        for (metres in 3_900..5_000 step 10) {
            val fade = Map3DEdgeFade.amount(metres.toFloat(), 4_980f, 6_000f, -0.3f)
            assertTrue(fade >= last && fade - last < 0.02f)
            last = fade
        }
        assertEquals(1f, last, 0f)
        for (bad in listOf(Float.NaN, Float.POSITIVE_INFINITY)) {
            assertEquals(0f, Map3DEdgeFade.amount(bad, 4_980f, 5_000f, 0f), 0f)
            assertEquals(0f, Map3DEdgeFade.amount(9_000f, bad, 5_000f, 0f), 0f)
            assertEquals(0f, Map3DEdgeFade.amount(9_000f, 4_980f, bad, 0f), 0f)
            assertEquals(0f, Map3DEdgeFade.amount(9_000f, 4_980f, 5_000f, bad), 0f)
            assertEquals(0f, Map3DEdgeFade.reach(bad), 0f)
            assertEquals(1f, Map3DEdgeFade.skyShown(bad, 1f), 0f)
            assertEquals(1f, Map3DEdgeFade.fogScale(1f, bad), 0f)
        }
        assertEquals("no land yet", 0f, Map3DEdgeFade.amount(9_000f, 0f, 5_000f, 0f), 0f)
        assertEquals(1f, Map3DEdgeFade.fogScale(1f, 0f), 0f)
    }

    /**
     * The colour a pixel of the edge ends as, the material's and then Filament's
     * fog's (`surface_fog.fs`: its colour times the scene light's luminance), is
     * the colour the sky's cubemap shows at the horizon, at every hour.
     */
    @Test fun atMorningNoonDuskAndNight_theEdgeIsTheColourTheSkyShows() {
        class Hour(val name: String, val horizon: SkyRgb, val zenith: SkyRgb, val sunGlow: Float, val luminance: Float)
        // Brightness from the controller's: up to 30,000 lux by day, 36% of a twentieth of it in the dark, times the exposure.
        val exposure = SkyboxGradientBuilder.filamentExposure(16f, 1f / 125f, 100f)
        val hours = listOf(
            Hour("morning", SkyRgb(0.95f, 0.80f, 0.68f), SkyRgb(0.45f, 0.58f, 0.80f), 0.7f, 18_000f * exposure),
            Hour("noon", SkyRgb(0.85f, 0.92f, 0.97f), SkyRgb(0.42f, 0.62f, 0.88f), 0.6f, 30_000f * exposure),
            Hour("dusk", SkyRgb(0.93f, 0.62f, 0.45f), SkyRgb(0.30f, 0.34f, 0.56f), 0.9f, 9_000f * exposure),
            Hour("night", SkyRgb(0.12f, 0.15f, 0.25f), SkyRgb(0.04f, 0.06f, 0.13f), 0f, 1_500f * 0.36f * exposure),
        )
        for (hour in hours) {
            val ground = SkyRgb(hour.horizon.r * 0.5f, hour.horizon.g * 0.5f, hour.horizon.b * 0.5f)
            val scale = SkyboxGradientBuilder.fitLinearScale(hour.zenith, hour.horizon, ground, hour.sunGlow, hour.luminance)
            val shown = Map3DEdgeFade.skyShown(scale, hour.luminance)
            val fogScale = Map3DEdgeFade.fogScale(shown, hour.luminance)
            for (channel in listOf(hour.horizon.r, hour.horizon.g, hour.horizon.b)) {
                val linear = SkyboxGradientBuilder.srgbToLinear(channel)
                val sky = linear * scale * hour.luminance
                val edge = linear * shown
                for (opacity in listOf(0f, 0.2f, 0.96f)) {
                    val seen = edge * (1 - opacity) + linear * fogScale * hour.luminance * opacity
                    assertEquals("${hour.name} under $opacity of fog", sky, seen, 1e-4f)
                }
            }
        }
        // The fog alone was far darker than the night sky.
        assertTrue(hours.last().luminance < 0.05f)
    }

    @Test fun theMaterialSumsTheSame_andTheReachIsWhatGameCoreBuilds() {
        assertTrue(material.contains("const float EDGE_START = 0.80;"))
        assertTrue(material.contains("const vec2 EDGE_EYE = vec2(800.0, 1700.0);"))
        assertTrue(material.contains("const vec2 EDGE_SLOPE = vec2(0.72, 0.86);"))
        assertEquals(
            listOf(0.80f, 800f, 1_700f, 0.72f, 0.86f),
            listOf(Map3DEdgeFade.START_SHARE, Map3DEdgeFade.EYE_NEAR, Map3DEdgeFade.EYE_FAR, Map3DEdgeFade.SLOPE_WHOLE, Map3DEdgeFade.SLOPE_NONE),
        )
        val fade = material.substring(material.indexOf("vec4 builtLand = materialParams.edgeFade;"), material.indexOf("material.baseColor = vec4(lin, 1.0);"))
        for (sum in listOf(
            "if (builtLand.z > 0.0) {",
            "highp vec2 fromMiddle = abs(userAt.xz - builtLand.xy);",
            "smoothstep(builtLand.z * EDGE_START, builtLand.z, max(fromMiddle.x, fromMiddle.y))",
            "smoothstep(EDGE_EYE.x, EDGE_EYE.y, length(getWorldCameraPosition() - wp))",
            "(1.0 - smoothstep(EDGE_SLOPE.x, EDGE_SLOPE.y, abs(toEye.y)))",
            "lin *= 1.0 - edge;",
            "emissive = mix(emissive, materialParams.skyHorizon * builtLand.w, edge);",
            "refl *= 1.0 - edge;",
        )) assertTrue(sum, fade.contains(sum))
        assertFalse(fade.contains("texture(") || fade.contains("discard"))
        assertEquals(4_980f, Map3DEdgeFade.BUILT_REACH, 0f)
        // Until the next land is asked for, the reach is the built land's own.
        assertEquals(Map3DEdgeFade.BUILT_REACH, Map3DEdgeFade.reach(2_500f), 0.5f)
        assertEquals(Map3DEdgeFade.BUILT_REACH, Map3DEdgeFade.reach(0f), 0f)
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains("""inst.setParameter("edgeFade", lastCorridorCenterX, lastCorridorCenterZ, reach, skyShown)"""))
        assertTrue(map.contains("Map3DEdgeFade.fogScale(skyShown, ambientLux * skyExposure)"))
        // The sky is worked out before what fades into it.
        assertTrue(map.indexOf("        updateSky(\n") < map.indexOf("        updateParams(matCity)"))
    }
}
