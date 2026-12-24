package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereAnchor as Anchor
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereDeviceTier as DeviceTier
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereKind as Kind
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereRegistry as Registry
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSeason as Season

// Decision 2038: the integer engine over [Map3DWeatherAtmosphereRegistry], as
// iOS's `Map3DWeatherAtmosphereEngine.swift` (decision 1516) has it: the
// season-shifted, cyclic interpolation round the day; the fog blend and the
// Rec. 709 luma contrast check; the device's rain, snow, wet road and shadow
// budget; and the standard cases' word-for-word output. Every division rounds
// down, as iOS's does, so both platforms get the same digits.

/** The light at one minute of one season under one weather. */
internal data class Map3DWeatherAtmosphereSample(
    var weather: Kind = Kind.CLEAR,
    var season: Season = Season.SPRING,
    var minuteOfDay: Int = 0,
    /** The anchors the minute lies between, how far past the first and how long the span is (minutes). */
    var fromAnchor: Anchor = Anchor.DAWN,
    var toAnchor: Anchor = Anchor.DAWN,
    var elapsedMinutes: Int = 0,
    var spanMinutes: Int = 0,
    var colorTemperatureK: Int = 0,
    var sunIntensityPermille: Int = 0,
    var ambientIntensityPermille: Int = 0,
    var skyTintRGB: Int = 0,
    var fogColorRGB: Int = 0,
    var fogStartMeters: Int = 0,
    var fogEndMeters: Int = 0,
    var maxFogOpacityPermille: Int = 0,
)

/** A colour seen through the fog, and whether it still stands out of it. */
internal data class Map3DWeatherAtmosphereContrastReport(
    var distanceMeters: Int = 0,
    var sourceRGB: Int = 0,
    var fogFactorPermille: Int = 0,
    var shownRGB: Int = 0,
    var lumaShown: Int = 0,
    var lumaFog: Int = 0,
    var contrast: Int = 0,
    /** `ok`, `liftRequired` (the lift below reaches the threshold) or `liftSaturated` (a channel ran out before it did). */
    var verdict: String = "ok",
    /** The steps every channel of the shown colour is moved, away from the fog (negative darkens); 0 when the contrast is enough. */
    var suggestedLiftSteps: Int = 0,
    var liftedRGB: Int = 0,
    var liftedContrast: Int = 0,
) {
    val contrastLiftRequired: Boolean get() = verdict != "ok"
}

/** What a device draws of the weather. */
internal data class Map3DWeatherAtmosphereBudgetDecision(
    var tier: DeviceTier = DeviceTier.GB4,
    var weather: Kind = Kind.CLEAR,
    var snow: Boolean = false,
    var demand: Int = 0,
    var particles: Int = 0,
    var wetRoadReflection: Boolean = false,
    var shadowMapSize: Int = 0,
    var costUnits: Int = 0,
    var budgetUnits: Int = 0,
    /** `full`, `degraded` (fewer particles, no mirror or a smaller shadow map than the tier's best) or `overBudget`. */
    var verdict: String = "full",
)

/**
 * [sample], [contrast] and [budget] fill and return `out`: a frame loop hands
 * them the same one every time and nothing is allocated; without it each call
 * gives a new one. Where they return `null`, `out` is left as it was.
 */
internal object Map3DWeatherAtmosphereEngine {
    // Integer arithmetic. Swift's Int has 64 bits, so products are Long here
    // and a result past Int's range stops at its end.

    private fun narrow(value: Long): Int = min(max(value, Int.MIN_VALUE.toLong()), Int.MAX_VALUE.toLong()).toInt()

    private fun wideFloorDiv(a: Long, b: Int): Long {
        require(b > 0) { "floorDiv needs a positive divisor" }
        return a.floorDiv(b.toLong())
    }

    /** `a / b` rounded toward negative infinity (`b > 0`). */
    fun floorDiv(a: Long, b: Int): Int = narrow(wideFloorDiv(a, b))

    /** Not `coerceIn`, which throws where [low] is above [high]; this gives [high], as iOS does. */
    fun clamp(value: Int, low: Int, high: Int): Int = min(max(value, low), high)

    /** The value `elapsed / span` of the way from [a] to [b]. */
    fun lerp(a: Int, b: Int, elapsed: Int, span: Int): Int =
        narrow(a + wideFloorDiv((b.toLong() - a) * elapsed, span))

    fun red(rgb: Int): Int = (rgb shr 16) and 0xFF
    fun green(rgb: Int): Int = (rgb shr 8) and 0xFF
    fun blue(rgb: Int): Int = rgb and 0xFF

    fun rgb(r: Int, g: Int, b: Int): Int = (clamp(r, 0, 255) shl 16) or (clamp(g, 0, 255) shl 8) or clamp(b, 0, 255)

    fun lerpRGB(a: Int, b: Int, elapsed: Int, span: Int): Int = rgb(
        lerp(red(a), red(b), elapsed, span),
        lerp(green(a), green(b), elapsed, span),
        lerp(blue(a), blue(b), elapsed, span),
    )

    /** Rec. 709 luma, 0..255. */
    fun luma(color: Int): Int = floorDiv(
        (Registry.LUMA_WEIGHT_RED * red(color) + Registry.LUMA_WEIGHT_GREEN * green(color) + Registry.LUMA_WEIGHT_BLUE * blue(color)).toLong(),
        Registry.LUMA_WEIGHT_TOTAL,
    )

    /** The largest channel minus the smallest. */
    fun chroma(color: Int): Int =
        max(max(red(color), green(color)), blue(color)) - min(min(red(color), green(color)), blue(color))

    // 1. The day round the clock

    fun normalizedMinute(minute: Int): Int = minute.mod(Registry.MINUTES_PER_DAY)

    /** `firstOrNull` without its iterator. */
    private inline fun <T : Any> List<T>.firstMatch(matches: (T) -> Boolean): T? {
        for (index in indices) {
            val item = this[index]
            if (matches(item)) return item
        }
        return null
    }

    fun seasonProfile(season: Season, table: Map3DWeatherAtmosphereTable = Registry.table): Map3DWeatherAtmosphereSeasonProfile? =
        table.seasonProfiles.firstMatch { it.season == season }

    fun weatherProfile(weather: Kind, table: Map3DWeatherAtmosphereTable = Registry.table): Map3DWeatherAtmosphereWeatherProfile? =
        table.weatherProfiles.firstMatch { it.weather == weather }

    fun preset(weather: Kind, anchor: Anchor, table: Map3DWeatherAtmosphereTable = Registry.table): Map3DWeatherAtmospherePreset? =
        table.presets.firstMatch { it.weather == weather && it.anchor == anchor }

    private fun shiftedMinute(time: Map3DWeatherAtmosphereAnchorTime, profile: Map3DWeatherAtmosphereSeasonProfile?): Int =
        when (time.anchor) {
            Anchor.DAWN -> time.minuteOfDay + (profile?.dawnShiftMinutes ?: 0)
            Anchor.DUSK -> time.minuteOfDay + (profile?.duskShiftMinutes ?: 0)
            Anchor.NOON, Anchor.NIGHT -> time.minuteOfDay
        }

    /** The anchors' minutes in a season: dawn and dusk moved by its shifts. */
    fun anchorTimes(season: Season, table: Map3DWeatherAtmosphereTable = Registry.table): List<Map3DWeatherAtmosphereAnchorTime> {
        val profile = seasonProfile(season, table)
        return table.anchorTimes.map { it.copy(minuteOfDay = shiftedMinute(it, profile)) }
    }

    /** The light at [minuteOfDay] (any integer, taken round the clock); `null` where the table lacks something it needs. */
    fun sample(
        weather: Kind, season: Season, minuteOfDay: Int,
        table: Map3DWeatherAtmosphereTable = Registry.table, out: Map3DWeatherAtmosphereSample = Map3DWeatherAtmosphereSample(),
    ): Map3DWeatherAtmosphereSample? {
        val times = table.anchorTimes
        if (times.size < 2) return null
        val climate = seasonProfile(season, table) ?: return null
        val profile = weatherProfile(weather, table) ?: return null
        val minute = normalizedMinute(minuteOfDay)

        // The anchors the minute lies between; before the first and from the last on, those across midnight.
        val last = times.size - 1
        var index = 0
        while (index < last && !(shiftedMinute(times[index], climate) <= minute && minute < shiftedMinute(times[index + 1], climate))) index += 1
        val from = times[index]
        val to = times[if (index == last) 0 else index + 1]
        val start = shiftedMinute(from, climate)
        val nextDay = if (index == last) Registry.MINUTES_PER_DAY else 0
        val e = if (minute >= start) minute - start else minute + nextDay - start
        val s = shiftedMinute(to, climate) + nextDay - start
        if (s <= 0) return null

        val a = preset(weather, from.anchor, table) ?: return null
        val b = preset(weather, to.anchor, table) ?: return null
        val kelvin = lerp(a.colorTemperatureK, b.colorTemperatureK, e, s)
        val sun = lerp(a.sunIntensityPermille, b.sunIntensityPermille, e, s)
        val fogStart = lerp(a.fogStartMeters, b.fogStartMeters, e, s)
        val fogEnd = lerp(a.fogEndMeters, b.fogEndMeters, e, s)
        out.weather = weather
        out.season = season
        out.minuteOfDay = minute
        out.fromAnchor = from.anchor
        out.toAnchor = to.anchor
        out.elapsedMinutes = e
        out.spanMinutes = s
        out.colorTemperatureK = clamp(
            narrow(kelvin.toLong() + climate.colorTemperatureShiftK),
            Registry.MINIMUM_COLOR_TEMPERATURE_K, Registry.MAXIMUM_COLOR_TEMPERATURE_K,
        )
        out.sunIntensityPermille = floorDiv(sun.toLong() * climate.sunIntensityPermille, 1_000)
        out.ambientIntensityPermille = lerp(a.ambientIntensityPermille, b.ambientIntensityPermille, e, s)
        out.skyTintRGB = lerpRGB(a.skyTintRGB, b.skyTintRGB, e, s)
        out.fogColorRGB = lerpRGB(a.fogColorRGB, b.fogColorRGB, e, s)
        out.fogStartMeters = floorDiv(fogStart.toLong() * climate.fogDistancePermille, 1_000)
        out.fogEndMeters = floorDiv(fogEnd.toLong() * climate.fogDistancePermille, 1_000)
        out.maxFogOpacityPermille = profile.maxFogOpacityPermille
        return out
    }

    /** The guards a sample and a grid cell share. */
    private fun lightProblems(kelvin: Int, sun: Int, ambient: Int, fogStart: Int, fogEnd: Int): MutableList<String> {
        val problems = mutableListOf<String>()
        if (kelvin < Registry.MINIMUM_COLOR_TEMPERATURE_K || kelvin > Registry.MAXIMUM_COLOR_TEMPERATURE_K) {
            problems += "colorTemperatureOutOfRange"
        }
        if (sun < 0 || sun > Registry.MAXIMUM_SUN_INTENSITY_PERMILLE) problems += "sunIntensityOutOfRange"
        if (ambient < Registry.MINIMUM_AMBIENT_PERMILLE) problems += "ambientBelowMinimum"
        if (ambient > Registry.MAXIMUM_AMBIENT_PERMILLE) problems += "ambientAboveMaximum"
        if (sun.toLong() + ambient > Registry.EXPOSURE_CEILING_PERMILLE) problems += "exposureAboveCeiling"
        if (fogStart < Registry.MINIMUM_FOG_START_METERS) problems += "fogStartBelowMinimum"
        if (fogEnd.toLong() - fogStart < Registry.MINIMUM_FOG_GAP_METERS) problems += "fogGapBelowMinimum"
        return problems
    }

    /** The guards a sample breaks (none, for every minute of the table). */
    fun validate(sample: Map3DWeatherAtmosphereSample): List<String> {
        val problems = lightProblems(
            sample.colorTemperatureK, sample.sunIntensityPermille, sample.ambientIntensityPermille, sample.fogStartMeters, sample.fogEndMeters,
        )
        if (sample.maxFogOpacityPermille < 0 || sample.maxFogOpacityPermille > Registry.MAX_FOG_OPACITY_CEILING_PERMILLE) {
            problems += "maxFogOpacityAboveCeiling"
        }
        return problems
    }

    /** The guards a grid cell breaks. */
    fun validate(preset: Map3DWeatherAtmospherePreset): List<String> {
        val problems = lightProblems(
            preset.colorTemperatureK, preset.sunIntensityPermille, preset.ambientIntensityPermille, preset.fogStartMeters, preset.fogEndMeters,
        )
        if (preset.skyTintRGB !in 0..0xFFFFFF || preset.fogColorRGB !in 0..0xFFFFFF) {
            problems += "rgbOutOfRange"
            return problems
        }
        val band = Registry.DISPLAY_LUMA_FLOOR..Registry.DISPLAY_LUMA_CEILING
        if (luma(preset.skyTintRGB) !in band) problems += "skyLumaOutOfBand"
        if (luma(preset.fogColorRGB) !in band) problems += "fogLumaOutOfBand"
        if (chroma(preset.fogColorRGB) > Registry.FOG_CHROMA_CEILING) problems += "fogChromaAboveCeiling"
        return problems
    }

    // 2. Fog and readability

    fun fogFactorPermille(distanceMeters: Int, fogStartMeters: Int, fogEndMeters: Int, maxOpacityPermille: Int): Int {
        val gap = narrow(max(fogEndMeters.toLong() - fogStartMeters, 1L))
        return clamp(floorDiv((distanceMeters.toLong() - fogStartMeters) * 1_000, gap), 0, maxOpacityPermille)
    }

    private fun mix(c: Int, g: Int, f: Int): Int = floorDiv(c * (1_000L - f) + g.toLong() * f + 500, 1_000)

    fun blend(color: Int, fog: Int, factorPermille: Int): Int = rgb(
        mix(red(color), red(fog), factorPermille),
        mix(green(color), green(fog), factorPermille),
        mix(blue(color), blue(fog), factorPermille),
    )

    /**
     * [color] at [distanceMeters] through the sample's fog, and the lift it
     * needs to keep [Map3DWeatherAtmosphereRegistry.MINIMUM_CONTRAST_LUMA_STEPS].
     */
    fun contrast(
        color: Int, distanceMeters: Int, sample: Map3DWeatherAtmosphereSample,
        out: Map3DWeatherAtmosphereContrastReport = Map3DWeatherAtmosphereContrastReport(),
    ): Map3DWeatherAtmosphereContrastReport {
        val factor = fogFactorPermille(distanceMeters, sample.fogStartMeters, sample.fogEndMeters, sample.maxFogOpacityPermille)
        val shown = blend(color, sample.fogColorRGB, factor)
        val lumaShown = luma(shown)
        val lumaFog = luma(sample.fogColorRGB)
        val contrast = abs(lumaShown - lumaFog)
        val threshold = Registry.MINIMUM_CONTRAST_LUMA_STEPS
        out.distanceMeters = distanceMeters
        out.sourceRGB = color
        out.fogFactorPermille = factor
        out.shownRGB = shown
        out.lumaShown = lumaShown
        out.lumaFog = lumaFog
        out.contrast = contrast
        if (contrast >= threshold) {
            out.verdict = "ok"
            out.suggestedLiftSteps = 0
            out.liftedRGB = shown
            out.liftedContrast = contrast
            return out
        }
        val darken = lumaShown < lumaFog || (lumaShown == lumaFog && lumaFog >= 128)
        val steps = (threshold - contrast) * (if (darken) -1 else 1)
        val lifted = rgb(red(shown) + steps, green(shown) + steps, blue(shown) + steps)
        val liftedContrast = abs(luma(lifted) - lumaFog)
        out.verdict = if (liftedContrast >= threshold) "liftRequired" else "liftSaturated"
        out.suggestedLiftSteps = steps
        out.liftedRGB = lifted
        out.liftedContrast = liftedContrast
        return out
    }

    // 3. Rain, snow, wet roads and shadows by device

    private fun shadowCostRow(size: Int, table: Map3DWeatherAtmosphereTable): Map3DWeatherAtmosphereShadowCost? =
        table.shadowCosts.firstMatch { it.size == size }

    fun shadowCost(size: Int, table: Map3DWeatherAtmosphereTable = Registry.table): Int? = shadowCostRow(size, table)?.costUnits

    /** What [tier] draws under [weather]; `null` where the table lacks something it needs. */
    fun budget(
        tier: DeviceTier, weather: Kind, snow: Boolean,
        table: Map3DWeatherAtmosphereTable = Registry.table, out: Map3DWeatherAtmosphereBudgetDecision = Map3DWeatherAtmosphereBudgetDecision(),
    ): Map3DWeatherAtmosphereBudgetDecision? {
        val device = table.deviceBudgets.firstMatch { it.tier == tier } ?: return null
        val profile = weatherProfile(weather, table) ?: return null
        val wet = profile.precipitationDemand > 0
        val demand =
            if (snow) floorDiv(profile.precipitationDemand.toLong() * Registry.SNOW_PARTICLE_PERMILLE, 1_000) else profile.precipitationDemand
        val particles = min(demand, device.particleCap)
        val reflection = when (weather) {
            Kind.LIGHT_RAIN -> !snow && device.reflectionInLightRain
            Kind.HEAVY_RAIN -> !snow && device.reflectionInHeavyRain
            Kind.CLEAR, Kind.PARTLY_CLOUDY, Kind.OVERCAST, Kind.MORNING_MIST -> false
        }
        val shadow = if (wet) device.degradedShadowMapSize else device.shadowMapSize
        // The row, not `shadowCost`, whose `Int?` is boxed.
        val shadowUnits = (shadowCostRow(shadow, table) ?: return null).costUnits
        val cost = narrow(
            wideFloorDiv(particles.toLong(), Registry.PARTICLE_COST_DIVISOR) +
                (if (reflection) Registry.REFLECTION_COST_UNITS else 0) + shadowUnits,
        )
        val mirrorLost = wet && !snow && !reflection
        out.tier = tier
        out.weather = weather
        out.snow = snow
        out.demand = demand
        out.particles = particles
        out.wetRoadReflection = reflection
        out.shadowMapSize = shadow
        out.costUnits = cost
        out.budgetUnits = device.frameBudgetUnits
        out.verdict = when {
            cost > device.frameBudgetUnits -> "overBudget"
            particles < demand || mirrorLost || shadow < device.shadowMapSize -> "degraded"
            else -> "full"
        }
        return out
    }

    // 4. The standard cases

    fun hhmm(minute: Int): String {
        val m = normalizedMinute(minute)
        return (m / 60).toString().padStart(2, '0') + ":" + (m % 60).toString().padStart(2, '0')
    }

    fun hex(color: Int): String = "#" + (color and 0xFFFFFF).toString(16).uppercase().padStart(6, '0')

    /** A grid cell with one field set to [value]; `null` for a field it has not. */
    fun tampered(preset: Map3DWeatherAtmospherePreset, field: String, value: Int): Map3DWeatherAtmospherePreset? = when (field) {
        "colorTemperatureK" -> preset.copy(colorTemperatureK = value)
        "sunIntensityPermille" -> preset.copy(sunIntensityPermille = value)
        "ambientIntensityPermille" -> preset.copy(ambientIntensityPermille = value)
        "skyTintRGB" -> preset.copy(skyTintRGB = value)
        "fogColorRGB" -> preset.copy(fogColorRGB = value)
        "fogStartMeters" -> preset.copy(fogStartMeters = value)
        "fogEndMeters" -> preset.copy(fogEndMeters = value)
        else -> null
    }

    private fun digit(flag: Boolean): String = if (flag) "1" else "0"

    /** The case's output line, word for word. */
    fun format(item: Map3DWeatherAtmosphereVerificationCase, table: Map3DWeatherAtmosphereTable = Registry.table): String {
        val head = "${item.id} ${item.kind.raw} "
        when (item.kind) {
            Map3DWeatherAtmosphereCaseKind.SAMPLE -> {
                val s = sample(item.weather, item.season, item.minuteOfDay, table) ?: return head + "unavailable"
                val problems = validate(s)
                return head + "${item.weather.raw}/${item.season.raw}@${hhmm(s.minuteOfDay)}" +
                    " seg=${s.fromAnchor.raw}>${s.toAnchor.raw}+${s.elapsedMinutes}/${s.spanMinutes}" +
                    " K=${s.colorTemperatureK} sun=${s.sunIntensityPermille} amb=${s.ambientIntensityPermille}" +
                    " sky=${hex(s.skyTintRGB)} fog=${hex(s.fogColorRGB)}" +
                    " fogRange=${s.fogStartMeters}..${s.fogEndMeters} maxFog=${s.maxFogOpacityPermille}" +
                    " verdict=" + (if (problems.isEmpty()) "ok" else "guard:" + problems.joinToString(","))
            }
            Map3DWeatherAtmosphereCaseKind.CONTRAST -> {
                val s = sample(item.weather, item.season, item.minuteOfDay, table) ?: return head + "unavailable"
                val r = contrast(item.colorRGB, item.distanceMeters, s)
                val line = head + "${item.weather.raw}/${item.season.raw}@${hhmm(s.minuteOfDay)}" +
                    " d=${r.distanceMeters} src=${hex(r.sourceRGB)} fogF=${r.fogFactorPermille} shown=${hex(r.shownRGB)}" +
                    " luma=${r.lumaShown}/${r.lumaFog} contrast=${r.contrast} verdict=${r.verdict}"
                if (!r.contrastLiftRequired) return line
                return "$line lift=${r.suggestedLiftSteps} lifted=${hex(r.liftedRGB)} liftedContrast=${r.liftedContrast}"
            }
            Map3DWeatherAtmosphereCaseKind.BUDGET -> {
                val d = budget(item.tier, item.weather, item.snow, table) ?: return head + "unavailable"
                return head + "${d.tier.raw}/${d.weather.raw} snow=${digit(d.snow)} demand=${d.demand} particles=${d.particles}" +
                    " reflection=${digit(d.wetRoadReflection)} shadow=${d.shadowMapSize} cost=${d.costUnits}/${d.budgetUnits} verdict=${d.verdict}"
            }
            Map3DWeatherAtmosphereCaseKind.REJECT -> {
                val cell = preset(item.weather, item.anchor, table) ?: return head + "unavailable"
                val changed = tampered(cell, item.field, item.value) ?: return head + "unavailable"
                val problems = validate(changed)
                return head + "${item.weather.raw}/${item.anchor.raw} ${item.field}=${item.value}" +
                    (if (problems.isEmpty()) " verdict=accepted" else " verdict=rejected problems=" + problems.joinToString(","))
            }
        }
    }

    /** The verdict word of an output line. */
    fun verdict(line: String): String = line.substringAfter(" verdict=", "").substringBefore(' ')

    // The whole registry

    /** The minutes rise and stay inside the day. */
    private fun inOrder(minutes: List<Int>): Boolean =
        minutes.zipWithNext().all { (a, b) -> a < b } && minutes.all { it in 0 until Registry.MINUTES_PER_DAY }

    /** Every problem of the registry; empty when it holds. Samples 34,560 minutes, so not for a frame loop. */
    fun validateRegistry(
        table: Map3DWeatherAtmosphereTable = Registry.table,
        cases: List<Map3DWeatherAtmosphereVerificationCase> = Registry.cases,
        scenarios: List<Map3DWeatherAtmosphereScenario> = Registry.scenarios,
        provenance: List<Map3DWeatherAtmosphereProvenance> = Registry.provenance,
    ): List<String> {
        val problems = mutableListOf<String>()
        // Anchors: the four, in order, inside the day.
        if (table.anchorTimes.map { it.anchor } != Anchor.entries) problems += "anchorsNotInOrder"
        if (!inOrder(table.anchorTimes.map { it.minuteOfDay })) problems += "anchorMinutesInvalid"
        // The grid: every cell once, each inside its guards.
        for (weather in Kind.entries) {
            for (anchor in Anchor.entries) {
                val cells = table.presets.filter { it.weather == weather && it.anchor == anchor }
                val name = "${weather.raw}/${anchor.raw}"
                if (cells.isEmpty()) problems += "missingPreset:$name"
                if (cells.size > 1) problems += "duplicatePreset:$name"
                for (cell in cells) problems += validate(cell).map { "preset:$name:$it" }
            }
        }
        // Weathers.
        for (weather in Kind.entries) {
            val profile = table.weatherProfiles.filter { it.weather == weather }.singleOrNull()
            if (profile == null) {
                problems += "weatherProfileCount:${weather.raw}"
                continue
            }
            if (profile.maxFogOpacityPermille < 0 || profile.maxFogOpacityPermille > Registry.MAX_FOG_OPACITY_CEILING_PERMILLE) {
                problems += "maxFogOpacityAboveCeiling:${weather.raw}"
            }
            val wet = weather == Kind.LIGHT_RAIN || weather == Kind.HEAVY_RAIN
            if (profile.precipitationDemand < 0 || wet != (profile.precipitationDemand > 0)) {
                problems += "precipitationDemandInvalid:${weather.raw}"
            }
        }
        // Seasons: inside their limits, and the day's anchors still in order.
        for (season in Season.entries) {
            val p = table.seasonProfiles.filter { it.season == season }.singleOrNull()
            if (p == null) {
                problems += "seasonProfileCount:${season.raw}"
                continue
            }
            val shifts = -Registry.MAXIMUM_SEASON_SHIFT_MINUTES..Registry.MAXIMUM_SEASON_SHIFT_MINUTES
            if (p.dawnShiftMinutes !in shifts || p.duskShiftMinutes !in shifts) problems += "seasonShiftTooLarge:${season.raw}"
            if (p.sunIntensityPermille <= 0 || p.sunIntensityPermille > 1_000) problems += "seasonSunInvalid:${season.raw}"
            if (p.fogDistancePermille < 1_000 || p.fogDistancePermille > Registry.MAXIMUM_FOG_DISTANCE_PERMILLE) {
                problems += "seasonFogInvalid:${season.raw}"
            }
            if (!inOrder(anchorTimes(season, table).map { it.minuteOfDay })) problems += "seasonAnchorsOutOfOrder:${season.raw}"
        }
        // Every minute of every season and weather holds the guards.
        if (problems.isEmpty()) dayProblem(table)?.let { problems += it }
        // Devices.
        val sizes = table.shadowCosts.map { it.size }.toSet()
        if (sizes != setOf(1_024, 2_048, 4_096)) problems += "shadowSizesInvalid"
        var previousCap = -1
        for (tier in DeviceTier.entries) {
            val b = table.deviceBudgets.filter { it.tier == tier }.singleOrNull()
            if (b == null) {
                problems += "deviceBudgetCount:${tier.raw}"
                continue
            }
            if (b.shadowMapSize !in sizes || b.degradedShadowMapSize !in sizes || b.degradedShadowMapSize > b.shadowMapSize) {
                problems += "shadowMapInvalid:${tier.raw}"
            }
            if (b.particleCap < previousCap) problems += "particleCapNotIncreasing:${tier.raw}"
            previousCap = b.particleCap
            if (tier == DeviceTier.GB4 && (b.reflectionInLightRain || b.reflectionInHeavyRain)) problems += "reflectionOnLowestTier"
            for (weather in Kind.entries) {
                for (snow in listOf(false, true)) {
                    val label = "${tier.raw}/${weather.raw}/${if (snow) "snow" else "rain"}"
                    val d = budget(tier, weather, snow, table)
                    if (d == null) problems += "budgetUnavailable:$label" else if (d.verdict == "overBudget") problems += "overBudget:$label"
                }
            }
        }
        // Cases.
        if (cases.size != 16) problems += "caseCount"
        if (cases.distinctBy { it.id }.size != cases.size) problems += "duplicateCaseID"
        for (item in cases) if (format(item, table) != item.expected) problems += "caseMismatch:${item.id}"
        // Scenarios.
        if (scenarios.size != 12) problems += "scenarioCount"
        if (scenarios.distinctBy { it.id }.size != scenarios.size) problems += "duplicateScenarioID"
        for (scenario in scenarios) {
            if (scenario.caseIDs.size != scenario.expectedVerdicts.size || scenario.caseIDs.isEmpty()) {
                problems += "scenarioShape:${scenario.id}"
                continue
            }
            for ((id, expected) in scenario.caseIDs.zip(scenario.expectedVerdicts)) {
                val item = cases.firstOrNull { it.id == id }
                if (item == null) {
                    problems += "scenarioUnknownCase:${scenario.id}:$id"
                } else if (verdict(format(item, table)) != expected) {
                    problems += "scenarioVerdict:${scenario.id}:$id"
                }
            }
        }
        // Provenance.
        if (provenance.distinctBy { it.key }.size != provenance.size) problems += "duplicateProvenanceKey"
        if (provenance.none { it.kind == Map3DWeatherAtmosphereProvenanceKind.GAME_DEFAULT }) problems += "noPendingGameDefaults"
        return problems
    }

    /** The first minute that breaks a guard, or `null`. */
    private fun dayProblem(table: Map3DWeatherAtmosphereTable): String? {
        val buffer = Map3DWeatherAtmosphereSample()
        for (weather in Kind.entries) {
            for (season in Season.entries) {
                for (minute in 0 until Registry.MINUTES_PER_DAY) {
                    val s = sample(weather, season, minute, table, buffer) ?: return "dayGuard:${weather.raw}/${season.raw}:unavailable"
                    val found = validate(s)
                    if (found.isNotEmpty()) return "dayGuard:${weather.raw}/${season.raw}@$minute:${found.joinToString(",")}"
                }
            }
        }
        return null
    }
}
