package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Decision 1719: the 3D map's sky cubemap, horizon to zenith with the sun's
 * glow (iOS `Map3DSky.colour`), built and keyed without a device.
 */
class SkyboxGradientBuilderTest {
    private val size = SkyboxGradientBuilder.FACE_SIZE
    private val zenith = SkyRgb(0.20f, 0.40f, 0.80f)
    private val horizon = SkyRgb(0.80f, 0.85f, 0.91f)
    private val ground = SkyRgb(0.31f, 0.28f, 0.25f)
    private val calm = SkyboxPalette(zenith, horizon, ground, 1f, 0.3f, 0f, sunGlow = 0f)

    private fun texel(bytes: ByteArray, face: Int, col: Int, row: Int): IntArray {
        val at = ((face * size + row) * size + col) * SkyboxGradientBuilder.BYTES_PER_TEXEL
        return IntArray(4) { bytes[at + it].toInt() and 0xFF }
    }

    private fun bytesOf(c: SkyRgb) = intArrayOf((c.r * 255f).toInt(), (c.g * 255f).toInt(), (c.b * 255f).toInt())

    private fun assertNear(expected: IntArray, actual: IntArray, within: Int, what: String) {
        for (i in 0 until 3) assertTrue("$what channel $i: ${expected[i]} vs ${actual[i]}", abs(expected[i] - actual[i]) <= within)
    }

    private fun brightness(t: IntArray) = t[0] + t[1] + t[2]

    @Test
    fun theCubemap_isSixFacesOfRgba8() {
        assertEquals(6 * 16 * 16 * 4, SkyboxGradientBuilder.byteCount())
        assertEquals(6_144, SkyboxGradientBuilder.byteCount(16))
        val bytes = SkyboxGradientBuilder.build(calm)
        assertEquals(6 * size * size * 4, bytes.size)
        for (i in 3 until bytes.size step 4) assertEquals(0xFF, bytes[i].toInt() and 0xFF)
        // Into a buffer given; a buffer too small is replaced.
        val given = ByteArray(SkyboxGradientBuilder.byteCount())
        assertTrue(given === SkyboxGradientBuilder.build(calm, out = given))
        assertArrayEquals(bytes, given)
        assertEquals(6 * 4 * 4 * 4, SkyboxGradientBuilder.build(calm, size = 4, out = ByteArray(3)).size)
    }

    @Test
    fun straightUp_isTheZenith_straightDown_isTheGround_andLevel_isTheHorizon() {
        val bytes = SkyboxGradientBuilder.build(calm)
        for (col in 7..8) for (row in 7..8) {
            assertNear(bytesOf(zenith), texel(bytes, 2, col, row), within = 2, what = "+Y")
            assertNear(bytesOf(ground), texel(bytes, 3, col, row), within = 1, what = "-Y")
        }
        // Exactly level, every way round: the horizon's colour.
        for ((x, z) in listOf(1f to 0f, -1f to 0f, 0f to 1f, 0f to -1f, 0.6f to 0.8f)) {
            assertEquals(horizon, SkyboxGradientBuilder.colourToward(calm, x, 0f, z))
        }
        // On a side face the sky goes from near the zenith at the top to the horizon in the middle.
        for (face in listOf(0, 1, 4, 5)) {
            val top = texel(bytes, face, 8, 0)
            val level = texel(bytes, face, 8, 7)
            assertTrue("face $face", top[2] - top[0] > level[2] - level[0])
            assertNear(bytesOf(horizon), level, within = 40, what = "face $face level")
            // Just below the horizon it darkens toward the ground.
            assertTrue("face $face", brightness(texel(bytes, face, 8, 15)) < brightness(texel(bytes, face, 8, 8)))
        }
    }

    @Test
    fun theFaces_areLaidOutAsFilamentsCubemaps() {
        val d = FloatArray(3)
        SkyboxGradientBuilder.texelDirection(0, 8, 8, size, d)
        assertTrue(d[0] > 0.99f)
        // Row 0 of a side face is its top; row 0 of +Y the side toward -Z.
        SkyboxGradientBuilder.texelDirection(4, 8, 0, size, d)
        assertTrue(d[1] > 0.5f && d[2] > 0f)
        SkyboxGradientBuilder.texelDirection(2, 8, 0, size, d)
        assertTrue(d[1] > 0.5f && d[2] < 0f)
        SkyboxGradientBuilder.texelDirection(3, 8, 0, size, d)
        assertTrue(d[1] < -0.5f && d[2] > 0f)
        SkyboxGradientBuilder.texelDirection(1, 8, 8, size, d)
        assertTrue(d[0] < -0.99f)
        SkyboxGradientBuilder.texelDirection(5, 8, 8, size, d)
        assertTrue(d[2] < -0.99f)
        for (face in 0 until 6) for (row in 0 until size) for (col in 0 until size) {
            SkyboxGradientBuilder.texelDirection(face, col, row, size, d)
            assertEquals(1f, d[0] * d[0] + d[1] * d[1] + d[2] * d[2], 1e-5f)
        }
    }

    @Test
    fun theSunsGlow_brightensOnlyTheSkyTowardTheSun() {
        val glowing = calm.copy(sunGlow = 1f)
        val dark = SkyboxGradientBuilder.build(calm)
        val lit = SkyboxGradientBuilder.build(glowing)
        // Toward the sun (+X, a little up).
        assertTrue(brightness(texel(lit, 0, 8, 6)) > brightness(texel(dark, 0, 8, 6)) + 30)
        // Away from it, and the ground under it, unchanged.
        assertArrayEquals(texel(dark, 1, 8, 6), texel(lit, 1, 8, 6))
        assertArrayEquals(texel(dark, 3, 8, 8), texel(lit, 3, 8, 8))
        // Half the glow, less of it.
        val half = SkyboxGradientBuilder.build(calm.copy(sunGlow = 0.5f))
        assertTrue(brightness(texel(half, 0, 8, 6)) in brightness(texel(dark, 0, 8, 6)) + 1 until brightness(texel(lit, 0, 8, 6)))
    }

    @Test
    fun aZeroOrNotANumberSunOrColour_isSafe() {
        val plain = SkyboxGradientBuilder.build(calm)
        for (sun in listOf(Triple(0f, 0f, 0f), Triple(Float.NaN, 1f, 0f), Triple(0f, Float.POSITIVE_INFINITY, 0f))) {
            val p = calm.copy(sunDirX = sun.first, sunDirY = sun.second, sunDirZ = sun.third, sunGlow = 1f)
            assertArrayEquals(plain, SkyboxGradientBuilder.build(p))
            assertEquals(SkyboxPaletteKey.of(calm.copy(sunDirX = 0f, sunDirY = 0f, sunDirZ = 0f, sunGlow = 1f)).sunDir, SkyboxPaletteKey.of(p).sunDir)
        }
        // Not-a-number colours and glow are 0; a not-a-number scale is 1.
        val odd = SkyboxPalette(SkyRgb(Float.NaN, 0.5f, 0.5f), horizon, ground, 0f, 1f, 0f, sunGlow = Float.NaN, linearScale = Float.NaN)
        val bytes = SkyboxGradientBuilder.build(odd)
        assertEquals(0, texel(bytes, 2, 8, 8)[0])
        assertEquals(SkyboxGradientBuilder.build(odd.copy(sunGlow = 0f, linearScale = 1f)).toList(), bytes.toList())
        // A zero direction looks straight up.
        assertEquals(SkyboxGradientBuilder.colourToward(calm, 0f, 1f, 0f), SkyboxGradientBuilder.colourToward(calm, 0f, 0f, 0f))
    }

    @Test
    fun theKey_changesOnlyWhenTheTexelsWould() {
        val key = SkyboxPaletteKey.of(calm)
        assertEquals(key, SkyboxPaletteKey.of(calm.copy()))
        // Less than a byte step: no upload.
        assertEquals(key, SkyboxPaletteKey.of(calm.copy(zenith = SkyRgb(0.2001f, 0.4001f, 0.8001f))))
        assertEquals(key, SkyboxPaletteKey.of(calm.copy(sunDirX = 1.0001f)))
        assertEquals(key, SkyboxPaletteKey.of(calm.copy(linearScale = 1.0005f)))
        // Same direction, another length.
        assertEquals(key, SkyboxPaletteKey.of(calm.copy(sunDirX = 2f, sunDirY = 0.6f)))
        // Meaningful changes: an upload.
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(zenith = SkyRgb(0.25f, 0.40f, 0.80f))))
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(horizon = SkyRgb(0.80f, 0.70f, 0.60f))))
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(ground = SkyRgb(0.10f, 0.10f, 0.10f))))
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(sunDirY = 0.6f)))
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(sunGlow = 0.1f)))
        assertNotEquals(key, SkyboxPaletteKey.of(calm.copy(linearScale = 0.8f)))
        // A day's clock in 2-minute steps of a smoothly changing sky: far fewer keys than steps.
        val keys = HashSet<SkyboxPaletteKey>()
        for (step in 0 until 720) {
            val t = step / 720f
            keys += SkyboxPaletteKey.of(calm.copy(zenith = SkyRgb(0.2f + 0.02f * t, 0.4f, 0.8f)))
        }
        assertTrue("${keys.size} keys", keys.size in 2..10)
    }

    @Test
    fun theScale_showsTheSkyAtItsOwnColours_withoutClipping() {
        // No light to divide by: as given.
        assertEquals(1f, SkyboxGradientBuilder.fitLinearScale(zenith, horizon, ground, 0f, 0f), 0f)
        assertEquals(1f, SkyboxGradientBuilder.fitLinearScale(zenith, horizon, ground, 0f, Float.NaN), 0f)
        // Bright light: texels divided by it.
        assertEquals(0.5f, SkyboxGradientBuilder.fitLinearScale(zenith, horizon, ground, 0f, 2f), 1e-6f)
        // Dim light: scaled so the brightest colour just fills a texel, the hues kept.
        val dim = SkyboxGradientBuilder.fitLinearScale(zenith, horizon, ground, 0f, 0.01f)
        assertEquals(1f / SkyboxGradientBuilder.srgbToLinear(horizon.peak()), dim, 1e-4f)
        assertEquals(255, SkyboxGradientBuilder.packedTexel(horizon, dim) and 0xFF)
        val bytes = SkyboxGradientBuilder.build(calm.copy(linearScale = dim))
        val brightest = bytes.indices.filter { it % 4 != 3 }.maxOf { bytes[it].toInt() and 0xFF }
        assertTrue("brightest $brightest", brightest in 240..255)
        // Filament's exposure of the map's camera (f/16, 1/125 s, ISO 100).
        assertEquals(1f / (1.2f * 32_000f), SkyboxGradientBuilder.filamentExposure(16f, 1f / 125f, 100f), 1e-8f)
        assertEquals(0f, SkyboxGradientBuilder.filamentExposure(0f, 1f / 125f, 100f), 0f)
        assertEquals(0f, SkyboxGradientBuilder.filamentExposure(16f, Float.NaN, 100f), 0f)
        // sRGB there and back.
        for (v in listOf(0f, 0.01f, 0.2f, 0.5f, 0.9f, 1f)) {
            assertEquals(v, SkyboxGradientBuilder.linearToSrgb(SkyboxGradientBuilder.srgbToLinear(v)), 1e-4f)
        }
    }

    @Test
    fun theMap_uploadsTheCubemapOnlyWhenItsKeyChanges_andDestroysIt() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(map.contains(".sampler(Texture.Sampler.SAMPLER_CUBEMAP)"))
        assertTrue(map.contains(".format(Texture.InternalFormat.SRGB8_A8)"))
        assertTrue(map.contains("Skybox.Builder().environment(it).build(engine)"))
        assertTrue(map.contains("if (key == skyboxKey) return true"))
        assertTrue(map.contains("fallBackToFlatSky()"))
        assertTrue(map.contains("skyboxTexture?.let { engine.destroyTexture(it) }"))
        // The skybox goes before its texture.
        assertTrue(map.indexOf("engine.destroySkybox(skybox)\n        skyboxTexture?.let") > 0)
    }
}
