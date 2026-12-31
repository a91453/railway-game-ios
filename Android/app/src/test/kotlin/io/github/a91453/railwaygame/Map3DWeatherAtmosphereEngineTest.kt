package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.security.MessageDigest
import kotlin.math.abs
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereAnchor as Anchor
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereBudgetDecision as BudgetDecision
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereContrastReport as ContrastReport
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereDeviceTier as Tier
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereEngine as Engine
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereKind as Weather
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereRegistry as Registry
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSample as Sample
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSeason as Season
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereVerificationCase as Case

/**
 * Decision 2038: Android's weather, time-of-day and season lighting, held to
 * iOS's (decision 1516) three ways: every test of iOS's
 * `Map3DWeatherAtmosphereTests.swift`, the Swift source read as text, and
 * checksums of what the Swift engine itself answers.
 */
class Map3DWeatherAtmosphereEngineTest {
    private val spec = repository("Sources/GamePresentation/Map3DWeatherAtmosphereSpec.swift")
    private val engine = repository("Sources/GamePresentation/Map3DWeatherAtmosphereEngine.swift")

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun sample(weather: Weather, season: Season, minute: Int): Sample = Engine.sample(weather, season, minute)!!
    private fun <T> List<T>.with(index: Int, change: (T) -> T): List<T> = mapIndexed { i, item -> if (i == index) change(item) else item }

    // iOS's tests: the registry

    @Test fun registryHasNoProblems() = assertEquals(emptyList<String>(), Engine.validateRegistry())

    @Test fun gridHasEveryWeatherAndAnchorOnce() {
        assertEquals(6, Weather.entries.size)
        assertEquals(4, Anchor.entries.size)
        assertEquals(24, Registry.presets.size)
        for (weather in Weather.entries) for (anchor in Anchor.entries) {
            assertEquals("$weather/$anchor", 1, Registry.presets.count { it.weather == weather && it.anchor == anchor })
        }
        assertEquals(Weather.entries, Registry.weatherProfiles.map { it.weather })
        assertEquals(Season.entries, Registry.seasonProfiles.map { it.season })
        assertEquals(Tier.entries, Registry.deviceBudgets.map { it.tier })
    }

    @Test fun specifiedConstants() {
        assertEquals(1_440, Registry.MINUTES_PER_DAY)
        assertEquals(2_600, Registry.MINIMUM_COLOR_TEMPERATURE_K)
        assertEquals(6_800, Registry.MAXIMUM_COLOR_TEMPERATURE_K)
        assertEquals(1_000, Registry.MAXIMUM_SUN_INTENSITY_PERMILLE)
        assertEquals(180, Registry.MINIMUM_AMBIENT_PERMILLE)
        assertEquals(750, Registry.MAXIMUM_AMBIENT_PERMILLE)
        assertEquals(180, Registry.MINIMUM_FOG_START_METERS)
        assertEquals(400, Registry.MINIMUM_FOG_GAP_METERS)
        assertEquals(780, Registry.MAX_FOG_OPACITY_CEILING_PERMILLE)
        assertEquals(400, Registry.NEAR_CHECK_DISTANCE_METERS)
        assertEquals(18, Registry.MINIMUM_CONTRAST_LUMA_STEPS)
        val weights = listOf(Registry.LUMA_WEIGHT_RED, Registry.LUMA_WEIGHT_GREEN, Registry.LUMA_WEIGHT_BLUE)
        assertEquals(listOf(2_126, 7_152, 722), weights)
        assertEquals(10_000, Registry.LUMA_WEIGHT_TOTAL)
        assertEquals(Registry.LUMA_WEIGHT_TOTAL, weights.sum())
        assertEquals(listOf(330, 720, 1_080, 1_350), Registry.anchorTimes.map { it.minuteOfDay })
        assertEquals(setOf(1_024, 2_048, 4_096), Registry.shadowCosts.map { it.size }.toSet())
    }

    @Test fun everyCellHoldsItsGuards() {
        for (preset in Registry.presets) {
            val name = "${preset.weather}/${preset.anchor}"
            assertTrue(name, preset.ambientIntensityPermille in 180..750)
            assertTrue(name, preset.fogStartMeters >= 180)
            assertTrue(name, preset.fogEndMeters - preset.fogStartMeters >= 400)
            assertTrue(name, preset.colorTemperatureK in 2_600..6_800)
            assertTrue(name, preset.sunIntensityPermille in 0..1_000)
            assertTrue(name, preset.sunIntensityPermille + preset.ambientIntensityPermille <= Registry.EXPOSURE_CEILING_PERMILLE)
            assertEquals(name, emptyList<String>(), Engine.validate(preset))
        }
        for (profile in Registry.weatherProfiles) assertTrue("${profile.weather}", profile.maxFogOpacityPermille <= 780)
    }

    // iOS's tests: the day round the clock

    @Test fun seasonsMoveSunriseAndSunsetBy45Minutes() {
        fun minutes(season: Season) = Engine.anchorTimes(season).map { it.minuteOfDay }
        assertEquals(listOf(330, 720, 1_080, 1_350), minutes(Season.SPRING))
        assertEquals(listOf(330, 720, 1_080, 1_350), minutes(Season.AUTUMN))
        assertEquals(listOf(285, 720, 1_125, 1_350), minutes(Season.SUMMER))
        assertEquals(listOf(375, 720, 1_035, 1_350), minutes(Season.WINTER))
    }

    /** Spring moves nothing and pushes no fog; only the sun is scaled (950 permille). */
    @Test fun anchorsGiveTheirCellInSpring() {
        for (preset in Registry.presets) {
            val s = sample(preset.weather, Season.SPRING, Registry.anchorTimes.first { it.anchor == preset.anchor }.minuteOfDay)
            assertEquals(preset.anchor, s.fromAnchor)
            assertEquals(0, s.elapsedMinutes)
            assertEquals(preset.colorTemperatureK, s.colorTemperatureK)
            assertEquals(preset.ambientIntensityPermille, s.ambientIntensityPermille)
            assertEquals(preset.sunIntensityPermille * 950 / 1_000, s.sunIntensityPermille)
            assertEquals(preset.skyTintRGB, s.skyTintRGB)
            assertEquals(preset.fogColorRGB, s.fogColorRGB)
            assertEquals(preset.fogStartMeters, s.fogStartMeters)
            assertEquals(preset.fogEndMeters, s.fogEndMeters)
        }
    }

    @Test fun everyMinuteOfEverySeasonHoldsTheGuards() {
        for (weather in Weather.entries) for (season in Season.entries) for (minute in 0 until 1_440) {
            val s = sample(weather, season, minute)
            val name = "$weather/$season@$minute"
            assertTrue(name, s.ambientIntensityPermille >= 180)
            assertTrue(name, s.fogStartMeters >= 180)
            assertTrue(name, s.fogEndMeters - s.fogStartMeters >= 400)
            assertTrue(name, s.maxFogOpacityPermille <= 780)
            assertEquals(name, emptyList<String>(), Engine.validate(s))
        }
    }

    @Test fun midnightHasNoJump() {
        for (weather in Weather.entries) for (season in Season.entries) {
            val before = sample(weather, season, 1_439)
            val after = sample(weather, season, 0)
            assertEquals(Anchor.NIGHT, before.fromAnchor)
            assertEquals(Anchor.NIGHT, after.fromAnchor)
            assertEquals(before.elapsedMinutes + 1, after.elapsedMinutes)
            assertEquals(before.spanMinutes, after.spanMinutes)
            assertNoJump("$weather/$season", before, after, stepBounds(weather, season))
        }
        // Minute 1,440 is midnight again, and a negative minute counts back.
        assertEquals(sample(Weather.CLEAR, Season.SPRING, 0), sample(Weather.CLEAR, Season.SPRING, 1_440))
        assertEquals(sample(Weather.CLEAR, Season.SPRING, 1_439), sample(Weather.CLEAR, Season.SPRING, -1))
    }

    @Test fun noMinuteJumpsAnywhereInTheDay() {
        for (weather in Weather.entries) for (season in Season.entries) {
            val bounds = stepBounds(weather, season)
            var previous = sample(weather, season, 1_439)
            for (minute in 0 until 1_440) {
                val current = sample(weather, season, minute)
                assertNoJump("$weather/$season@$minute", previous, current, bounds)
                previous = current
            }
        }
    }

    @Test fun eachSegmentIsMonotone() {
        val times = Engine.anchorTimes(Season.SPRING).map { it.minuteOfDay }
        for (weather in Weather.entries) for ((start, end) in times.zipWithNext()) {
            val kelvins = (start..end).map { sample(weather, Season.SPRING, it).colorTemperatureK }
            assertEquals("$weather@$start", if (kelvins.last() >= kelvins.first()) kelvins.sorted() else kelvins.sortedDescending(), kelvins)
        }
    }

    @Test fun floorDivisionRoundsDown() {
        assertEquals(3, Engine.floorDiv(7, 2))
        assertEquals(-4, Engine.floorDiv(-7, 2))
        assertEquals(-3, Engine.floorDiv(-6, 2))
        assertEquals(5_564, Engine.lerp(6_200, 3_200, elapsed = 89, span = 420))
    }

    // iOS's tests: fog and readability

    @Test fun fogFactorIsLinearAndClamped() {
        assertEquals(0, Engine.fogFactorPermille(100, 180, 620, 760))
        assertEquals(500, Engine.fogFactorPermille(400, 180, 620, 760))
        assertEquals(760, Engine.fogFactorPermille(5_000, 180, 620, 760))
        assertEquals(0x808080, Engine.blend(0x000000, 0xFFFFFF, 500))
        assertEquals(0x123456, Engine.blend(0x123456, 0xABCDEF, 0))
    }

    @Test fun rec709Luma() {
        assertEquals(255, Engine.luma(0xFFFFFF))
        assertEquals(0, Engine.luma(0x000000))
        assertEquals(182, Engine.luma(0x00FF00))
        assertEquals(54, Engine.luma(0xFF0000))
        assertEquals(18, Engine.luma(0x0000FF))
    }

    @Test fun stainlessTrainInMistAt400mNeedsALift() {
        val report = Engine.contrast(0xC8CCD0, Registry.NEAR_CHECK_DISTANCE_METERS, sample(Weather.MORNING_MIST, Season.SPRING, 330))
        assertTrue(report.contrastLiftRequired)
        assertEquals("liftRequired", report.verdict)
        assertEquals(12, report.contrast)
        assertEquals(-6, report.suggestedLiftSteps)
        assertTrue(report.liftedContrast >= Registry.MINIMUM_CONTRAST_LUMA_STEPS)
        // An orange livery in heavy rain stands out without help.
        assertFalse(Engine.contrast(0xE8532B, 400, sample(Weather.HEAVY_RAIN, Season.SUMMER, 930)).contrastLiftRequired)
    }

    /** However far, at most 780 permille of the fog: a black silhouette keeps some of itself. */
    @Test fun fogNeverSwallowsAColourWhole() {
        for (weather in Weather.entries) {
            val s = sample(weather, Season.SPRING, 330)
            val report = Engine.contrast(0x000000, 100_000, s)
            assertTrue(report.fogFactorPermille <= 780)
            assertNotEquals("$weather", s.fogColorRGB, report.shownRGB)
        }
    }

    // iOS's tests: devices

    @Test fun everyTierStaysInsideItsBudget() {
        for (tier in Tier.entries) for (weather in Weather.entries) for (snow in listOf(false, true)) {
            val d = Engine.budget(tier, weather, snow)!!
            assertTrue("$tier/$weather/$snow", d.costUnits <= d.budgetUnits)
            assertNotEquals("overBudget", d.verdict)
            assertTrue(d.shadowMapSize in setOf(1_024, 2_048, 4_096))
        }
    }

    @Test fun heavyRainDegradesOnFourGigabytes() {
        val old = Engine.budget(Tier.GB4, Weather.HEAVY_RAIN, snow = false)!!
        assertEquals(900, old.particles)
        assertFalse(old.wetRoadReflection)
        assertEquals(1_024, old.shadowMapSize)
        assertEquals("degraded", old.verdict)
        val top = Engine.budget(Tier.GB12_PLUS, Weather.HEAVY_RAIN, snow = false)!!
        assertEquals(4_000, top.particles)
        assertTrue(top.wetRoadReflection)
        assertEquals(4_096, top.shadowMapSize)
        assertEquals("full", top.verdict)
        val snow = Engine.budget(Tier.GB12_PLUS, Weather.HEAVY_RAIN, snow = true)!!
        assertEquals(2_400, snow.demand)
        assertFalse(snow.wetRoadReflection)
        val dry = Engine.budget(Tier.GB4, Weather.CLEAR, snow = false)!!
        assertEquals(0, dry.particles)
        assertEquals("full", dry.verdict)
        // More memory never draws less rain.
        val caps = Tier.entries.map { Engine.budget(it, Weather.HEAVY_RAIN, snow = false)!!.particles }
        assertEquals(caps.sorted(), caps)
    }

    // iOS's tests: guard rejections, the sixteen cases, the scenarios

    @Test fun invalidConfigurationsAreRejected() {
        val noon = Engine.preset(Weather.CLEAR, Anchor.NOON)!!
        val night = Engine.preset(Weather.HEAVY_RAIN, Anchor.NIGHT)!!
        fun problems(preset: Map3DWeatherAtmospherePreset, field: String, value: Int) =
            Engine.validate(Engine.tampered(preset, field, value)!!)
        assertEquals(listOf("fogStartBelowMinimum"), problems(noon, "fogStartMeters", 150))
        assertEquals(listOf("ambientBelowMinimum"), problems(night, "ambientIntensityPermille", 120))
        assertEquals(listOf("fogGapBelowMinimum"), problems(night, "fogEndMeters", 500))
        assertEquals(listOf("colorTemperatureOutOfRange"), problems(noon, "colorTemperatureK", 7_200))
        assertEquals(listOf("fogLumaOutOfBand"), problems(noon, "fogColorRGB", 0xFFFFFF))
        assertNull(Engine.tampered(noon, "noSuchField", 0))
    }

    @Test fun sixteenCasesWordForWord() {
        assertEquals(16, Registry.cases.size)
        assertEquals(16, Registry.cases.map { it.id }.toSet().size)
        for (item in Registry.cases) assertEquals(item.id, item.expected, Engine.format(item))
    }

    @Test fun casesMatchTheDecisionWordForWord() {
        val text = repository("docs/decisions/1516.md")
        val lines = text.substringAfter("<!-- cases -->\n```text\n", "").substringBefore("\n```").lines()
        assertEquals(Registry.cases.map { it.expected }, lines)
        assertTrue(text.startsWith("### 1516. "))
    }

    @Test fun scenariosStandForTheirCases() {
        assertEquals(12, Registry.scenarios.size)
        val byId = Registry.cases.associateBy { it.id }
        for (scenario in Registry.scenarios) {
            assertEquals(scenario.id, scenario.caseIDs.map { Engine.verdict(Engine.format(byId.getValue(it))) }, scenario.expectedVerdicts)
        }
    }

    @Test fun everyGameDefaultIsPending() {
        val pending = Registry.pendingKeys
        assertEquals(Registry.provenance.count { it.kind == Map3DWeatherAtmosphereProvenanceKind.GAME_DEFAULT }, pending.size)
        for (weather in Weather.entries) {
            assertTrue("fog-distance-${weather.raw}" in pending)
            assertTrue("sun-intensity-${weather.raw}" in pending)
        }
        for (tier in Tier.entries) assertTrue("particle-cap-${tier.raw}" in pending)
        assertTrue(Registry.provenance.any { it.kind == Map3DWeatherAtmosphereProvenanceKind.EXACT_MATH && it.key == "rec709-luma" })
    }

    @Test fun tamperedTablesAreCaught() {
        val table = Registry.table
        fun caught(problem: String, changed: Map3DWeatherAtmosphereTable) = assertTrue(problem, problem in Engine.validateRegistry(changed))
        caught("preset:clear/dawn:ambientBelowMinimum", table.copy(presets = table.presets.with(0) { it.copy(ambientIntensityPermille = 170) }))
        caught("missingPreset:morningMist/night", table.copy(presets = table.presets.dropLast(1)))
        caught("maxFogOpacityAboveCeiling:heavyRain", table.copy(weatherProfiles = table.weatherProfiles.with(4) { it.copy(maxFogOpacityPermille = 900) }))
        caught("seasonFogInvalid:winter", table.copy(seasonProfiles = table.seasonProfiles.with(3) { it.copy(fogDistancePermille = 900) }))
        caught("overBudget:gb4/heavyRain/rain", table.copy(deviceBudgets = table.deviceBudgets.with(0) { it.copy(particleCap = 5_000) }))
        caught("reflectionOnLowestTier", table.copy(deviceBudgets = table.deviceBudgets.with(0) { it.copy(reflectionInHeavyRain = true) }))
        val cases = Registry.cases.with(0) { it.copy(expected = it.expected + " ") }
        assertTrue("caseMismatch:C01" in Engine.validateRegistry(cases = cases))
    }

    // The Swift source: a number, row, name or rule changed on iOS turns these red until it is ported

    @Test fun theConstantsAreIoss() {
        val ios = Regex("""public static let (\w+)(?:: Int)? = (-?[\d_]+)$""", RegexOption.MULTILINE).findAll(spec)
            .associate { constantName(it.groupValues[1]) to number(it.groupValues[2]) }
        val here = Registry::class.java.declaredFields
            .filter { Modifier.isStatic(it.modifiers) && it.type == Int::class.javaPrimitiveType && !it.name.startsWith("$") }
            .associate { it.isAccessible = true; it.name to it.getInt(null) }
        assertTrue("${ios.size} constants read", ios.size >= 24)
        assertEquals(ios.toSortedMap(), here.toSortedMap())
    }

    @Test fun theNamesAreIoss() {
        fun <E : Enum<E>> check(name: String, entries: List<E>, raw: (E) -> String) {
            val body = spec.substringAfter("public enum $name: String", "").substringBefore("\n}")
            val ios = Regex("""^    case (\w+)$""", RegexOption.MULTILINE).findAll(body).map { it.groupValues[1] }.toList()
            assertEquals(name, ios, entries.map(raw))
            assertEquals(name, ios.map(::constantName), entries.map { it.name })
        }
        check("Map3DWeatherAtmosphereKind", Weather.entries) { it.raw }
        check("Map3DWeatherAtmosphereAnchor", Anchor.entries) { it.raw }
        check("Map3DWeatherAtmosphereSeason", Season.entries) { it.raw }
        check("Map3DWeatherAtmosphereDeviceTier", Tier.entries) { it.raw }
        check("Map3DWeatherAtmosphereCaseKind", Map3DWeatherAtmosphereCaseKind.entries) { it.raw }
        check("Map3DWeatherAtmosphereProvenanceKind", Map3DWeatherAtmosphereProvenanceKind.entries) { it.raw }
    }

    @Test fun theFieldsAreIoss() {
        val structs = Regex("""public struct (\w+): .*?\n}""", RegexOption.DOT_MATCHES_ALL).findAll(spec + "\n" + engine).toList()
        assertEquals(13, structs.size)
        for (struct in structs) {
            val name = struct.groupValues[1]
            val ios = Regex("""^    public var (\w+): [^{\n]+$""", RegexOption.MULTILINE).findAll(struct.value).map { it.groupValues[1] }.toList()
            val here = Class.forName("io.github.a91453.railwaygame.$name").declaredFields.filterNot { Modifier.isStatic(it.modifiers) }.map { it.name }
            assertEquals(name, ios, here)
        }
    }

    @Test fun theTablesAreIoss() {
        val table = Map3DWeatherAtmosphereTable(
            anchorTimes = rows("anchorTimes").map { Map3DWeatherAtmosphereAnchorTime(it.anchor(), it.int("minuteOfDay")) },
            presets = rows("presets").map {
                Map3DWeatherAtmospherePreset(
                    it.weather(), it.anchor(), it.int("colorTemperatureK"), it.int("sunIntensityPermille"), it.int("ambientIntensityPermille"),
                    it.int("skyTintRGB"), it.int("fogColorRGB"), it.int("fogStartMeters"), it.int("fogEndMeters"),
                )
            },
            weatherProfiles = rows("weatherProfiles").map {
                Map3DWeatherAtmosphereWeatherProfile(it.weather(), it.int("maxFogOpacityPermille"), it.int("precipitationDemand"))
            },
            seasonProfiles = rows("seasonProfiles").map {
                Map3DWeatherAtmosphereSeasonProfile(
                    season(it.getValue("season")), it.int("dawnShiftMinutes"), it.int("duskShiftMinutes"),
                    it.int("colorTemperatureShiftK"), it.int("sunIntensityPermille"), it.int("fogDistancePermille"),
                )
            },
            deviceBudgets = rows("deviceBudgets").map {
                Map3DWeatherAtmosphereDeviceBudget(
                    tier(it.getValue("tier")), it.int("particleCap"), it.int("shadowMapSize"), it.int("degradedShadowMapSize"),
                    it.getValue("reflectionInLightRain").toBooleanStrict(), it.getValue("reflectionInHeavyRain").toBooleanStrict(),
                    it.int("frameBudgetUnits"),
                )
            },
            shadowCosts = rows("shadowCosts").map { Map3DWeatherAtmosphereShadowCost(it.int("size"), it.int("costUnits")) },
        )
        assertEquals(table.anchorTimes, Registry.anchorTimes)
        assertEquals(table.presets, Registry.presets)
        assertEquals(table.weatherProfiles, Registry.weatherProfiles)
        assertEquals(table.seasonProfiles, Registry.seasonProfiles)
        assertEquals(table.deviceBudgets, Registry.deviceBudgets)
        assertEquals(table.shadowCosts, Registry.shadowCosts)
        assertEquals(table, Registry.table)
    }

    @Test fun theCasesScenariosAndSourcesAreIoss() {
        val cases = block("cases").map { line ->
            val names = Regex(""", \.(\w+)""").findAll(line.substringBefore(", expected: ")).map { it.groupValues[1] }.toList()
            val id = line.substringAfter("(\"").substringBefore('"')
            val fields = fields(line)
            val expected = text(fields.getValue("expected"))
            when (val kind = line.substringAfter('.').substringBefore('(')) {
                "sample" -> Case.sample(id, weather(names[0]), season(names[1]), fields.int("minute"), expected)
                "contrast" -> Case.contrast(id, weather(names[0]), season(names[1]), fields.int("minute"), fields.int("rgb"), fields.int("distance"), expected)
                "budget" -> Case.budget(id, tier(names[0]), weather(names[1]), fields.getValue("snow").toBooleanStrict(), expected)
                "reject" -> Case.reject(id, weather(names[0]), anchor(names[1]), text(fields.getValue("field")), fields.int("value"), expected)
                else -> error(kind)
            }
        }
        assertEquals(cases, Registry.cases)
        val scenarios = rows("scenarios").map {
            Map3DWeatherAtmosphereScenario(
                text(it.getValue("id")), text(it.getValue("title")), text(it.getValue("region")),
                texts(it.getValue("caseIDs")), texts(it.getValue("expectedVerdicts")),
            )
        }
        assertEquals(scenarios, Registry.scenarios)
        val provenance = rows("provenance").map { row ->
            val kind = Map3DWeatherAtmosphereProvenanceKind.entries.first { it.raw == row.getValue("kind").removePrefix(".") }
            Map3DWeatherAtmosphereProvenance(text(row.getValue("key")), kind, text(row.getValue("note")))
        }
        assertEquals(provenance, Registry.provenance)
    }

    /**
     * Each function of the Swift engine, without its comments and spacing, by
     * its checksum. When one is red: port what changed in it, and only then
     * put the new checksum here (and [theAnswersAreTheSwiftEngines]' if the
     * answers moved).
     */
    @Test fun theRulesAreTheOnesPorted() {
        val code = engine.replace(Regex("//.*"), "").split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
        val parts = code.split(Regex("""public static func (?=\w)"""))
        val found = parts.mapIndexed { index, part ->
            val name = if (index == 0) "types" else part.takeWhile { it.isLetterOrDigit() }
            val digest = MessageDigest.getInstance("SHA-256").digest(part.trim().toByteArray())
            name + " " + digest.take(6).joinToString("") { "%02x".format(it) }
        }
        assertEquals(PORTED_RULES.trimIndent(), found.joinToString("\n"))
    }

    /**
     * The checksums of the Swift engine's own answers, from compiling the two
     * Swift files with Swift 6.4.4 and running these same loops: every minute
     * of every season and weather, 88,704 colours in the fog, 48 budgets.
     */
    @Test fun theAnswersAreTheSwiftEngines() {
        val samples = Checksum()
        val contrasts = Checksum()
        val budgets = Checksum()
        val s = Sample()
        val r = ContrastReport()
        for (weather in Weather.entries) for (season in Season.entries) for (minute in 0 until 1_440) {
            assertSame(s, Engine.sample(weather, season, minute, out = s))
            samples.add(s.fromAnchor.raw)
            samples.add(s.toAnchor.raw)
            for (value in intArrayOf(
                s.minuteOfDay, s.elapsedMinutes, s.spanMinutes, s.colorTemperatureK, s.sunIntensityPermille, s.ambientIntensityPermille,
                s.skyTintRGB, s.fogColorRGB, s.fogStartMeters, s.fogEndMeters, s.maxFogOpacityPermille,
            )) samples.add(value)
            if (minute % 30 != 0) continue
            for (colour in intArrayOf(0x000000, 0xFFFFFF, 0xC8CCD0, 0xE8532B, 0x2F6DB5, 0x6E747B, 0x808080)) {
                for (distance in intArrayOf(-1_000, 0, 179, 180, 181, 400, 1_000, 2_500, 9_000, 100_000, Int.MAX_VALUE)) {
                    assertSame(r, Engine.contrast(colour, distance, s, r))
                    for (value in intArrayOf(
                        r.fogFactorPermille, r.shownRGB, r.lumaShown, r.lumaFog, r.contrast, r.suggestedLiftSteps, r.liftedRGB, r.liftedContrast,
                    )) contrasts.add(value)
                    contrasts.add(r.verdict)
                }
            }
        }
        val d = BudgetDecision()
        for (tier in Tier.entries) for (weather in Weather.entries) for (snow in listOf(false, true)) {
            assertSame(d, Engine.budget(tier, weather, snow, out = d))
            for (value in intArrayOf(d.demand, d.particles, if (d.wetRoadReflection) 1 else 0, d.shadowMapSize, d.costUnits, d.budgetUnits)) budgets.add(value)
            budgets.add(d.verdict)
        }
        assertEquals("c9758d27cadb4caf", samples.hex())
        assertEquals("441df350c6b1176", contrasts.hex())
        assertEquals("f86207cebca24c50", budgets.hex())
    }

    // The edges

    @Test fun anyMinuteIsTakenRoundTheClock() {
        assertEquals(0, Engine.normalizedMinute(-1_440))
        assertEquals(1_439, Engine.normalizedMinute(-1))
        for (minute in listOf(Int.MIN_VALUE, Int.MIN_VALUE + 1, -1_441, 1_441, Int.MAX_VALUE)) {
            val normal = Math.floorMod(minute, 1_440)
            assertEquals(normal, Engine.normalizedMinute(minute))
            assertEquals(sample(Weather.HEAVY_RAIN, Season.WINTER, normal), sample(Weather.HEAVY_RAIN, Season.WINTER, minute))
        }
        assertEquals("00:00", Engine.hhmm(1_440))
        assertEquals("23:59", Engine.hhmm(-1))
        assertEquals("09:05", Engine.hhmm(545))
    }

    @Test fun theMinutesAroundEachAnchorChangeSegment() {
        for (season in Season.entries) {
            val times = Engine.anchorTimes(season)
            for ((index, time) in times.withIndex()) {
                val before = times[(index + 3) % 4]
                val at = sample(Weather.CLEAR, season, time.minuteOfDay)
                val earlier = sample(Weather.CLEAR, season, time.minuteOfDay - 1)
                assertEquals(listOf(time.anchor, times[(index + 1) % 4].anchor, 0), listOf(at.fromAnchor, at.toAnchor, at.elapsedMinutes))
                assertEquals(listOf(before.anchor, time.anchor), listOf(earlier.fromAnchor, earlier.toAnchor))
                assertEquals(earlier.spanMinutes - 1, earlier.elapsedMinutes)
            }
        }
    }

    @Test fun theFarthestDistancesDoNotOverflow() {
        assertEquals(0, Engine.fogFactorPermille(Int.MIN_VALUE, 180, 620, 760))
        assertEquals(760, Engine.fogFactorPermille(Int.MAX_VALUE, 180, 620, 760))
        assertEquals(760, Engine.fogFactorPermille(Int.MAX_VALUE, Int.MIN_VALUE, Int.MAX_VALUE, 760))
        // 2,147,484 m times 1,000 is past what 32 bits hold.
        assertEquals(780, Engine.fogFactorPermille(2_147_484, 200, 950, 780))
        assertEquals(Int.MAX_VALUE, Engine.lerp(Int.MIN_VALUE, Int.MAX_VALUE, 1_440, 1_440))
        assertEquals(Int.MIN_VALUE, Engine.lerp(Int.MIN_VALUE, Int.MAX_VALUE, 0, 1_440))
        val noon = Engine.preset(Weather.CLEAR, Anchor.NOON)!!
        assertEquals(listOf("fogGapBelowMinimum"), Engine.validate(noon.copy(fogEndMeters = Int.MIN_VALUE)))
        assertEquals(listOf("sunIntensityOutOfRange", "exposureAboveCeiling"), Engine.validate(noon.copy(sunIntensityPermille = Int.MAX_VALUE)))
    }

    @Test fun fogWithoutAGapIsAWallNotADivisionByZero() {
        assertEquals(0, Engine.fogFactorPermille(500, 500, 500, 760))
        assertEquals(760, Engine.fogFactorPermille(501, 500, 500, 760))
        assertEquals(760, Engine.fogFactorPermille(501, 500, 100, 760))
        // A ceiling below zero is given back as it is, as iOS does; coerceIn would throw.
        assertEquals(-5, Engine.fogFactorPermille(501, 500, 900, -5))
        assertThrows(IllegalArgumentException::class.java) { Engine.floorDiv(1, 0) }
        assertThrows(IllegalArgumentException::class.java) { Engine.floorDiv(1, -1) }
    }

    @Test fun coloursStayColours() {
        assertEquals(0xFF0000, Engine.rgb(300, -1, 0))
        assertEquals(0xABCDEF, Engine.blend(0x123456, 0xABCDEF, 1_000))
        assertEquals(0xFFFFFF, Engine.blend(0xFFFFFF, 0x000000, Int.MIN_VALUE))
        assertEquals(0xEF - 0xAB, Engine.chroma(0xABCDEF))
        assertEquals(0xC7 - 0x12, Engine.chroma(0x56C712))
        assertEquals("#00000F", Engine.hex(0x0F))
        assertEquals("#FFFFFF", Engine.hex(-1))
    }

    /** Fog too dark or too bright for 18 steps: the lift runs out at black or white. */
    @Test fun aLiftThatRunsOutSaysSo() {
        fun lift(colour: Int, fog: Int) = Engine.contrast(colour, 0, Sample(fogColorRGB = fog, fogStartMeters = 180, fogEndMeters = 620))
        val black = lift(0x020202, 0x050505)
        assertEquals(listOf("liftSaturated", -15, 0x000000, 5), listOf(black.verdict, black.suggestedLiftSteps, black.liftedRGB, black.liftedContrast))
        val white = lift(0xFDFDFD, 0xFAFAFA)
        assertEquals(listOf("liftSaturated", 15, 0xFFFFFF, 5), listOf(white.verdict, white.suggestedLiftSteps, white.liftedRGB, white.liftedContrast))
        // The same as the fog: a bright one is darkened, a dark one lightened, from 128 on.
        assertEquals(-18, lift(0x808080, 0x808080).suggestedLiftSteps)
        assertEquals(18, lift(0x7F7F7F, 0x7F7F7F).suggestedLiftSteps)
        // 18 steps apart is enough, 17 is not.
        assertEquals("ok", lift(0x6E6E6E, 0x808080).verdict)
        assertEquals("liftRequired", lift(0x6F6F6F, 0x808080).verdict)
    }

    @Test fun snowMirrorsNothingAndLosesNothingByIt() {
        val decisions = Tier.entries.map { tier -> Engine.budget(tier, Weather.LIGHT_RAIN, snow = true)!! }
        assertEquals(listOf(720, 720, 720, 720), decisions.map { it.particles })
        assertTrue(decisions.none { it.wetRoadReflection })
        assertEquals(listOf("degraded", "degraded", "degraded", "full"), decisions.map { it.verdict })
        assertTrue(Engine.budget(Tier.GB6, Weather.LIGHT_RAIN, snow = false)!!.wetRoadReflection)
        assertFalse(Engine.budget(Tier.GB6, Weather.HEAVY_RAIN, snow = false)!!.wetRoadReflection)
        // Only the mirror lost is still a loss.
        val mirrorless = Registry.table.copy(deviceBudgets = Registry.deviceBudgets.with(3) { it.copy(reflectionInHeavyRain = false) })
        assertEquals("degraded", Engine.budget(Tier.GB12_PLUS, Weather.HEAVY_RAIN, false, mirrorless)!!.verdict)
    }

    /** A table that lacks something answers `null` and leaves the caller's object alone. */
    @Test fun aBrokenTableGivesNothing() {
        val table = Registry.table
        val before = sample(Weather.OVERCAST, Season.AUTUMN, 100)
        val out = before.copy()
        for (broken in listOf(
            table.copy(anchorTimes = emptyList()), table.copy(anchorTimes = table.anchorTimes.take(1)), table.copy(presets = emptyList()),
            table.copy(presets = table.presets.filter { it.anchor != Anchor.DUSK }), table.copy(weatherProfiles = emptyList()),
            table.copy(seasonProfiles = emptyList()),
        )) {
            assertNull(Engine.sample(Weather.CLEAR, Season.SPRING, 800, broken, out))
            assertEquals(before, out)
        }
        // The last anchor a whole day after the first: before the first there is no span to divide by.
        val dayApart = table.copy(anchorTimes = listOf(Map3DWeatherAtmosphereAnchorTime(Anchor.NOON, 720), Map3DWeatherAtmosphereAnchorTime(Anchor.NIGHT, 2_160)))
        assertNull(Engine.sample(Weather.CLEAR, Season.SPRING, 100, dayApart, out))
        assertEquals(before, out)
        assertNotNull(Engine.sample(Weather.CLEAR, Season.SPRING, 800, dayApart))
        val decision = Engine.budget(Tier.GB8, Weather.LIGHT_RAIN, snow = false)!!
        val kept = decision.copy()
        for (broken in listOf(table.copy(deviceBudgets = emptyList()), table.copy(weatherProfiles = emptyList()), table.copy(shadowCosts = emptyList()))) {
            assertNull(Engine.budget(Tier.GB4, Weather.CLEAR, true, broken, decision))
            assertEquals(kept, decision)
        }
        assertNull(Engine.shadowCost(512))
        assertEquals(160, Engine.shadowCost(2_048))
        assertEquals("C01 sample unavailable", Engine.format(Registry.cases[0], table.copy(presets = emptyList())))
        assertEquals("", Engine.verdict("C01 sample unavailable"))
    }

    @Test fun everyOtherProblemOfTheRegistryIsFound() {
        val table = Registry.table
        fun problems(changed: Map3DWeatherAtmosphereTable) = Engine.validateRegistry(changed, cases = Registry.cases)
        fun season(change: (Map3DWeatherAtmosphereSeasonProfile) -> Map3DWeatherAtmosphereSeasonProfile) =
            problems(table.copy(seasonProfiles = table.seasonProfiles.with(1, change)))
        fun device(index: Int, change: (Map3DWeatherAtmosphereDeviceBudget) -> Map3DWeatherAtmosphereDeviceBudget) =
            problems(table.copy(deviceBudgets = table.deviceBudgets.with(index, change)))
        assertTrue("anchorsNotInOrder" in problems(table.copy(anchorTimes = table.anchorTimes.reversed())))
        assertTrue("anchorMinutesInvalid" in problems(table.copy(anchorTimes = table.anchorTimes.with(3) { it.copy(minuteOfDay = 1_440) })))
        assertTrue("anchorMinutesInvalid" in problems(table.copy(anchorTimes = table.anchorTimes.with(1) { it.copy(minuteOfDay = 330) })))
        assertTrue("duplicatePreset:clear/dawn" in problems(table.copy(presets = table.presets + table.presets[0])))
        assertTrue("weatherProfileCount:clear" in problems(table.copy(weatherProfiles = table.weatherProfiles.drop(1))))
        assertTrue("precipitationDemandInvalid:clear" in problems(table.copy(weatherProfiles = table.weatherProfiles.with(0) { it.copy(precipitationDemand = 1) })))
        assertTrue("seasonProfileCount:winter" in problems(table.copy(seasonProfiles = table.seasonProfiles.dropLast(1))))
        assertTrue("seasonShiftTooLarge:summer" in season { it.copy(dawnShiftMinutes = -91) })
        assertTrue("seasonShiftTooLarge:summer" in season { it.copy(duskShiftMinutes = Int.MIN_VALUE) })
        assertFalse("seasonShiftTooLarge:summer" in season { it.copy(dawnShiftMinutes = -90, duskShiftMinutes = 90) })
        assertTrue("seasonSunInvalid:summer" in season { it.copy(sunIntensityPermille = 0) })
        assertTrue("seasonAnchorsOutOfOrder:summer" in season { it.copy(dawnShiftMinutes = 390) })
        assertTrue("shadowSizesInvalid" in problems(table.copy(shadowCosts = table.shadowCosts.drop(1))))
        assertTrue("budgetUnavailable:gb4/lightRain/rain" in problems(table.copy(shadowCosts = table.shadowCosts.drop(1))))
        assertTrue("deviceBudgetCount:gb8" in problems(table.copy(deviceBudgets = table.deviceBudgets.filter { it.tier != Tier.GB8 })))
        assertTrue("shadowMapInvalid:gb4" in device(0) { it.copy(degradedShadowMapSize = 4_096) })
        assertTrue("particleCapNotIncreasing:gb6" in device(1) { it.copy(particleCap = 899) })
        val twice = Registry.cases.with(1) { Registry.cases[0] }
        assertTrue("duplicateCaseID" in Engine.validateRegistry(cases = twice))
        assertTrue("caseCount" in Engine.validateRegistry(cases = Registry.cases.dropLast(1)))
        assertTrue("scenarioUnknownCase:S12:C16" in Engine.validateRegistry(cases = Registry.cases.dropLast(1)))
        assertTrue("scenarioCount" in Engine.validateRegistry(scenarios = Registry.scenarios.dropLast(1)))
        assertTrue("scenarioShape:S01" in Engine.validateRegistry(scenarios = Registry.scenarios.with(0) { it.copy(expectedVerdicts = emptyList()) }))
        assertTrue("scenarioVerdict:S02:C05" in Engine.validateRegistry(scenarios = Registry.scenarios.with(1) { it.copy(expectedVerdicts = listOf("full")) }))
        assertTrue("duplicateProvenanceKey" in Engine.validateRegistry(provenance = Registry.provenance + Registry.provenance[0]))
        assertTrue("noPendingGameDefaults" in Engine.validateRegistry(provenance = emptyList()))
    }

    // The frame loop

    @Test fun withoutAnObjectEachCallGivesItsOwn() {
        val first = sample(Weather.CLEAR, Season.SPRING, 0)
        val kept = first.copy()
        assertNotSame(first, sample(Weather.HEAVY_RAIN, Season.WINTER, 700))
        assertEquals(kept, first)
    }

    /** One object handed in every time: 200,000 frames allocate nothing. */
    @Test fun aFrameLoopAllocatesNothing() {
        val threads = Class.forName("java.lang.management.ManagementFactory").getMethod("getThreadMXBean").invoke(null)
        val measure = Class.forName("com.sun.management.ThreadMXBean").getMethod("getThreadAllocatedBytes", Long::class.javaPrimitiveType)
        val currentThread = Thread.currentThread()
        val thread = (Thread::class.java.methods.firstOrNull { it.name == "threadId" && it.parameterCount == 0 }
            ?: Thread::class.java.getMethod("getId")).invoke(currentThread) as Long
        val weathers = Weather.entries.toTypedArray()
        val seasons = Season.entries.toTypedArray()
        val tiers = Tier.entries.toTypedArray()
        val s = Sample()
        val r = ContrastReport()
        val d = BudgetDecision()
        fun frames(count: Int): Int {
            var sum = 0
            for (frame in 0 until count) {
                val weather = weathers[frame % 6]
                Engine.sample(weather, seasons[frame % 4], frame, out = s)
                Engine.contrast(0xC8CCD0, frame % 9_000, s, r)
                Engine.budget(tiers[frame % 4], weather, frame % 2 == 0, out = d)
                sum += s.colorTemperatureK + r.contrast + d.costUnits
            }
            return sum
        }
        assertNotEquals(0, frames(100))
        val before = measure.invoke(threads, thread) as Long
        assertNotEquals(0, frames(200_000))
        val allocated = measure.invoke(threads, thread) as Long - before
        assertTrue("$allocated bytes in 200,000 frames", allocated < 100_000)
    }

    @Test fun nothingOfAndroidIsNeeded() {
        for (file in listOf("Map3DWeatherAtmosphereSpec.kt", "Map3DWeatherAtmosphereEngine.kt")) {
            val imports = Regex("^import (.+)$", RegexOption.MULTILINE).findAll(StringsAndWiringTestSources.source(file)).map { it.groupValues[1] }.toList()
            assertTrue(file, imports.isNotEmpty())
            assertEquals(file, emptyList<String>(), imports.filterNot { it.startsWith("kotlin.math.") || it.startsWith("io.github.a91453.railwaygame.Map3DWeatherAtmosphere") })
        }
    }

    // Helpers

    /** Each value's largest step a minute: the steepest segment's slope, rounded up, plus two for the divisions. */
    private fun stepBounds(weather: Weather, season: Season): IntArray {
        val times = Engine.anchorTimes(season).map { it.minuteOfDay }
        val anchors = times.map { values(sample(weather, season, it)) }
        val bounds = IntArray(VALUE_NAMES.size)
        for (index in times.indices) {
            val next = (index + 1) % times.size
            val span = (times[next] - times[index]).mod(1_440)
            for (value in bounds.indices) {
                bounds[value] = maxOf(bounds[value], (abs(anchors[next][value] - anchors[index][value]) + span - 1) / span + 2)
            }
        }
        return bounds
    }

    private fun assertNoJump(name: String, before: Sample, after: Sample, bounds: IntArray) {
        val a = values(before)
        val b = values(after)
        for (value in bounds.indices) {
            assertTrue("$name ${VALUE_NAMES[value]} jumps ${a[value]} -> ${b[value]}", abs(b[value] - a[value]) <= bounds[value])
        }
    }

    private fun values(s: Sample) = intArrayOf(
        s.colorTemperatureK, s.sunIntensityPermille, s.ambientIntensityPermille, s.fogStartMeters, s.fogEndMeters,
        Engine.red(s.skyTintRGB), Engine.green(s.skyTintRGB), Engine.blue(s.skyTintRGB),
        Engine.red(s.fogColorRGB), Engine.green(s.fogColorRGB), Engine.blue(s.fogColorRGB),
    )

    /** `gb12Plus` to `GB12_PLUS`. */
    private fun constantName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private fun number(swift: String): Int {
        val digits = swift.replace("_", "")
        return if (digits.startsWith("0x")) digits.drop(2).toInt(16) else digits.toInt()
    }

    /** The rows of the Swift table [name], one a line. */
    private fun block(name: String): List<String> {
        val body = spec.substringAfter("public static let $name: [", "").substringAfter("= [\n", "").substringBefore("\n    ]", "")
        assertTrue(name, body.isNotEmpty())
        return body.lines().map { it.trim() }.onEach { assertTrue(it, it.startsWith(".") && it.endsWith("),")) }
    }

    /** The labelled values of a row, as written. */
    private fun fields(row: String): Map<String, String> =
        Regex("""(\w+): ("[^"]*"|\[[^]]*]|[^,()]+)""").findAll(row).associate { it.groupValues[1] to it.groupValues[2] }

    private fun rows(name: String) = block(name).map(::fields)
    private fun text(literal: String) = literal.removeSurrounding("\"")
    private fun texts(literal: String) = Regex("\"([^\"]*)\"").findAll(literal).map { it.groupValues[1] }.toList()
    private fun Map<String, String>.int(name: String) = number(getValue(name))
    private fun Map<String, String>.weather() = weather(getValue("weather"))
    private fun Map<String, String>.anchor() = anchor(getValue("anchor"))
    private fun weather(name: String) = Weather.entries.first { it.raw == name.removePrefix(".") }
    private fun anchor(name: String) = Anchor.entries.first { it.raw == name.removePrefix(".") }
    private fun season(name: String) = Season.entries.first { it.raw == name.removePrefix(".") }
    private fun tier(name: String) = Tier.entries.first { it.raw == name.removePrefix(".") }

    /** FNV-1a over 64-bit little-endian numbers and UTF-8 text. */
    private class Checksum {
        private var hash = 0xcbf29ce484222325uL

        private fun byte(value: Long) {
            hash = (hash xor (value and 0xFF).toULong()) * 0x100000001b3uL
        }

        fun add(value: Int) = repeat(8) { byte(value.toLong() shr (it * 8)) }
        fun add(text: String) = text.toByteArray().forEach { byte(it.toLong()) }
        fun hex() = hash.toString(16)
    }

    private companion object {
        val VALUE_NAMES = listOf("K", "sun", "amb", "fs", "fe", "skyR", "skyG", "skyB", "fogR", "fogG", "fogB")

        const val PORTED_RULES = """
            types 97b648374c19
            floorDiv fed166e5f816
            clamp da53c381da7b
            lerp fdaac4496d0a
            red dfc0482143ce
            green 228d5a6e7daa
            blue 82529ada64b2
            rgb d8e3f330d41c
            lerpRGB d31d21a18643
            luma 5cd230e64c4c
            chroma 915b3c9f1a6e
            normalizedMinute 58afde88f99d
            seasonProfile 71c42ef61486
            weatherProfile f0fe42e0a4d9
            preset 361e153a720b
            anchorTimes 7a2e53fd47f9
            segment 08646cc20dd0
            sample 5b6ab0c7ea1a
            validate 3cef6ffca29b
            validate beee2283d7ac
            fogFactorPermille 4d8352a24037
            blend 204fe69ebb2f
            contrast 26e7e9f2fc52
            shadowCost d8f2d110a5d8
            budget 0fc7ac7b945c
            hhmm 975695509f40
            hex b68ce4150778
            tampered 9d0750c57ca8
            format 8a4cc11fa214
            verdict 5cb13d5e8895
            validateRegistry 0e050a985a75
        """
    }
}
