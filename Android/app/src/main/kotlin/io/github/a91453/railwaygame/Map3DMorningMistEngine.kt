package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DWeatherAtmosphereEngine as AtmosphereEngine
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereKind as AtmosphereKind
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereRegistry as AtmosphereRegistry
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSeason as AtmosphereSeason

// Decision 2585 (H10): Android 1:1 pure-Kotlin twin of iOS
// `Sources/GamePresentation/Map3DMorningMist.swift`:
// - Hong Kong (`RegionID.HONG_KONG`) only; Taiwan, Kyushu (`FUKUOKA`),
//   Kansai (`JP_KANSAI`), Rovaniemi and all other regions return zero mist.
// - March and April only; deterministic SplitMix64 hashing picks exactly 6
//   distinct days per month for every `(year, month, seed)`.
// - Clear sky (`Sky.CLEAR`) only; rain, thunderstorm and typhoon return 0.
// - Game-time window 05:00–09:00 (`300..540`) with cubic smoothstep fade-in
//   over 05:00–05:30 and fade-out over 08:30–09:00.
// - Operational clarity red line: viewing, follow-train and photo modes allow
//   mist; track-building and route-editing modes always force intensity to 0.
// - Seamless integration with decision 1516 / 2038 [Map3DWeatherAtmosphereEngine]
//   using exact integer `floorDiv` interpolation and zero non-null assertions.

/** Which 3D interaction mode is active when evaluating morning mist. */
internal enum class Map3DMorningMistViewMode(val rawValue: String) {
    /** Free camera viewing with no construction or route editor open. */
    VIEWING("viewing"),

    /** Following a player or real-timetable train. */
    FOLLOW_TRAIN("followTrain"),

    /** Photo / postcard camera mode. */
    PHOTO("photo"),

    /** Track / station / building construction mode (mist forced to 0). */
    TRACK_BUILDING("trackBuilding"),

    /** Line / route / stop editing mode (mist forced to 0). */
    ROUTE_EDITING("routeEditing"),
    ;

    /** Operational clarity red line: building and route-editing force 0. */
    val allowsMist: Boolean
        get() = when (this) {
            VIEWING, FOLLOW_TRAIN, PHOTO -> true
            TRACK_BUILDING, ROUTE_EDITING -> false
        }
}

/** Sky condition mirroring GameCore's `WorldSky` (`clear`, `rain`, `thunderstorm`, `typhoon`). */
internal enum class Map3DMorningMistSky(val rawValue: String) {
    CLEAR("clear"),
    RAIN("rain"),
    THUNDERSTORM("thunderstorm"),
    TYPHOON("typhoon"),
}

/** Pure evaluation result of the Hong Kong spring morning mist rules. */
internal data class Map3DMorningMistState(
    /** Whether the calendar date is one of Hong Kong's 6 deterministic spring mist days. */
    val isMistDay: Boolean,
    /** Whether mist would be active now if not suppressed by track-building or route-editing mode. */
    val suppressedByMode: Boolean,
    /** Exact integer mist weight in thousandths (`0..1_000`), matching iOS bit-for-bit. */
    val intensityPermille: Int,
) {
    /** Smooth mist weight in `0.0..1.0` (`intensityPermille / 1_000.0`). */
    val intensity: Double get() = intensityPermille.toDouble() / Map3DMorningMistEngine.PERMILLE_WHOLE.toDouble()

    /** Whether any mist is currently visible (`intensityPermille > 0`). */
    val isActive: Boolean get() = intensityPermille > 0

    companion object {
        val NONE = Map3DMorningMistState(isMistDay = false, suppressedByMode = false, intensityPermille = 0)

        fun create(isMistDay: Boolean, suppressedByMode: Boolean, intensityPermille: Int): Map3DMorningMistState =
            Map3DMorningMistState(
                isMistDay = isMistDay,
                suppressedByMode = suppressedByMode,
                intensityPermille = intensityPermille.coerceIn(0, Map3DMorningMistEngine.PERMILLE_WHOLE),
            )
    }
}

/** Combined state and blended decision 1516 / 2038 atmosphere sample. */
internal data class Map3DMorningMistAtmosphereResult(
    val state: Map3DMorningMistState,
    val atmosphere: Map3DWeatherAtmosphereSample?,
)

/** Decision 2585 (H10): deterministic Hong Kong March–April spring morning mist engine. */
internal object Map3DMorningMistEngine {
    const val PERMILLE_WHOLE: Int = 1_000
    val MIST_MONTHS: List<Int> = listOf(3, 4)
    const val MIST_DAYS_PER_MONTH: Int = 6
    const val WINDOW_START_MINUTE: Int = 300
    const val RAMP_UP_END_MINUTE: Int = 330
    const val FADE_OUT_START_MINUTE: Int = 510
    const val WINDOW_END_MINUTE: Int = 540
    const val RAMP_UP_MINUTES: Int = RAMP_UP_END_MINUTE - WINDOW_START_MINUTE
    const val FADE_OUT_MINUTES: Int = WINDOW_END_MINUTE - FADE_OUT_START_MINUTE

    /** Domain separation constant (`"HKMIST01"` in ASCII) for SplitMix64 hashing. */
    const val HASH_DOMAIN: ULong = 0x484B_4D49_5354_3031uL

    private const val SECONDS_PER_MINUTE: Long = 60L
    private const val SECONDS_PER_DAY: Long = 86_400L

    /** Whether [region] is eligible for spring morning mist (Hong Kong only). */
    fun supports(region: RegionID): Boolean = region == RegionID.HONG_KONG

    /**
     * Standard SplitMix64 mixing step using unsigned 64-bit wrapping arithmetic,
     * bit-identical to Swift's `Map3DMorningMist.splitMix64(_:)`.
     */
    fun splitMix64(x: ULong): ULong {
        var z = x + 0x9E37_79B9_7F4A_7C15uL
        z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
        z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
        return z xor (z shr 31)
    }

    /** Deterministic 64-bit hash rank for a calendar date and world seed. */
    fun dayRank(year: Long, month: Int, day: Int, seed: ULong = 0uL): ULong {
        var h = splitMix64(seed xor HASH_DOMAIN)
        h = splitMix64(h xor year.toULong())
        h = splitMix64(h xor month.toLong().toULong())
        h = splitMix64(h xor day.toLong().toULong())
        return h
    }

    /**
     * The exact 6 distinct misty days (1-based, sorted ascending) for [month]
     * of [year] under [seed]. Returns empty outside March (3) and April (4).
     */
    fun mistDays(year: Long, month: Int, seed: ULong = 0uL): List<Int> {
        if (month != 3 && month != 4) return emptyList()
        val totalDays = if (month == 3) 31 else 30
        val ranked = (1..totalDays).map { day ->
            dayRank(year = year, month = month, day = day, seed = seed) to day
        }
        return ranked
            .sortedWith { lhs, rhs ->
                val rankOrder = lhs.first.compareTo(rhs.first)
                if (rankOrder != 0) rankOrder else lhs.second.compareTo(rhs.second)
            }
            .take(MIST_DAYS_PER_MONTH)
            .map { it.second }
            .sorted()
    }

    /** Whether `(year, month, day)` is one of Hong Kong's 6 spring mist days. */
    fun isMistDay(year: Long, month: Int, day: Int, seed: ULong = 0uL): Boolean {
        if (month != 3 && month != 4) return false
        val totalDays = if (month == 3) 31 else 30
        if (day !in 1..totalDays) return false
        return day in mistDays(year = year, month = month, seed = seed)
    }

    /** Whether [date] is one of Hong Kong's 6 spring mist days. */
    fun isMistDay(date: GameCalendarDate, seed: ULong = 0uL): Boolean =
        isMistDay(year = date.year, month = date.month, day = date.day, seed = seed)

    /** Whether game day [gameDay] (via [GameCalendar]) is a Hong Kong spring mist day. */
    fun isMistDay(gameDay: Long, seed: ULong = 0uL): Boolean =
        isMistDay(date = GameCalendar.date(gameDay), seed = seed)

    /**
     * Exact integer smoothstep `u^2 * (3 - 2u)` in permille (`0..1_000`) for
     * [step] in `0..span` (`span > 0`), rounded half-up.
     */
    fun smoothstepPermille(step: Int, span: Int): Int {
        if (span <= 0) return if (step > 0) PERMILLE_WHOLE else 0
        if (step <= 0) return 0
        if (step >= span) return PERMILLE_WHOLE
        val x = step.toLong()
        val s = span.toLong()
        val denom = s * s * s
        val numerator = x * x * (3L * s - 2L * x) * PERMILLE_WHOLE.toLong() + denom / 2L
        return (numerator / denom).toInt()
    }

    /**
     * Smooth mist weight in thousandths (`0..1_000`) at integer [minuteOfDay]
     * (wrapped modulo 1,440):
     * - `<= 05:00` (300) and `>= 09:00` (540): `0`
     * - `05:00–05:30` (300..<330): cubic smoothstep ramp-up
     * - `05:30–08:30` (330..510): full `1_000`
     * - `08:30–09:00` (510..<540): cubic smoothstep fade-out
     */
    fun timeWeightPermille(minuteOfDay: Int): Int {
        val minute = AtmosphereEngine.normalizedMinute(minuteOfDay)
        if (minute <= WINDOW_START_MINUTE || minute >= WINDOW_END_MINUTE) return 0
        if (minute < RAMP_UP_END_MINUTE) {
            return smoothstepPermille(step = minute - WINDOW_START_MINUTE, span = RAMP_UP_MINUTES)
        }
        if (minute <= FADE_OUT_START_MINUTE) return PERMILLE_WHOLE
        return smoothstepPermille(step = WINDOW_END_MINUTE - minute, span = FADE_OUT_MINUTES)
    }

    /** Continuous smooth mist weight in `0.0..1.0` for fractional minutes of the day. */
    fun smoothWeight(minuteOfDay: Double): Double {
        if (!minuteOfDay.isFinite()) return 0.0
        val day = AtmosphereRegistry.MINUTES_PER_DAY.toDouble()
        var minute = minuteOfDay % day
        if (minute < 0.0) minute += day
        val start = WINDOW_START_MINUTE.toDouble()
        val rampEnd = RAMP_UP_END_MINUTE.toDouble()
        val fadeStart = FADE_OUT_START_MINUTE.toDouble()
        val end = WINDOW_END_MINUTE.toDouble()
        if (minute <= start || minute >= end) return 0.0
        if (minute < rampEnd) {
            val u = (minute - start) / RAMP_UP_MINUTES.toDouble()
            return u * u * (3.0 - 2.0 * u)
        }
        if (minute <= fadeStart) return 1.0
        val u = (end - minute) / FADE_OUT_MINUTES.toDouble()
        return u * u * (3.0 - 2.0 * u)
    }

    /** Evaluates Hong Kong spring morning mist rules for explicit inputs. */
    fun evaluate(
        region: RegionID,
        year: Long,
        month: Int,
        day: Int,
        minuteOfDay: Int,
        sky: Map3DMorningMistSky,
        mode: Map3DMorningMistViewMode,
        seed: ULong = 0uL,
    ): Map3DMorningMistState {
        if (!supports(region)) return Map3DMorningMistState.NONE
        val mistDay = isMistDay(year = year, month = month, day = day, seed = seed)
        if (!mistDay) return Map3DMorningMistState.NONE
        if (sky != Map3DMorningMistSky.CLEAR) {
            return Map3DMorningMistState(isMistDay = true, suppressedByMode = false, intensityPermille = 0)
        }
        val rawWeight = timeWeightPermille(minuteOfDay)
        if (rawWeight <= 0) {
            return Map3DMorningMistState(isMistDay = true, suppressedByMode = false, intensityPermille = 0)
        }
        if (!mode.allowsMist) {
            return Map3DMorningMistState(isMistDay = true, suppressedByMode = true, intensityPermille = 0)
        }
        return Map3DMorningMistState(isMistDay = true, suppressedByMode = false, intensityPermille = rawWeight)
    }

    /** Convenience overload taking a [GameCalendarDate]. */
    fun evaluate(
        region: RegionID,
        date: GameCalendarDate,
        minuteOfDay: Int,
        sky: Map3DMorningMistSky,
        mode: Map3DMorningMistViewMode,
        seed: ULong = 0uL,
    ): Map3DMorningMistState = evaluate(
        region = region,
        year = date.year,
        month = date.month,
        day = date.day,
        minuteOfDay = minuteOfDay,
        sky = sky,
        mode = mode,
        seed = seed,
    )

    /** Convenience overload taking game seconds (resolves date and minute via [GameCalendar]). */
    fun evaluateAtGameSeconds(
        region: RegionID,
        gameSeconds: Long,
        sky: Map3DMorningMistSky,
        mode: Map3DMorningMistViewMode,
        seed: ULong = 0uL,
    ): Map3DMorningMistState {
        val rawDay = gameSeconds / SECONDS_PER_DAY
        val remainder = gameSeconds % SECONDS_PER_DAY
        val gameDay = if (remainder < 0L) rawDay - 1L else rawDay
        val secondsOfDay = if (remainder < 0L) remainder + SECONDS_PER_DAY else remainder
        val minuteOfDay = (secondsOfDay / SECONDS_PER_MINUTE).toInt()
        return evaluate(
            region = region,
            date = GameCalendar.date(gameDay),
            minuteOfDay = minuteOfDay,
            sky = sky,
            mode = mode,
            seed = seed,
        )
    }

    /** Maps [Map3DMorningMistSky] to its baseline decision 1516 / 2038 atmosphere kind. */
    fun baseAtmosphereKind(sky: Map3DMorningMistSky): AtmosphereKind = when (sky) {
        Map3DMorningMistSky.CLEAR -> AtmosphereKind.CLEAR
        Map3DMorningMistSky.RAIN -> AtmosphereKind.LIGHT_RAIN
        Map3DMorningMistSky.THUNDERSTORM, Map3DMorningMistSky.TYPHOON -> AtmosphereKind.HEAVY_RAIN
    }

    /**
     * Blends a decision 1516 / 2038 `CLEAR` sample toward a `MORNING_MIST`
     * sample by [intensityPermille] (`0..1_000`) using exact integer `floorDiv`
     * interpolation.
     */
    fun blendAtmosphere(
        clear: Map3DWeatherAtmosphereSample,
        morningMist: Map3DWeatherAtmosphereSample,
        intensityPermille: Int,
    ): Map3DWeatherAtmosphereSample {
        val t = AtmosphereEngine.clamp(intensityPermille, 0, PERMILLE_WHOLE)
        if (t == 0) return clear.copy()
        if (t == PERMILLE_WHOLE) return morningMist.copy()
        return Map3DWeatherAtmosphereSample(
            weather = AtmosphereKind.MORNING_MIST,
            season = clear.season,
            minuteOfDay = clear.minuteOfDay,
            fromAnchor = clear.fromAnchor,
            toAnchor = clear.toAnchor,
            elapsedMinutes = clear.elapsedMinutes,
            spanMinutes = clear.spanMinutes,
            colorTemperatureK = AtmosphereEngine.lerp(clear.colorTemperatureK, morningMist.colorTemperatureK, t, PERMILLE_WHOLE),
            sunIntensityPermille = AtmosphereEngine.lerp(clear.sunIntensityPermille, morningMist.sunIntensityPermille, t, PERMILLE_WHOLE),
            ambientIntensityPermille = AtmosphereEngine.lerp(clear.ambientIntensityPermille, morningMist.ambientIntensityPermille, t, PERMILLE_WHOLE),
            skyTintRGB = AtmosphereEngine.lerpRGB(clear.skyTintRGB, morningMist.skyTintRGB, t, PERMILLE_WHOLE),
            fogColorRGB = AtmosphereEngine.lerpRGB(clear.fogColorRGB, morningMist.fogColorRGB, t, PERMILLE_WHOLE),
            fogStartMeters = AtmosphereEngine.lerp(clear.fogStartMeters, morningMist.fogStartMeters, t, PERMILLE_WHOLE),
            fogEndMeters = AtmosphereEngine.lerp(clear.fogEndMeters, morningMist.fogEndMeters, t, PERMILLE_WHOLE),
            maxFogOpacityPermille = AtmosphereEngine.lerp(clear.maxFogOpacityPermille, morningMist.maxFogOpacityPermille, t, PERMILLE_WHOLE),
        )
    }

    /**
     * Produces the decision 1516 / 2038 [Map3DWeatherAtmosphereSample] for
     * [state] at [minuteOfDay] in [season].
     */
    fun atmosphereSample(
        state: Map3DMorningMistState,
        minuteOfDay: Int,
        season: AtmosphereSeason = AtmosphereSeason.SPRING,
        baseWeather: AtmosphereKind = AtmosphereKind.CLEAR,
        table: Map3DWeatherAtmosphereTable = AtmosphereRegistry.table,
    ): Map3DWeatherAtmosphereSample? {
        if (state.intensityPermille <= 0 || baseWeather != AtmosphereKind.CLEAR) {
            return AtmosphereEngine.sample(baseWeather, season, minuteOfDay, table)
        }
        val clear = AtmosphereEngine.sample(AtmosphereKind.CLEAR, season, minuteOfDay, table) ?: return null
        val mist = AtmosphereEngine.sample(AtmosphereKind.MORNING_MIST, season, minuteOfDay, table) ?: return null
        return blendAtmosphere(clear = clear, morningMist = mist, intensityPermille = state.intensityPermille)
    }

    /** Evaluates both the morning mist state and its blended atmosphere sample. */
    fun evaluateAtmosphere(
        region: RegionID,
        year: Long,
        month: Int,
        day: Int,
        minuteOfDay: Int,
        sky: Map3DMorningMistSky,
        mode: Map3DMorningMistViewMode,
        seed: ULong = 0uL,
        season: AtmosphereSeason = AtmosphereSeason.SPRING,
        table: Map3DWeatherAtmosphereTable = AtmosphereRegistry.table,
    ): Map3DMorningMistAtmosphereResult {
        val state = evaluate(
            region = region,
            year = year,
            month = month,
            day = day,
            minuteOfDay = minuteOfDay,
            sky = sky,
            mode = mode,
            seed = seed,
        )
        val sample = atmosphereSample(
            state = state,
            minuteOfDay = minuteOfDay,
            season = season,
            baseWeather = baseAtmosphereKind(sky),
            table = table,
        )
        return Map3DMorningMistAtmosphereResult(state = state, atmosphere = sample)
    }
}
