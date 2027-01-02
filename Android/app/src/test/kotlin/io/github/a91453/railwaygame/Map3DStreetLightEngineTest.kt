package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DRealGroundEngine.LampLight
import io.github.a91453.railwaygame.Map3DRealGroundEngine.StreetRegion
import io.github.a91453.railwaygame.Map3DStreetLightEngine.Rgb
import io.github.a91453.railwaygame.Map3DStreetLightEngine.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2331: [Map3DStreetLightEngine] is iOS's `Map3DStreetLight` (decision
 * 2326) number for number, held to the Swift source itself: its constants are
 * read from there, its sums are locked as text and reckoned again here in 64
 * bits with the constants read. Then how [NightStreets3D] fits them to the
 * compiled material, and how the map and the session are wired to it.
 */
class Map3DStreetLightEngineTest {
    private fun swift(name: String) = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name.swift").readText()

    /** GameCore's own weather and snow, which the presentation asks (decision 2451). */
    private val worldSky by lazy { StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Passenger/WorldSky.swift").readText() }
    private val streetLight = swift("Map3DStreetLight")
    private val wetSurface = swift("Map3DSurfaceWeather")
    private val nightGlow = swift("Map3DNightGlow")
    private val weather = swift("Map3DWeather")

    /** The numbers `let <name>` is given in Swift. */
    private fun numbers(source: String, name: String): List<Double> {
        val given = Regex("let ${Regex.escape(name)}(?:: [^=]+)? = (.+)").find(source)?.groupValues?.get(1) ?: error("Swift has no $name")
        return Regex("(?<![A-Za-z0-9])\\d+(?:\\.\\d+)?").findAll(given.substringBefore("//").replace("SIMD3<Float>", "")).map { it.value.toDouble() }.toList()
    }

    private fun number(source: String, name: String): Double = numbers(source, name).single()

    private val regions = StreetRegion.entries
    private val shares = (0..10).map { it / 10f }
    private val surfaces = shares.flatMap { wet -> shares.map { snow -> Surface(wet, snow) } }

    private fun list(colour: Rgb) = listOf(colour.red, colour.green, colour.blue)
    private fun assertClose(message: String, expected: List<Double>, actual: List<Float>, within: Double = 1e-5) {
        assertEquals(message, expected.size, actual.size)
        for (i in expected.indices) assertEquals("$message channel $i", expected[i], actual[i].toDouble(), within)
    }

    // region The numbers

    @Test fun everyConstantIsTheSwiftOne() {
        val engine = Map3DStreetLightEngine
        for ((name, value) in mapOf(
            "smoothDarkening" to engine.SMOOTH_DARKENING, "nightShare" to engine.NIGHT_SHARE, "sheenHeadOn" to engine.SHEEN_HEAD_ON,
            "sheenShare" to engine.SHEEN_SHARE, "snowOnRoad" to engine.SNOW_ON_ROAD, "roadScatter" to engine.ROAD_SCATTER,
            "snowScatter" to engine.SNOW_SCATTER,
        )) assertEquals(name, number(wetSurface, name).toFloat(), value, 0f)
        for ((name, value) in mapOf(
            "streetAmberMix" to engine.STREET_AMBER_MIX, "poolAmberMix" to engine.POOL_AMBER_MIX, "poolAlphaBoost" to engine.POOL_ALPHA_BOOST,
        )) assertEquals(name, number(nightGlow, name).toFloat(), value, 0f)
        assertEquals(numbers(nightGlow, "amberPoolTint").map { it.toFloat() }, list(engine.AMBER_POOL_TINT))
        for ((name, value) in mapOf("snowSpread" to engine.SNOW_SPREAD, "poolMean" to engine.POOL_MEAN, "poolGlint" to engine.POOL_GLINT)) {
            assertEquals(name, number(streetLight, name).toFloat(), value, 0f)
        }
        assertEquals(numbers(streetLight, "glintLamp").map { it.toFloat() }, listOf(engine.GLINT_HEIGHT, engine.GLINT_FARTHEST, engine.GLINT_LONG))
        assertEquals(numbers(streetLight, "glint").map { it.toFloat() }, listOf(engine.GLINT_SPREAD, engine.GLINT_STRENGTH, engine.GLINT_HEAD_ON))
        assertTrue("static let snowTint = SIMD3<Float>(0xED, 0xF2, 0xF8) / 255" in wetSurface)
        assertEquals(listOf(0xED / 255f, 0xF2 / 255f, 0xF8 / 255f), list(engine.SNOW_TINT))
    }

    /** A sum changed in Swift alone turns this red. */
    @Test fun everySumIsTheSwiftOne() {
        for (line in listOf(
            "{ colour.z > colour.x ? 0 : 1 }",
            "let lamp = region.mainLampLight",
            "let seen = Map3DWetSurface.lampReflection(lamp, wet: surface.wetness, snow: surface.snowCover)",
            "let held = Map3DWetSurface.lampReflection(lamp, wet: surface.wetness, snow: surface.snowCover * Map3DWetSurface.snowOnRoad)",
            "let gain = powf(held.scatter / Map3DWetSurface.lampReflection(lamp, wet: 0).scatter, 1 / 2.2)",
            "let amber = mix(own, Map3DNightGlow.amberPoolTint, warmGlow * Map3DNightGlow.streetAmberMix * amberShare(own))",
            "return (mix(amber, Map3DWetSurface.snowTint, surface.snowCover) * gain, seen.mirror)",
            // Decision 2419: iOS lays the light on the snow's own colour and takes the snow's
            // brightness out of its row again; Android still lays it on the asphalt, so the row
            // here stays what `onRoads` says.
            "light = road.light / snowBrightens(surface.snowCover)",
            "return [light.x, light.y, light.z, road.mirror]",
            "return mirror * (glint.headOn + (1 - glint.headOn) * away * away)",
            "let amber = mix(own, Map3DNightGlow.amberPoolTint, warmGlow * Map3DNightGlow.poolAmberMix * amberShare(own))",
            "let lit = mix(amber, Map3DWetSurface.snowTint, surface.snowCover * Map3DWetSurface.snowScatter)",
            "let alpha = opacity * (1 + warmGlow * Map3DNightGlow.poolAlphaBoost) + opacity * opacity * poolGlint * glintShare(mirror: mirror, cosine: cosine)",
            "return (lit, min(alpha, 0.92))",
        )) assertTrue(line, line in streetLight)
        for (line in listOf(
            "let dry = roadScatter * (1 - smoothDarkening * nightShare * wet)",
            "return LampReflection(colour: light.colour, mirror: sheenShare * wet * (1 - snow), scatter: dry + (snowScatter - dry) * snow)",
            "return most * wet * (1 - kept * night) * (1 + (nightShare - 1) * night)",
        )) assertTrue(line, line in wetSurface)
    }

    // endregion

    // region The four regions, dry, wet and under snow, all night

    /** The Swift sums again in 64 bits, from the numbers Swift's source has. */
    private inner class Reference {
        private val road = number(wetSurface, "roadScatter")
        private val snowy = number(wetSurface, "snowScatter")
        private val dark = number(wetSurface, "smoothDarkening") * number(wetSurface, "nightShare")
        private val sheen = number(wetSurface, "sheenShare")
        private val onRoad = number(wetSurface, "snowOnRoad")
        private val amber = numbers(nightGlow, "amberPoolTint")
        private val streetMix = number(nightGlow, "streetAmberMix")
        private val poolMix = number(nightGlow, "poolAmberMix")
        private val snow = listOf(0xED, 0xF2, 0xF8).map { it / 255.0 }

        fun scatter(wet: Double, cover: Double): Double = (road * (1 - dark * wet)).let { it + (snowy - it) * cover }
        fun mirror(wet: Double, cover: Double): Double = sheen * wet * (1 - cover)
        fun own(region: StreetRegion): List<Double> =
            (if (region == StreetRegion.JAPAN) listOf(0xD9, 0xED, 0xFF) else listOf(0xFF, 0xE3, 0xB0)).map { it / 255.0 }

        private fun mix(a: List<Double>, b: List<Double>, t: Double) = a.indices.map { a[it] + (b[it] - a[it]) * t }
        private fun turned(own: List<Double>, by: Double) = mix(own, amber, if (own[2] > own[0]) 0.0 else by)

        fun row(region: StreetRegion, wet: Double, cover: Double, glow: Double): List<Double> {
            val gain = Math.pow(scatter(wet, cover * onRoad) / road, 1 / 2.2)
            return mix(turned(own(region), glow * streetMix), snow, cover).map { it * gain } + mirror(wet, cover)
        }

        fun pool(own: List<Double>, cover: Double, glow: Double) = mix(turned(own, glow * poolMix), snow, cover * snowy)
    }

    @Test fun everyRowIsTheReferencesWithinOneHundredThousandth() {
        val reference = Reference()
        var rows = 0
        for (region in regions) for (surface in surfaces) for (step in 0..24) {
            val glow = step / 24f
            val row = Map3DStreetLightEngine.onRoads(region, surface, glow).row
            val expected = reference.row(region, surface.wetness.toDouble(), surface.snowCover.toDouble(), glow.toDouble())
            assertClose("$region $surface $glow", expected, row.toList())
            val lamp = region.mainLampLight
            val pool = Map3DStreetLightEngine.pool(lamp.colour, 0.55f, glow, surface, row[3], 0.5f)
            assertClose("pool $region $surface $glow", reference.pool(reference.own(region), surface.snowCover.toDouble(), glow.toDouble()), list(pool.colour))
            val seen = Map3DStreetLightEngine.lampReflection(lamp, surface.wetness, surface.snowCover)
            assertEquals(reference.scatter(surface.wetness.toDouble(), surface.snowCover.toDouble()), seen.scatter.toDouble(), 1e-6)
            assertEquals(lamp.colour, seen.colour)
            rows += 1
        }
        assertEquals(4 * 121 * 25, rows)
    }

    @Test fun japanStaysA4500KelvinWhiteAllNight() {
        val lamp = Map3DStreetLightEngine.channels(LampLight.COOL_LED.colour)
        assertEquals(4_500, StreetRegion.JAPAN.mainLampLight.kelvin)
        for (wet in shares) for (glow in shares) {
            val light = Map3DStreetLightEngine.onRoads(StreetRegion.JAPAN, Surface(wet, 0f), glow).light
            assertTrue("blue over red at $glow", light.blue > light.red)
            assertClose("not turned amber at $glow", list(lamp).map { it.toDouble() }, list(light * (1f / light.blue)))
        }
        for (region in regions - StreetRegion.JAPAN) for (glow in shares) {
            assertEquals(3_000, region.mainLampLight.kelvin)
            val light = Map3DStreetLightEngine.onRoads(region, Surface.WET, glow).light
            assertTrue("$region warm at $glow", light.red > light.blue * 1.3f)
        }
        // An old stretch's sodium is orange there too.
        val sodium = Map3DStreetLightEngine.pool(LampLight.SODIUM.colour, 0.55f, 1f, Surface.WET, 0.55f, 0.5f).colour
        assertTrue(sodium.red > sodium.blue * 1.5f)
    }

    @Test fun snowMirrorsNothingAndScattersASoftWhite() {
        for (wet in shares) for (region in regions) for (glow in shares) {
            assertEquals(0f, Map3DStreetLightEngine.onRoads(region, Surface(wet, 1f), glow).mirror, 0f)
        }
        val seen = Map3DStreetLightEngine.lampReflection(StreetRegion.FINLAND.mainLampLight, wet = 0f, snow = 1f)
        assertEquals(0f, seen.mirror, 0f)
        assertEquals(0.80f, seen.scatter, 0f)
        val dry = Map3DStreetLightEngine.onRoads(StreetRegion.FINLAND, Surface.DRY, 1f).light
        val snow = Map3DStreetLightEngine.onRoads(StreetRegion.FINLAND, Surface.SNOWED, 1f).light
        assertTrue(dry.red > dry.blue)
        assertTrue(snow.blue > snow.red && snow.blue - snow.red < snow.blue * 0.1f)
        assertTrue(snow.green > dry.green * 1.5f)
    }

    @Test fun aWetRoadMirrorsMoreTowardTheEdgeOfSight() {
        for (region in regions) {
            assertEquals(0f, Map3DStreetLightEngine.onRoads(region, Surface.DRY, 1f).mirror, 0f)
            assertEquals(0.55f, Map3DStreetLightEngine.onRoads(region, Surface.WET, 1f).mirror, 0f)
        }
        val seen = (0..10).map { Map3DStreetLightEngine.glintShare(0.55f, 1f - it / 10f) }
        assertEquals(seen.sorted().distinct(), seen)
        assertEquals(0.55f, seen.last(), 1e-6f)
        val dry = Map3DStreetLightEngine.pool(LampLight.SODIUM.colour, 0.55f, 1f, Surface.DRY, 0f, 0.4f)
        val wet = Map3DStreetLightEngine.pool(LampLight.SODIUM.colour, 0.55f, 1f, Surface.WET, 0.55f, 0.4f)
        assertEquals(0.55f * 1.18f, dry.opacity, 1e-6f)
        assertTrue(wet.opacity > dry.opacity + 0.05f && wet.opacity <= 0.92f)
    }

    // endregion

    // region The weather and the places

    @Test fun theGroundWetsAndDriesAtIosPace() {
        val engine = Map3DStreetLightEngine
        for ((name, value) in mapOf(
            "wettingSeconds" to engine.WETTING_SECONDS, "dryingSeconds" to engine.DRYING_SECONDS, "settlingSeconds" to engine.SETTLING_SECONDS,
            "meltingSeconds" to engine.MELTING_SECONDS, "longestStep" to engine.LONGEST_STEP, "wettingGameSeconds" to engine.WETTING_GAME_SECONDS,
            "dryingGameSeconds" to engine.DRYING_GAME_SECONDS, "settlingGameSeconds" to engine.SETTLING_GAME_SECONDS,
            "meltingGameSeconds" to engine.MELTING_GAME_SECONDS,
        )) assertEquals(name, numbers(weather, name).reduce(Double::times), value, 0.0)
        assertEquals(Surface.WET, Surface.settled(falls = true, snow = false))
        assertEquals(Surface.SNOWED, Surface.settled(falls = true, snow = true))
        assertEquals(Surface.DRY, Surface.settled(falls = false, snow = true))
        var ground = Surface.DRY
        repeat(40) { ground = ground.advanced(Surface.WET, 0.5) }
        assertEquals("half way after 20 of 40 seconds", 0.5f, ground.wetness, 1e-5f)
        assertEquals("the game's clock may be sooner", 1f, ground.advanced(Surface.WET, 0.1, 600.0).wetness, 1e-5f)
        assertEquals("a long frame counts for half a second", 0.5f + 0.5f / 40f, ground.advanced(Surface.WET, 9.0).wetness, 1e-5f)
        assertEquals(0f, ground.advanced(Surface.DRY, 0.1, 5_400.0).wetness, 0f)
        assertTrue("func eased(_ x: Float) -> Float { x * x * (3 - 2 * x) }" in weather)
        assertEquals(0.25f * 0.25f * 2.5f, Surface(0.25f, 0f).shown.wetness, 0f)
    }

    @Test fun aDayOfRainOrSnowHasIosLight() {
        fun preset(name: String): List<Float> {
            val text = Regex("static let $name = Map3DWeather\\(([^)]*)\\)").find(weather)!!.groupValues[1]
            return Regex(":\\s*(0x[0-9A-F]+|[0-9.]+)").findAll(text).flatMap { found ->
                val given = found.groupValues[1]
                if (given.startsWith("0x")) given.drop(2).chunked(2).map { it.toInt(16) / 255f } else listOf(given.toFloat())
            }.toList()
        }
        fun numbers(light: Map3DStreetLightEngine.WeatherLight): List<Float> =
            listOf(light.daySunScale, light.nightSunScale, light.dayHemiScale, light.nightHemiScale) +
                list(light.skyTint) + light.skyMix + list(light.hemiTint) + light.hemiMix +
                list(light.groundTint) + light.groundMix + list(light.fogTint) + light.fogMix
        // iOS's last two, how near the fog comes, have no counterpart here.
        assertEquals(preset("rain").dropLast(2), numbers(Map3DStreetLightEngine.RAIN_LIGHT))
        assertEquals(preset("snow").dropLast(2), numbers(Map3DStreetLightEngine.SNOW_LIGHT))
        assertEquals(numbers(weather, "changeSeconds").single(), Map3DStreetLightEngine.CHANGE_SECONDS, 0.0)
        assertTrue("var weatherStrength: Float { Self.mix(0.45, 1, daylight) }" in swift("Map3DCamera"))

        val midnight = PhotoLighting3D.floats(0f)
        assertSame(midnight, Map3DStreetLightEngine.weathered(midnight, Map3DStreetLightEngine.RAIN_LIGHT, 0f))
        val wet = Map3DStreetLightEngine.weathered(midnight, Map3DStreetLightEngine.RAIN_LIGHT, 1f)
        // Midnight's key by hand: sky #163742, ground #2C4A52, sun #9FD0D8, ambient 0.75, sun 1.
        fun mixed(from: Int, to: Int, by: Double) = (from + (to - from) * by * 0.45) / 255
        for ((c, hexes) in listOf(listOf(0x16, 0x2C, 0x9F, 0x06), listOf(0x37, 0x4A, 0xD0, 0x14), listOf(0x42, 0x52, 0xD8, 0x1C)).withIndex()) {
            val (sky, ground, sun, zenith) = hexes
            fun tint(vararg of: Int) = of[c]
            assertEquals(mixed(sun, tint(0x66, 0x77, 0x8A), 0.24 * 0.3) * 0.16 * 0.94, wet[4 + c].toDouble(), 1e-5)
            assertEquals((1 + (mixed(sky, tint(0x83, 0x92, 0xA3), 0.1) - 1) * 0.3) * 0.375, wet[8 + c].toDouble(), 1e-5)
            assertEquals((1 + (mixed(ground, tint(0x68, 0x73, 0x7F), 0.12) - 1) * 0.5) * 0.3, wet[12 + c].toDouble(), 1e-5)
            assertEquals(mixed(sky, tint(0x58, 0x67, 0x77), 0.24), wet[16 + c].toDouble(), 1e-5)
            assertEquals(mixed(zenith, tint(0x66, 0x77, 0x8A), 0.24), wet[20 + c].toDouble(), 1e-5)
        }
        for (at in listOf(0, 1, 2, 3, 7, 11, 15, 19, 23, 24, 25, 26, 27, 31)) assertEquals("$at is not the weather's", midnight[at], wet[at], 0f)
    }

    @Test fun eachMapHasTheStreetsOfItsPlace() {
        val look = swift("Map3DRegionLook")
        for (line in listOf(
            "221_000_000...226_000_000 ~= anchor.latitude && 1_138_000_000...1_145_000_000 ~= anchor.longitude",
            "595_000_000...702_000_000 ~= anchor.latitude && 190_000_000...316_000_000 ~= anchor.longitude",
            "240_000_000...460_000_000 ~= anchor.latitude && 1_225_000_000...1_460_000_000 ~= anchor.longitude",
            "hongKong ? .hongKong : finland ? .finland : japan ? .japan : .taiwan", "snow: anchor.isUnderSnow",
        )) assertTrue(line, line in look)
        assertTrue("public var isUnderSnow: Bool { latitude >= 600_000_000 }" in worldSky)
        fun of(latitude: Double, longitude: Double) = Map3DStreetLightEngine.region((latitude * 1e7).toLong(), (longitude * 1e7).toLong())
        assertEquals(StreetRegion.TAIWAN, of(25.04, 121.51))
        assertEquals(StreetRegion.HONG_KONG, of(22.3, 114.17))
        assertEquals(StreetRegion.JAPAN, of(34.7, 135.5))
        assertEquals(StreetRegion.JAPAN, of(33.59, 130.42))
        assertEquals(StreetRegion.FINLAND, of(66.5, 25.73))
        assertEquals("a map of no place", StreetRegion.TAIWAN, of(0.0, 0.0))
    }

    // endregion

    // region On the compiled material

    private val material by lazy { StringsAndWiringTestSources.repositoryFile("Android/materials/map3d_vertex.mat").readText() }

    /** What the material's own line makes of [fit]'s two numbers. */
    private fun drawn(fit: NightStreets3D.Fit): List<Float> {
        val t = fit.hue * NightStreets3D.LAMP_MIX
        return list(NightStreets3D.LAMP_WARM.toward(NightStreets3D.LAMP_AMBER, t) * fit.brightness)
    }

    @Test fun theMaterialsLampLineIsTheOneFitted() {
        assertTrue("const vec3 amberPoolLin = vec3(1.0, 0.478, 0.095);" in material)
        assertTrue("vec3 lampCol = mix(vec3(1.0, 0.67, 0.32), amberPoolLin, materialParams.colourGrade.w * 0.65);" in material)
        assertTrue("emissive += lin * lampCol * (0.55 * lights * roadPoolAt(wrappedXZ));" in material)
        assertEquals("colourGrade.w is read there and nowhere else", 1, Regex("colourGrade\\.(w|a)\\b").findAll(material).count())
        for (name in listOf("roughness", "reflectance")) assertTrue(name, "= materialParams.$name;" in material)
        for (region in regions) for (surface in surfaces) for (glow in shares) {
            val fit = NightStreets3D.fit(Map3DStreetLightEngine.onRoads(region, surface, glow).light)
            assertTrue("a light, and not a dark one", fit.brightness > 0f && fit.hue.isFinite())
            assertClose("$region $surface $glow", list(fit.shown).map { it.toDouble() }, drawn(fit), 1e-4)
        }
    }

    @Test fun warmLampsAreDrawnAsTheyAre_andJapansAsCoolAsTheMaterialGoes() {
        fun fitOf(region: StreetRegion, glow: Float, surface: Surface = Surface.DRY) = Map3DStreetLightEngine.onRoads(region, surface, glow).light.let { light ->
            list(light).map { NightStreets3D.linear(it).toDouble() } to NightStreets3D.fit(light)
        }
        for (region in regions - StreetRegion.JAPAN) for (glow in shares) {
            val (wanted, fit) = fitOf(region, glow)
            assertClose("$region $glow", wanted, drawn(fit), 0.012)
        }
        for (glow in shares) for (wet in shares) {
            val (wanted, fit) = fitOf(StreetRegion.JAPAN, glow, Surface(wet, 0f))
            assertEquals("the same white at every hour", fitOf(StreetRegion.JAPAN, 0f, Surface(wet, 0f)).second, fit)
            val (red, _, blue) = drawn(fit)
            assertTrue("blue over red at $glow", blue > red * 1.3f)
            // What the material cannot reach: a little too green, a little less blue (decision 2331).
            assertClose("$glow $wet", wanted, drawn(fit), 0.16)
        }
        val amber = drawn(fitOf(StreetRegion.TAIWAN, 1f).second)
        assertTrue(amber[0] > amber[2] * 4f)
    }

    private fun world(latitude: Double, longitude: Double) = WorldRegionInfo(
        "x", isJapan = false, isOpenForGameplay = true, boundsWidth = 1, boundsHeight = 1,
        anchorLatitudeE7 = (latitude * 1e7).toLong(), anchorLongitudeE7 = (longitude * 1e7).toLong(), portalCount = 0, neighbourCount = 0,
    )

    private fun streets(latitude: Double, longitude: Double, falls: Boolean) =
        NightStreets3D().apply { lookAt(world(latitude, longitude)); step(falls, 0L, isPaused = false, elapsed = 0.016f) }

    @Test fun byDayNothingChanges_andAtNightAWetRoadShines() {
        val rain = streets(25.04, 121.51, falls = true)
        val noon = PhotoLighting3D.floats(12f)
        val shownNoon = rain.weathered(noon)
        for (i in noon.indices) assertEquals("$i", noon[i], shownNoon[i], 0f)
        val byDay = rain.roads(0f, 0f, 0f)
        assertEquals(1f, byDay.shade, 0f)
        assertEquals(NightStreets3D.DRY_ROUGHNESS, byDay.roughness, 0f)
        assertEquals(NightStreets3D.DRY_REFLECTANCE, byDay.reflectance, 0f)
        assertEquals(0, rain.ambientKey(0f))
        val ground = Rgb(0.2f, 0.25f, 0.3f)
        assertSame(ground, rain.bounced(ground, 0f, 0f))

        val dry = streets(25.04, 121.51, falls = false).roads(1f, 1f, 1f)
        val wet = rain.roads(1f, 1f, 1f)
        assertEquals("dry, a road is the city's own", listOf(1f, 0.88f, 0.30f), listOf(dry.shade, dry.roughness, dry.reflectance))
        assertTrue(wet.roughness == NightStreets3D.WET_ROUGHNESS && wet.reflectance > dry.reflectance)
        assertEquals("0.16 r² is iOS's sheen head on", 0.03f, 0.16f * wet.reflectance * wet.reflectance, 1e-6f)
        assertTrue(wet.shade < 1f && wet.brightness < dry.brightness)

        val snow = streets(66.5, 25.73, falls = true).roads(1f, 1f, 1f)
        assertEquals("snow has no sheen", listOf(1f, 0.88f, 0.30f), listOf(snow.shade, snow.roughness, snow.reflectance))
        assertTrue(snow.brightness > dry.brightness * 1.5f)
    }

    @Test fun theGroundThrowsTheLampsColourBackUp() {
        val ground = Rgb(0.2f, 0.25f, 0.3f)
        fun ratio(colour: Rgb) = colour.blue / colour.red
        fun thrown(latitude: Double, longitude: Double, falls: Boolean) = streets(latitude, longitude, falls).bounced(ground, 1f, 1f)
        val taiwan = thrown(25.04, 121.51, false)
        val japan = thrown(34.7, 135.5, false)
        val snow = thrown(66.5, 25.73, true)
        val bare = thrown(66.5, 25.73, false)
        for (colour in listOf(taiwan, japan, snow, bare)) assertEquals("as bright as it was", 0.3f, list(colour).max(), 1e-5f)
        assertTrue(ratio(japan) > ratio(taiwan))
        assertTrue("snow's soft white", ratio(snow) in 1f..1.2f)
        assertEquals("a bare road's in Finland is a warm lamp's", ratio(taiwan), ratio(bare), 1e-5f)
    }

    @Test fun rainComesOverTheGroundInItsOwnTime() {
        val streets = streets(25.04, 121.51, falls = false)
        val dry = streets.ambientKey(1f)
        streets.step(falls = true, second = 1L, isPaused = true, elapsed = 0.1f)
        assertEquals("paused, nothing wets", dry, streets.ambientKey(1f))
        repeat(200) { streets.step(falls = true, second = 1L + it / 10, isPaused = false, elapsed = 0.1f) }
        val half = streets.roads(1f, 1f, 1f)
        assertTrue(half.roughness < 0.88f && half.roughness > NightStreets3D.WET_ROUGHNESS)
        assertNotEquals(dry, streets.ambientKey(1f))
        // An earlier game, or another place, starts as its own day has left it.
        streets.step(falls = false, second = 0L, isPaused = true, elapsed = 0.1f)
        assertEquals(dry, streets.ambientKey(1f))
        val keys = regions.indices.map { at -> listOf(25.04 to 121.51, 22.3 to 114.17, 66.5 to 25.73, 34.7 to 135.5)[at] }
            .map { (latitude, longitude) -> streets(latitude, longitude, falls = false).ambientKey(1f) }
        assertEquals("each region's ambient light is its own", 4, keys.distinct().size)
    }

    // endregion

    // region The mesh, the save and the wiring

    @Test fun theRoadsGoLastAndEveryTriangleStays() {
        val surfaces = intArrayOf(0, 2, 7, 16, 2, 0)
        val vertices = ByteBuffer.allocateDirect(surfaces.size * 3 * GameCoreNative.VERTEX_3D_BYTES).order(ByteOrder.nativeOrder())
        for (vertex in 0 until surfaces.size * 3) vertices.put(vertex * GameCoreNative.VERTEX_3D_BYTES + 32, surfaces[vertex / 3].toByte())
        fun indices(count: Int) = ByteBuffer.allocateDirect(count * 4).order(ByteOrder.nativeOrder()).also { for (i in 0 until count) it.putInt(i) }
        val all = indices(18)
        assertEquals(9, NightStreets3D.moveRoadsLast(vertices, all, 18))
        assertEquals("the caller's place in the buffer stays", 72, all.position())
        assertEquals(listOf(0, 1, 2, 6, 7, 8, 15, 16, 17, 3, 4, 5, 9, 10, 11, 12, 13, 14), (0 until 18).map { all.getInt(it * 4) })
        val land = indices(3)
        assertEquals(0, NightStreets3D.moveRoadsLast(vertices, land, 3))
        assertEquals(listOf(0, 1, 2), (0 until 3).map { land.getInt(it * 4) })
        assertTrue("const int SURF_ROAD               = 2;" in material)
    }

    /** Decision 2592 (AUD-06): corrupt or out-of-bounds vertex/index values never throw IndexOutOfBoundsException. */
    @Test fun moveRoadsLast_handlesOutOfBoundsAndCorruptIndicesSafely() {
        val vertices = ByteBuffer.allocateDirect(6 * GameCoreNative.VERTEX_3D_BYTES).order(ByteOrder.nativeOrder())
        // First 3 vertices are road (surface code 2); next 3 are plain land (surface code 0).
        for (v in 0 until 3) vertices.put(v * GameCoreNative.VERTEX_3D_BYTES + 32, 2.toByte())
        for (v in 3 until 6) vertices.put(v * GameCoreNative.VERTEX_3D_BYTES + 32, 0.toByte())

        fun intBuf(vararg values: Int) = ByteBuffer.allocateDirect(values.size * 4).order(ByteOrder.nativeOrder()).apply {
            for (v in values) putInt(v)
        }

        // Negative, out-of-range, and Int32-multiplication-overflowing vertex indices must not crash.
        val corruptOnly = intBuf(-1, 0, 1, 6, 7, 8, Int.MIN_VALUE, 0, 1, Int.MAX_VALUE, 0, 1, 60_000_000, 0, 1, 120_000_000, 0, 1)
        assertEquals(0, NightStreets3D.moveRoadsLast(vertices, corruptOnly, 18))

        // Mixed: valid road triangle followed by an out-of-bounds triangle still moves the valid road last.
        val mixed = intBuf(0, 1, 2, 999, 1000, 1001)
        assertEquals(3, NightStreets3D.moveRoadsLast(vertices, mixed, 6))
        assertEquals(listOf(999, 1000, 1001, 0, 1, 2), (0 until 6).map { mixed.getInt(it * 4) })

        // indexCount larger than buffer capacity or negative/tiny counts must clamp safely.
        val shortIndices = intBuf(0, 1, 2)
        assertEquals(3, NightStreets3D.moveRoadsLast(vertices, shortIndices, 99))
        assertEquals(0, NightStreets3D.moveRoadsLast(vertices, shortIndices, -6))
        assertEquals(0, NightStreets3D.moveRoadsLast(vertices, shortIndices, 2))

        // Empty or too-short vertex buffers must return 0 safely.
        val emptyVerts = ByteBuffer.allocateDirect(0).order(ByteOrder.nativeOrder())
        val tinyVerts = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder())
        assertEquals(0, NightStreets3D.moveRoadsLast(emptyVerts, shortIndices, 3))
        assertEquals(0, NightStreets3D.moveRoadsLast(tinyVerts, shortIndices, 3))

        // Zero `!!` in NightStreets3D.kt.
        assertFalse("NightStreets3D must not use !!", StringsAndWiringTestSources.source("NightStreets3D.kt").contains("!!"))
    }

    /** Decision 2592 (AUD-09): Android matRoad applies a conservative negative polygon offset against distant Z-fighting. */
    @Test fun roadMaterialUsesConservativeNegativePolygonOffset() {
        assertTrue(NightStreets3D.ROAD_POLYGON_OFFSET_SLOPE.isFinite())
        assertTrue(NightStreets3D.ROAD_POLYGON_OFFSET_CONSTANT.isFinite())
        assertTrue("negative slope pulls road slightly towards eye", NightStreets3D.ROAD_POLYGON_OFFSET_SLOPE in -2f..-0.25f)
        assertTrue("negative constant pulls road slightly towards eye", NightStreets3D.ROAD_POLYGON_OFFSET_CONSTANT in -2f..-0.25f)
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        assertTrue(
            "matRoad must set polygon offset at creation",
            map.contains("setPolygonOffset(NightStreets3D.ROAD_POLYGON_OFFSET_SLOPE, NightStreets3D.ROAD_POLYGON_OFFSET_CONSTANT)"),
        )
    }

    @Test fun theDaysOfRainAreGameCores() {
        fun save(world: String) = """{"version":131,"world":{"lines":[1,2],$world"stations":[]}}""".toByteArray()
        val places = listOf(
            Triple("JP", 347_000_000L, 1_355_000_000L), Triple("HK", 223_000_000L, 1_141_700_000L),
            Triple("FI", 665_000_000L, 257_300_000L), Triple("TW", 250_414_751L, 1_213_111_694L),
        )
        for ((country, latitude, longitude) in places) {
            val rain = MapRain.of(
                save(""""disruptions":{"country":"$country","level":"light","seed":1},"geoAnchor":{"latitude":$latitude,"longitude":$longitude},"""),
            )
            val world = WeatherEngine.World(
                disruptions = HolidayDisruptions.create(HolidayDisruptionLevel.LIGHT, country, 1u), geoAnchor = GeoAnchor.create(latitude, longitude),
            )
            val days = 0L until 730L
            val rainy = days.filter { rain.falls(it * 86_400L + 43_200L) }
            assertEquals(
                country,
                days.filter { day -> WeatherEngine.typhoons(world, day).any { it.isActive(day) } || WeatherEngine.weather(world, day) != WeatherEngine.Weather.CLEAR },
                rainy,
            )
            assertTrue("$country has both: ${rainy.size}", rainy.size in 100..500)
            assertTrue("a game's first days are clear", rainy.first() >= WeatherEngine.CALM_DAYS)
        }
        for (save in listOf(null, ByteArray(0), "{".toByteArray(), save(""), save(""""disruptions":{"country":"??","level":"light","seed":1},"""))) {
            assertFalse((0L..400L).any { MapRain.of(save).falls(it * 86_400L) })
        }
        assertTrue("let sky = world.skyToday" in swift("MapWeather"))
        assertTrue("return typhoons(onDay: today).filter { \$0.isActive(onDay: today) }" in worldSky)
        assertTrue("let today = clock.now.seconds / GameTime.secondsPerDay" in worldSky)
    }

    @Test fun theMapAndTheSessionAreWired() {
        val map = StringsAndWiringTestSources.source("FilamentMap3D.kt")
        val night = map.substringAfter("    private fun applyDayNightLighting(").substringBefore("\n    }\n")
        val steps = listOf(
            "PhotoLighting3D.lent(", "nightStreets.step(frame.rains, frame.seconds,", "val l = nightStreets.weathered(lent)",
            "nightStreets.ambientKey(lights)", "nightStreets.bounced(", "nightStreets.roads(lights, warmGlow, nightFall)",
            "inst.setParameter(\"colourGrade\", gradeR, gradeG, gradeB, roads.hue)", "updateParams(matRoad)",
            "matRoad.setParameter(\"lights\", lights * roads.brightness)",
        ).map(night::indexOf)
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        assertFalse("the night's depth is no hue any more", "gradeB, warmGlow)" in map)
        assertTrue("controller.lightStreetsOf(presetRegion)" in map)
        assertTrue("vb, ib, land, roads).material(1, matRoad)" in map)
        assertTrue("engine.destroyMaterialInstance(matRoad)" in map)

        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue("rains = mapRain?.falls(seconds) == true," in session)
        assertTrue("NightStreets3D.moveRoadsLast(vertices, indices, iCount)" in session)
        val swap = session.substringAfter("    private fun swapActiveWorld(")
        assertTrue("another world's weather is read anew", swap.indexOf("mapRain = null") in 0 until swap.indexOf("readScreenDoors(ctx.world)"))
        val read = session.substringAfter("    private fun readScreenDoors(").substringBefore("\n    }\n")
        assertEquals("one save serves both", 1, Regex("saveWorld\\(").findAll(read).count())
    }

    // endregion
}
