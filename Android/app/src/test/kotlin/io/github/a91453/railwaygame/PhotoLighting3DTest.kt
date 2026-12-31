package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2325: the light a photo is taken in is GameCore's own for that hour, and the game's is never written. */
class PhotoLighting3DTest {
    /** What `Scene3DLighting.computeFloats` answered, compiled as it is with Swift 6.4, by hour. */
    private val swift = mapOf(
        0f to "0.18814,0.94072,0.28222,1.00000,0.09976,0.13051,0.13553,1.00000,0.27221,0.28676,0.29162,0.00000,0.17588,0.19353,0.19824,1.00000,0.08627,0.21569,0.25882,0.75000,0.02353,0.07843,0.10980,-68.62937,0.84000,0.94000,1.14000,1.00000,0.00000,0.00000,0.00000,0.00000",
        3.25f to "0.18814,0.94072,0.28222,1.00000,0.13443,0.12276,0.10698,1.00000,0.27851,0.29078,0.29649,3.25000,0.18276,0.19774,0.20359,1.00000,0.14235,0.25137,0.30216,0.75000,0.04392,0.09882,0.14549,-43.17111,0.84000,0.94000,1.14000,1.00000,0.00000,0.00000,0.00000,0.00000",
        6f + 1f / 3f to "0.95933,0.26792,0.08887,0.59111,0.17027,0.12442,0.09319,0.42222,0.49732,0.47347,0.45649,6.33333,0.32154,0.30840,0.29853,1.00000,0.85577,0.70283,0.59390,0.97222,0.39303,0.48976,0.64227,5.74089,1.06152,0.98462,0.89233,0.20689,0.99521,0.72723,0.54466,0.57778",
        7.5f to "0.89029,0.42408,0.16595,0.16333,0.33033,0.27506,0.22194,0.11667,0.60977,0.59773,0.58421,7.50000,0.40832,0.39292,0.37555,1.86667,0.90980,0.84575,0.77386,1.13333,0.49542,0.62876,0.79346,25.09276,1.00000,1.00000,1.00000,0.05717,1.00000,0.83268,0.67190,0.88333",
        12f to "0.00000,0.93124,0.36440,0.00000,0.46592,0.44034,0.40197,0.00000,0.69888,0.70659,0.70830,12.00000,0.48191,0.46592,0.44536,2.60000,0.86667,0.90196,0.90980,1.30000,0.47059,0.64706,0.83922,68.62937,1.00000,1.00000,1.00000,0.00000,1.00000,0.94510,0.86275,1.00000",
        14.75f to "-0.57901,0.75926,0.29710,0.00000,0.50112,0.39640,0.27793,0.00000,0.67118,0.65250,0.62756,14.75000,0.47639,0.44282,0.41255,2.79643,0.93754,0.84650,0.72493,1.22143,0.51373,0.65938,0.81765,49.39937,1.00000,1.00000,1.00000,0.00000,1.00000,0.79104,0.55462,1.00000",
        17f + 35f / 60f to "-0.97474,0.21052,0.07456,0.23567,0.31161,0.21528,0.14440,0.16833,0.54246,0.50327,0.47421,17.58333,0.35646,0.32484,0.30658,1.77083,0.95490,0.71732,0.54118,1.00000,0.49281,0.55490,0.69739,7.16974,1.04825,0.98794,0.91556,0.08248,1.00000,0.69085,0.46340,0.83167",
        18.25f to "-0.14075,0.95072,0.27625,0.77700,0.12430,0.07872,0.05825,0.55500,0.50718,0.46179,0.44429,18.25000,0.30342,0.29516,0.30301,0.73750,0.87647,0.58922,0.47843,1.00000,0.29412,0.35098,0.50392,-4.30865,0.96114,0.97002,1.01243,0.66303,0.00481,0.00305,0.00225,0.44500",
        20f to "0.18814,0.94072,0.28222,1.00000,0.09976,0.13051,0.13553,1.00000,0.27574,0.29029,0.29559,20.00000,0.17765,0.19529,0.20059,1.00000,0.11765,0.24706,0.29412,0.75000,0.03922,0.09412,0.14118,-32.72555,0.84000,0.94000,1.14000,1.00000,0.00000,0.00000,0.00000,0.00000",
        23.5f to "0.18814,0.94072,0.28222,1.00000,0.09976,0.13051,0.13553,1.00000,0.27265,0.28721,0.29211,23.50000,0.17610,0.19375,0.19853,1.00000,0.09020,0.21961,0.26324,0.75000,0.02549,0.08039,0.11373,-67.81895,0.84000,0.94000,1.14000,1.00000,0.00000,0.00000,0.00000,0.00000",
    ).mapValues { (_, row) -> row.split(",").map { it.toFloat() } }

    @Test
    fun everyHourIsGameCoresOwnLight() {
        for ((hour, wanted) in swift) {
            val light = PhotoLighting3D.floats(hour)
            assertEquals(32, light.size)
            for (i in wanted.indices) {
                // The sun's height is in degrees, the rest near 1.
                assertEquals("$hour h, number $i", wanted[i], light[i], if (i == 23) 2e-3f else 3e-5f)
            }
        }
    }

    @Test
    fun theSwiftItIsReckonedByIsUnchanged() {
        val source = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreC/Scene3D.swift").readText()
        val code = source.substringAfter("public enum Scene3DLighting {").substringBefore("/// Time of day in simulation seconds since midnight")
        assertEquals("Scene3DLighting changed: bring PhotoLighting3D after it", LOCK, PhotoPassportQuestions.lock(code))
    }

    @Test
    fun theFiveLightsAreFiveHours_andLiveIsNone() {
        assertEquals(null, PhotoLighting3D.hour(PhotoLightingOverride.FOLLOW_WORLD))
        assertEquals(6.3333f, PhotoLighting3D.hour(PhotoLightingOverride.DAWN)!!, 1e-3f)
        assertEquals(12f, PhotoLighting3D.hour(PhotoLightingOverride.NOON)!!, 0f)
        assertEquals(17.5833f, PhotoLighting3D.hour(PhotoLightingOverride.DUSK)!!, 1e-3f)
        assertEquals(20f, PhotoLighting3D.hour(PhotoLightingOverride.NIGHT)!!, 0f)
        val live = PhotoLighting3D.floats(9f)
        val drawn = PhotoLightingOverride.entries.map { PhotoLighting3D.lent(live, it, PhotoExposureBias.ZERO).toList() }
        assertEquals("each is another picture", 5, drawn.toSet().size)
        // The city's lamps are out at noon and full on at night.
        assertEquals(0f, drawn[PhotoLightingOverride.NOON.ordinal][3], 0f)
        assertEquals(1f, drawn[PhotoLightingOverride.NIGHT.ordinal][3], 0f)
    }

    @Test
    fun theGamesOwnLightIsLentAsItIs_andNeverWritten() {
        val live = PhotoLighting3D.floats(15.2f)
        val before = live.copyOf()
        assertSame("nothing chosen, nothing reckoned", live, PhotoLighting3D.lent(live, PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.ZERO))
        for (light in PhotoLightingOverride.entries) for (exposure in PhotoExposureBias.all) {
            val lent = PhotoLighting3D.lent(live, light, exposure)
            if (light != PhotoLightingOverride.FOLLOW_WORLD || exposure != PhotoExposureBias.ZERO) assertNotSame(live, lent)
            assertArrayEquals("$light $exposure", before, live, 0f)
            assertTrue("$light $exposure", lent.all { it.isFinite() })
        }
        // The mode closed: the same numbers again.
        assertSame(live, PhotoLighting3D.lent(live, PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.ZERO))
        val none = FloatArray(0)
        assertSame("a frame with no light yet", none, PhotoLighting3D.lent(none, PhotoLightingOverride.NIGHT, PhotoExposureBias.of(6)))
    }

    @Test
    fun eachThirdOfAStopIsBrighter_byThePresetsOwnRule() {
        for (hour in listOf(0f, 6.4f, 9f, 12f, 17.6f, 20f)) {
            val plain = PhotoLighting3D.floats(hour)
            var last = 0f
            for (exposure in PhotoExposureBias.all) {
                val light = PhotoLighting3D.floats(hour, exposure)
                val bright = light[4] + light[8] + light[12]
                assertTrue("$hour h ${exposure.text}", bright > last)
                last = bright
                // The sun's strength changes by the dial's gain alone; where it stands and the lamps, not at all.
                val gain = light[15] / plain[15]
                if (exposure.steps <= 0) assertEquals(exposure.gain, gain, 1e-3f) else assertTrue(gain > 1f && gain <= exposure.gain + 1e-3f)
                for (i in listOf(0, 1, 2, 3, 7, 11, 23, 24, 25, 26, 27, 28, 29, 30, 31)) assertEquals("$hour h, number $i", plain[i], light[i], 0f)
                assertTrue((16..22).filter { it != 19 }.all { light[it] in 0f..1f })
            }
        }
        // The game's own light is brightened too, at its own hour.
        val live = PhotoLighting3D.floats(9.5f)
        val bright = PhotoLighting3D.lent(live, PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.of(3))
        assertEquals(9.5f, bright[11], 0f)
        assertTrue(bright[4] > live[4])
        assertFalse(bright.contentEquals(live))
    }

    /** Decision 2512: the game's light is its map's and its day's; the dial brightens that one, and does not put the fixed day's in its place. */
    @Test
    fun aPolarNoonIsBrightenedAsItIs() {
        val noon = POLAR_NOON.split(",").map { it.toFloat() }.toFloatArray()
        val fixed = PhotoLighting3D.floats(noon[11])
        for (exposure in PhotoExposureBias.all) {
            val light = PhotoLighting3D.lent(noon, PhotoLightingOverride.FOLLOW_WORLD, exposure)
            if (exposure == PhotoExposureBias.ZERO) assertSame(noon, light)
            for (i in listOf(0, 1, 2, 3, 7, 11, 23, 24, 25, 26, 27, 28, 29, 30, 31)) assertEquals("${exposure.text}, number $i", noon[i], light[i], 0f)
            assertTrue(exposure.text, light.all { it.isFinite() && it >= -1f })
            // Still blue, and far under the fixed noon's sun.
            assertTrue(exposure.text, light[22] > light[20])
            assertTrue(exposure.text, light[15] < PhotoLighting3D.lent(fixed, PhotoLightingOverride.FOLLOW_WORLD, exposure)[15])
            if (exposure.steps < 0) {
                val gain = light[15] / noon[15]
                // Both lights change by the gain alone, but for the colours' eight bits.
                for (i in 4..14) if (i != 7 && i != 11) assertEquals("${exposure.text}, number $i", noon[i] * gain, light[i], 6e-3f)
            }
        }
        // A light with nothing in it stays as it is.
        val dark = FloatArray(32)
        assertSame(dark, PhotoLighting3D.lent(dark, PhotoLightingOverride.FOLLOW_WORLD, PhotoExposureBias.of(3)))
    }

    private companion object {
        /** `rg_world_lighting_3d`'s numbers at Rovaniemi's noon of 21 December, 12:15 (Swift 6.4). */
        const val POLAR_NOON = "0.11311,0.61980,0.77656,0.42000,0.07805,0.05632,0.04897,0.30000,0.52960,0.51889,0.53228,12.25000,0.32762,0.34369,0.37583,0.45000,0.76863,0.70588,0.78431,1.05000,0.30980,0.43137,0.61961,0.06292,1.07216,0.98196,0.87372,0.21588,0.75286,0.54324,0.47238,0.70000"
        const val LOCK = "f338a0d02da1782c"
    }
}
