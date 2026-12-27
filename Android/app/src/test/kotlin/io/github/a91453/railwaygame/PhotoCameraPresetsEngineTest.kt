package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Viewport
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Decision 2320: the seven lenses and the thirteen stops of the exposure dial, as iOS's decision 2315 has them. */
class PhotoCameraPresetsEngineTest {
    private val lenses = PhotoLensPreset.entries

    // Lenses

    @Test
    fun theSevenLensesAreFullFrame() {
        val expected = listOf(14 to 81.20259f, 24 to 53.13010f, 35 to 37.84929f, 50 to 26.99147f, 85 to 16.07142f, 135 to 10.15922f, 200 to 6.86726f)
        assertEquals(expected.map { it.first }, lenses.map { it.focalLength })
        for ((lens, row) in lenses.zip(expected)) {
            assertEquals("$lens", row.second, lens.verticalFieldOfView * 180f / PI_FLOAT, 0.0001f)
        }
        // 50 mm on a picture 3 to 2 sees 39.6° across.
        assertEquals(39.6f, PhotoLensPreset.STANDARD.horizontalFieldOfView(1.5f) * 180f / PI_FLOAT, 0.05f)
        val camera = Camera.of(viewport = Viewport(844f, 390f))
        for (lens in lenses) assertEquals(lens.horizontalFieldOfView(844f / 390f), lens.horizontalFieldOfView(camera), 0f)
    }

    @Test
    fun aLongerLensStandsFartherAndLower() {
        val scales = listOf(0.3678f, 0.6306f, 0.9196f, 1.3137f, 2.2334f, 3.5471f, 5.2550f)
        for ((lens, scale) in lenses.zip(scales)) assertEquals("$lens", scale, lens.framingDistanceScale, 0.001f)
        // From 300 m with the map's own lens.
        assertEquals(listOf(110, 189, 276, 394, 670, 1_064, 1_576), lenses.map { Math.round(300f * it.framingDistanceScale) })
        for ((a, b) in lenses.zipWithNext()) assertTrue("$a", a.eyeClearance > b.eyeClearance)
        assertEquals(42.75f, PhotoLensPreset.WIDE.eyeClearance, 0.05f)
        assertEquals(18.77f, PhotoLensPreset.TELEPHOTO.eyeClearance, 0.05f)
        // The 14 mm lens borrows the 24 mm's clearance: its own is over the nearest eye.
        assertTrue(PhotoLensPreset.ULTRA_WIDE.eyeClearance > Camera.NEAREST)
        assertEquals(PhotoLensPreset.WIDE.eyeClearance, PhotoLensPreset.ULTRA_WIDE.framingClearance, 0f)
        for (lens in lenses.drop(1)) assertEquals(lens.eyeClearance, lens.framingClearance, 0f)
    }

    @Test
    fun framingKeepsTheSubjectsSizeAndTheEyeOverTheGround() {
        val spot = Camera.of(Point(120f, 4f, -80f), 300f, 0.7f, Viewport(844f, 390f)).copy(pitch = 66f * PI_FLOAT / 180f)
        for (lens in lenses) {
            val flat = lens.framing(spot) { _, _ -> 0f }
            assertEquals(spot.target, flat.target)
            assertEquals(spot.heading, flat.heading, 0f)
            assertEquals(spot.pitch, flat.pitch)
            assertEquals(lens.verticalFieldOfView, flat.fieldOfViewTall, 0f)
            assertEquals("$lens", 300f * lens.framingDistanceScale, flat.distance, 0.01f)
            // A plateau nearly as high as the eye turns it down, no farther or nearer.
            val top = flat.eye.y
            val lifted = lens.framing(spot) { _, _ -> top }
            assertTrue("$lens", lifted.tilt < flat.tilt)
            assertEquals(flat.distance, lifted.distance, 0f)
            assertTrue("$lens", lifted.tilt == 0f || lifted.eye.y >= top + lens.framingClearance)
        }
        // Held within the map's nearest and farthest, and from any lens the camera already has.
        assertEquals(Camera.NEAREST, PhotoLensPreset.WIDE.framing(Camera.of(distance = 60f)) { _, _ -> -1_000f }.distance, 0f)
        assertEquals(Camera.FARTHEST, PhotoLensPreset.SUPER_TELEPHOTO.framing(Camera.of(distance = 12_000f)) { _, _ -> 0f }.distance, 0f)
        val there = PhotoLensPreset.SUPER_TELEPHOTO.framing(spot) { _, _ -> 0f }
        assertEquals(300f * PhotoLensPreset.STREET.framingDistanceScale, PhotoLensPreset.STREET.framing(there) { _, _ -> 0f }.distance, 0.01f)
    }

    @Test
    fun lensesAnswerAsIosDoes() = PhotoPassportQuestions.assertAnswers("lens", PhotoPassportQuestions.lenses)

    // The dial

    @Test
    fun theDialHasThirteenStopsAThirdApart() {
        assertEquals((-6..6).toList(), PhotoExposureBias.all.map { it.steps })
        assertEquals(
            listOf(
                "-2.0 EV", "-1.7 EV", "-1.3 EV", "-1.0 EV", "-0.7 EV", "-0.3 EV", "0 EV",
                "+0.3 EV", "+0.7 EV", "+1.0 EV", "+1.3 EV", "+1.7 EV", "+2.0 EV",
            ),
            PhotoExposureBias.all.map { it.text },
        )
        val gains = listOf(0.25f, 0.31498f, 0.39685f, 0.5f, 0.62996f, 0.79370f, 1f, 1.25992f, 1.58740f, 2f, 2.51984f, 3.17480f, 4f)
        for ((bias, gain) in PhotoExposureBias.all.zip(gains)) {
            assertEquals(bias.steps / 3f, bias.ev, 0f)
            assertEquals(bias.text, gain, bias.gain, 0.0001f)
        }
    }

    @Test
    fun theDialStopsAtItsEnds() {
        assertEquals(6, PhotoExposureBias.of(99).steps)
        assertEquals(-6, PhotoExposureBias.of(Int.MIN_VALUE).steps)
        assertEquals("+0.3 EV", PhotoExposureBias.ZERO.adjusted(1).text)
        assertEquals(6, PhotoExposureBias.of(6).adjusted(1).steps)
        assertEquals(-6, PhotoExposureBias.of(-6).adjusted(Int.MIN_VALUE).steps)
        assertEquals(6, PhotoExposureBias.of(-6).adjusted(Int.MAX_VALUE).steps)
    }

    /** The map's light at midnight and at noon (`Map3DLighting.keys`). */
    private val night = light(0x06141C, 0x163742, 0x9FD0D8, 0x2C4A52, 0.75f, 1f)
    private val noon = light(0x78A5D6, 0xDDE6E8, 0xFFF1DC, 0xA79987, 1.3f, 2.6f)

    private fun light(zenith: Int, sky: Int, sun: Int, ground: Int, ambient: Float, strength: Float): PhotoExposureBias.Light {
        fun rgb(hex: Int) = PhotoExposureBias.Rgb(hex shr 16, hex shr 8 and 0xFF, hex and 0xFF)
        return PhotoExposureBias.Light(rgb(zenith), rgb(sky), rgb(sun), rgb(ground), ambient, strength)
    }

    @Test
    fun theNightTakesTheWholeStopAndNoonIsHeldBack() {
        // The table of decision 2315: +0.3 to +2.0 EV.
        val brighter = PhotoExposureBias.all.drop(7)
        for ((bias, gain) in brighter.zip(listOf(1.26f, 1.59f, 2f, 2.52f, 3.07f, 3.59f))) assertEquals(bias.text, gain, bias.appliedGain(night), 0.006f)
        for ((bias, gain) in brighter.zip(listOf(1.26f, 1.54f, 1.80f, 2.02f, 2.19f, 2.31f))) assertEquals(bias.text, gain, bias.appliedGain(noon), 0.006f)
        for (light in listOf(night, noon)) {
            assertEquals(light, PhotoExposureBias.ZERO.exposed(light))
            for (bias in PhotoExposureBias.all.take(7)) assertEquals("darker is exact", bias.gain, bias.appliedGain(light), 0f)
            for ((a, b) in PhotoExposureBias.all.zipWithNext()) assertTrue(b.exposed(light).sunStrength > a.exposed(light).sunStrength)
            for (bias in PhotoExposureBias.all) {
                val roof = light.sunStrength * 0.16f + light.ambient * 0.5f
                assertTrue(bias.appliedGain(light) * roof <= PhotoExposureBias.CEILING)
                assertEquals("the sun keeps its colour", light.sun, bias.exposed(light).sun)
            }
        }
        // A light already past the ceiling is not made brighter, and no light stays none.
        assertEquals(1f, PhotoExposureBias.of(3).appliedGain(noon.copy(ambient = 9f)), 0f)
        assertEquals(2f, PhotoExposureBias.of(3).appliedGain(noon.copy(ambient = 0f, sunStrength = 0f)), 0f)
    }

    @Test
    fun exposuresAnswerAsIosDoes() = PhotoPassportQuestions.assertAnswers("exposure", PhotoPassportQuestions.exposures)

    // The words and the source

    private fun swift(path: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$path").readText()

    @Test
    fun theWordsAreIosOwnInThreeLanguages() {
        val source = swift("PhotoCameraPresets.swift")
        val japanese = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations").listFiles().orEmpty()
            .flatMap { it.readLines() }.mapNotNull { line -> line.split('\t').takeIf { it.size == 2 }?.let { it[0] to it[1] } }.toMap()
        for (lens in lenses) {
            for (words in listOf(lens::purpose, lens::hint)) {
                val (english, chinese, japan) = DisplayLanguage.entries.map { words(it) }
                assertTrue(english, "language.text(\"$english\", \"$chinese\")" in source)
                assertEquals(english, japanese[english], japan)
            }
        }
        assertEquals("14 mm · 超廣角", PhotoLensPreset.ULTRA_WIDE.title(DisplayLanguage.TRADITIONAL_CHINESE))
        for (light in PhotoLightingOverride.entries) assertTrue("    case ${light.rawValue}\n" in source)
    }

    /**
     * Without comments and white space the Swift files have these FNV-1a. When they do not, iOS
     * has changed: carry the change over, then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val presets = swift("PhotoCameraPresets.swift").substringBefore("public enum PhotoLightingOverride")
        assertEquals("PhotoCameraPresets.swift changed", "a9d911c6445e9b24", PhotoPassportQuestions.lock(presets))
        assertEquals("PhotoExposureBias.swift changed", "2d2e1e5fa3529b6", PhotoPassportQuestions.lock(swift("PhotoExposureBias.swift")))
    }
}
