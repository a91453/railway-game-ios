package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DWeatherAtmosphereAnchor as Anchor
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereDeviceTier as DeviceTier
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereKind as Kind
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereProvenanceKind as ProvenanceKind
import io.github.a91453.railwaygame.Map3DWeatherAtmosphereSeason as Season

// Decision 2038: the 3D map's atmosphere as iOS's
// `Map3DWeatherAtmosphereSpec.swift` (decision 1516) has it: six weathers,
// four anchor times of the day and four seasons give the sun's colour
// temperature and strength, the ambient light, the sky's and the fog's colour
// and where the fog starts and ends. `Map3DWeatherAtmosphereEngine` reads it.
//
// Everything is an integer: kelvin, metres, permille and sRGB channels
// 0..255. The names and numbers are iOS's, changed there first:
// `Map3DWeatherAtmosphereEngineTest` reads the Swift source and turns red on
// any difference. Nothing here is drawn yet, on either platform.

/** The six atmospheres. [raw] is iOS's name, as in every other enum here. */
internal enum class Map3DWeatherAtmosphereKind(val raw: String) {
    CLEAR("clear"),
    PARTLY_CLOUDY("partlyCloudy"),
    OVERCAST("overcast"),
    LIGHT_RAIN("lightRain"),
    HEAVY_RAIN("heavyRain"),
    MORNING_MIST("morningMist"),
}

/** The four anchor times a day is interpolated between. */
internal enum class Map3DWeatherAtmosphereAnchor(val raw: String) {
    DAWN("dawn"),
    NOON("noon"),
    DUSK("dusk"),
    NIGHT("night"),
}

/** The four seasons, which move sunrise and sunset and shade the light. */
internal enum class Map3DWeatherAtmosphereSeason(val raw: String) {
    SPRING("spring"),
    SUMMER("summer"),
    AUTUMN("autumn"),
    WINTER("winter"),
}

/** The device's memory class. */
internal enum class Map3DWeatherAtmosphereDeviceTier(val raw: String) {
    GB4("gb4"),
    GB6("gb6"),
    GB8("gb8"),
    GB12_PLUS("gb12Plus"),
}

/** One cell of the weather and time-of-day grid. */
internal data class Map3DWeatherAtmospherePreset(
    val weather: Kind,
    val anchor: Anchor,
    /** The sun's (or after dark the moon's) colour temperature, 2,600 to 6,800 K. */
    val colorTemperatureK: Int,
    /** The direct light, 0 to 1,000 permille. */
    val sunIntensityPermille: Int,
    /** The ambient light, 180 to 750 permille, so a night never goes black. */
    val ambientIntensityPermille: Int,
    /** The sky's tint and the fog's colour, `0xRRGGBB`. */
    val skyTintRGB: Int,
    val fogColorRGB: Int,
    /** Where the fog starts (at least 180 m) and is full (at least 400 m past it). */
    val fogStartMeters: Int,
    val fogEndMeters: Int,
)

/** An anchor and its minute of the day in spring and autumn. */
internal data class Map3DWeatherAtmosphereAnchorTime(val anchor: Anchor, val minuteOfDay: Int)

/** What a weather does beyond its grid row. */
internal data class Map3DWeatherAtmosphereWeatherProfile(
    val weather: Kind,
    /** At most 780 permille: a landmark's silhouette always shows through. */
    val maxFogOpacityPermille: Int,
    /** The rain particles asked for before the device's cap; 0 for a dry weather. */
    val precipitationDemand: Int,
)

/**
 * A season's climate: sunrise and sunset moved (minutes, earlier is negative),
 * the colour temperature moved, the sun scaled and the fog pushed out (never in).
 */
internal data class Map3DWeatherAtmosphereSeasonProfile(
    val season: Season,
    val dawnShiftMinutes: Int,
    val duskShiftMinutes: Int,
    val colorTemperatureShiftK: Int,
    val sunIntensityPermille: Int,
    val fogDistancePermille: Int,
)

/** What a device class may spend on rain, snow, wet roads and shadows. */
internal data class Map3DWeatherAtmosphereDeviceBudget(
    val tier: DeviceTier,
    /** The most rain drops or snow flakes drawn at once. */
    val particleCap: Int,
    /** The shadow map's texels a side on a dry day, and under rain or snow. */
    val shadowMapSize: Int,
    val degradedShadowMapSize: Int,
    /** Whether wet roads mirror the lights under light and under heavy rain. */
    val reflectionInLightRain: Boolean,
    val reflectionInHeavyRain: Boolean,
    /** The frame's weather effects may cost at most this (cost units). */
    val frameBudgetUnits: Int,
)

/** What a shadow map of a size costs a frame (cost units). */
internal data class Map3DWeatherAtmosphereShadowCost(val size: Int, val costUnits: Int)

/** The four kinds of standard verification case. */
internal enum class Map3DWeatherAtmosphereCaseKind(val raw: String) {
    /** The light at a minute of a season. */
    SAMPLE("sample"),

    /** A colour seen through the fog at a distance. */
    CONTRAST("contrast"),

    /** A device's rain and shadow budget. */
    BUDGET("budget"),

    /** A grid cell with one field set to a value, validated. */
    REJECT("reject"),
}

/** A standard verification case and its output, word for word. */
internal data class Map3DWeatherAtmosphereVerificationCase(
    val id: String,
    val kind: Map3DWeatherAtmosphereCaseKind,
    val weather: Kind,
    val season: Season = Season.SPRING,
    val minuteOfDay: Int = 0,
    val anchor: Anchor = Anchor.DAWN,
    val colorRGB: Int = 0,
    val distanceMeters: Int = 0,
    val tier: DeviceTier = DeviceTier.GB4,
    val snow: Boolean = false,
    val field: String = "",
    val value: Int = 0,
    val expected: String,
) {
    companion object {
        fun sample(id: String, weather: Kind, season: Season, minute: Int, expected: String) =
            Map3DWeatherAtmosphereVerificationCase(
                id, Map3DWeatherAtmosphereCaseKind.SAMPLE, weather, season = season, minuteOfDay = minute, expected = expected,
            )

        fun contrast(id: String, weather: Kind, season: Season, minute: Int, rgb: Int, distance: Int, expected: String) =
            Map3DWeatherAtmosphereVerificationCase(
                id, Map3DWeatherAtmosphereCaseKind.CONTRAST, weather, season = season, minuteOfDay = minute,
                colorRGB = rgb, distanceMeters = distance, expected = expected,
            )

        fun budget(id: String, tier: DeviceTier, weather: Kind, snow: Boolean, expected: String) =
            Map3DWeatherAtmosphereVerificationCase(
                id, Map3DWeatherAtmosphereCaseKind.BUDGET, weather, tier = tier, snow = snow, expected = expected,
            )

        fun reject(id: String, weather: Kind, anchor: Anchor, field: String, value: Int, expected: String) =
            Map3DWeatherAtmosphereVerificationCase(
                id, Map3DWeatherAtmosphereCaseKind.REJECT, weather, anchor = anchor, field = field, value = value, expected = expected,
            )
    }
}

/** A real-world atmosphere the table must handle, and the verdicts of the cases that stand for it. */
internal data class Map3DWeatherAtmosphereScenario(
    val id: String,
    val title: String,
    val region: String,
    val caseIDs: List<String>,
    val expectedVerdicts: List<String>,
)

/** Where a number comes from: a formula, the decision, or a game default not yet tuned by eye on a device. */
internal enum class Map3DWeatherAtmosphereProvenanceKind(val raw: String) {
    EXACT_MATH("exactMath"),
    SPECIFIED("specified"),
    GAME_DEFAULT("gameDefault"),
}

internal data class Map3DWeatherAtmosphereProvenance(val key: String, val kind: ProvenanceKind, val note: String)

/** The tables the engine reads, bundled so a test can hand it a changed copy. */
internal data class Map3DWeatherAtmosphereTable(
    val anchorTimes: List<Map3DWeatherAtmosphereAnchorTime>,
    val presets: List<Map3DWeatherAtmospherePreset>,
    val weatherProfiles: List<Map3DWeatherAtmosphereWeatherProfile>,
    val seasonProfiles: List<Map3DWeatherAtmosphereSeasonProfile>,
    val deviceBudgets: List<Map3DWeatherAtmosphereDeviceBudget>,
    val shadowCosts: List<Map3DWeatherAtmosphereShadowCost>,
)

/** The guards, the tables, the scenarios and the sixteen standard cases. */
internal object Map3DWeatherAtmosphereRegistry {
    // Guards (specified)

    const val MINUTES_PER_DAY = 1_440
    const val MINIMUM_COLOR_TEMPERATURE_K = 2_600
    const val MAXIMUM_COLOR_TEMPERATURE_K = 6_800
    const val MAXIMUM_SUN_INTENSITY_PERMILLE = 1_000
    const val MINIMUM_AMBIENT_PERMILLE = 180
    const val MAXIMUM_AMBIENT_PERMILLE = 750
    const val MINIMUM_FOG_START_METERS = 180
    const val MINIMUM_FOG_GAP_METERS = 400
    const val MAX_FOG_OPACITY_CEILING_PERMILLE = 780
    const val NEAR_CHECK_DISTANCE_METERS = 400
    const val MINIMUM_CONTRAST_LUMA_STEPS = 18
    const val LUMA_WEIGHT_RED = 2_126
    const val LUMA_WEIGHT_GREEN = 7_152
    const val LUMA_WEIGHT_BLUE = 722
    const val LUMA_WEIGHT_TOTAL = 10_000
    const val MAXIMUM_SEASON_SHIFT_MINUTES = 90

    // Guards (game defaults)

    /** Sun and ambient together at most this: nothing washes out white. */
    const val EXPOSURE_CEILING_PERMILLE = 1_600

    /** The sky's and the fog's luma stay inside this band: never a black mass, never a white sheet. */
    const val DISPLAY_LUMA_FLOOR = 24
    const val DISPLAY_LUMA_CEILING = 240

    /** The fog's largest channel minus its smallest, so the miniature's own colours stay its own. */
    const val FOG_CHROMA_CEILING = 64

    /** The season may push the fog out at most this far. */
    const val MAXIMUM_FOG_DISTANCE_PERMILLE = 1_200

    /** Snow asks for this share of the rain's particles. */
    const val SNOW_PARTICLE_PERMILLE = 600

    /** Cost units: a particle costs 1 / this, a wet road's mirror this much. */
    const val PARTICLE_COST_DIVISOR = 10
    const val REFLECTION_COST_UNITS = 140

    // Anchors (specified)

    val anchorTimes = listOf(
        Map3DWeatherAtmosphereAnchorTime(anchor = Anchor.DAWN, minuteOfDay = 330),
        Map3DWeatherAtmosphereAnchorTime(anchor = Anchor.NOON, minuteOfDay = 720),
        Map3DWeatherAtmosphereAnchorTime(anchor = Anchor.DUSK, minuteOfDay = 1_080),
        Map3DWeatherAtmosphereAnchorTime(anchor = Anchor.NIGHT, minuteOfDay = 1_350),
    )

    // Weather by time of day (game defaults)

    val presets = listOf(
        Map3DWeatherAtmospherePreset(weather = Kind.CLEAR, anchor = Anchor.DAWN, colorTemperatureK = 3_200, sunIntensityPermille = 420, ambientIntensityPermille = 360, skyTintRGB = 0xF2C9A0, fogColorRGB = 0xE8D4C0, fogStartMeters = 1_400, fogEndMeters = 6_000),
        Map3DWeatherAtmospherePreset(weather = Kind.CLEAR, anchor = Anchor.NOON, colorTemperatureK = 5_600, sunIntensityPermille = 1_000, ambientIntensityPermille = 600, skyTintRGB = 0x9CC8F0, fogColorRGB = 0xDCE6F0, fogStartMeters = 2_400, fogEndMeters = 9_000),
        Map3DWeatherAtmospherePreset(weather = Kind.CLEAR, anchor = Anchor.DUSK, colorTemperatureK = 2_600, sunIntensityPermille = 380, ambientIntensityPermille = 340, skyTintRGB = 0xF0A878, fogColorRGB = 0xE6C4A8, fogStartMeters = 1_600, fogEndMeters = 7_000),
        Map3DWeatherAtmospherePreset(weather = Kind.CLEAR, anchor = Anchor.NIGHT, colorTemperatureK = 6_200, sunIntensityPermille = 90, ambientIntensityPermille = 220, skyTintRGB = 0x1C2440, fogColorRGB = 0x2A3450, fogStartMeters = 900, fogEndMeters = 4_200),
        Map3DWeatherAtmospherePreset(weather = Kind.PARTLY_CLOUDY, anchor = Anchor.DAWN, colorTemperatureK = 3_400, sunIntensityPermille = 340, ambientIntensityPermille = 380, skyTintRGB = 0xE6C8AC, fogColorRGB = 0xDCD0C4, fogStartMeters = 1_200, fogEndMeters = 5_200),
        Map3DWeatherAtmospherePreset(weather = Kind.PARTLY_CLOUDY, anchor = Anchor.NOON, colorTemperatureK = 5_800, sunIntensityPermille = 780, ambientIntensityPermille = 640, skyTintRGB = 0xA8C4DE, fogColorRGB = 0xD8E0E8, fogStartMeters = 2_000, fogEndMeters = 7_800),
        Map3DWeatherAtmospherePreset(weather = Kind.PARTLY_CLOUDY, anchor = Anchor.DUSK, colorTemperatureK = 2_800, sunIntensityPermille = 300, ambientIntensityPermille = 360, skyTintRGB = 0xE0B090, fogColorRGB = 0xDCC4B0, fogStartMeters = 1_300, fogEndMeters = 6_000),
        Map3DWeatherAtmospherePreset(weather = Kind.PARTLY_CLOUDY, anchor = Anchor.NIGHT, colorTemperatureK = 6_300, sunIntensityPermille = 70, ambientIntensityPermille = 210, skyTintRGB = 0x1E2638, fogColorRGB = 0x2C3446, fogStartMeters = 800, fogEndMeters = 3_600),
        Map3DWeatherAtmospherePreset(weather = Kind.OVERCAST, anchor = Anchor.DAWN, colorTemperatureK = 4_600, sunIntensityPermille = 180, ambientIntensityPermille = 420, skyTintRGB = 0xC4C8CE, fogColorRGB = 0xC8CCD0, fogStartMeters = 800, fogEndMeters = 3_600),
        Map3DWeatherAtmospherePreset(weather = Kind.OVERCAST, anchor = Anchor.NOON, colorTemperatureK = 6_500, sunIntensityPermille = 420, ambientIntensityPermille = 700, skyTintRGB = 0xC8CED6, fogColorRGB = 0xD0D4DA, fogStartMeters = 1_200, fogEndMeters = 5_000),
        Map3DWeatherAtmospherePreset(weather = Kind.OVERCAST, anchor = Anchor.DUSK, colorTemperatureK = 4_200, sunIntensityPermille = 160, ambientIntensityPermille = 400, skyTintRGB = 0xB8B6B8, fogColorRGB = 0xC0BEC0, fogStartMeters = 900, fogEndMeters = 3_800),
        Map3DWeatherAtmospherePreset(weather = Kind.OVERCAST, anchor = Anchor.NIGHT, colorTemperatureK = 6_400, sunIntensityPermille = 40, ambientIntensityPermille = 200, skyTintRGB = 0x22262E, fogColorRGB = 0x30343C, fogStartMeters = 600, fogEndMeters = 2_800),
        Map3DWeatherAtmospherePreset(weather = Kind.LIGHT_RAIN, anchor = Anchor.DAWN, colorTemperatureK = 4_800, sunIntensityPermille = 140, ambientIntensityPermille = 400, skyTintRGB = 0xAEB6C0, fogColorRGB = 0xB4BCC6, fogStartMeters = 500, fogEndMeters = 2_400),
        Map3DWeatherAtmospherePreset(weather = Kind.LIGHT_RAIN, anchor = Anchor.NOON, colorTemperatureK = 6_600, sunIntensityPermille = 320, ambientIntensityPermille = 680, skyTintRGB = 0xB8C2CC, fogColorRGB = 0xC0C8D2, fogStartMeters = 700, fogEndMeters = 3_200),
        Map3DWeatherAtmospherePreset(weather = Kind.LIGHT_RAIN, anchor = Anchor.DUSK, colorTemperatureK = 4_400, sunIntensityPermille = 120, ambientIntensityPermille = 380, skyTintRGB = 0xA2A8B2, fogColorRGB = 0xACB2BC, fogStartMeters = 550, fogEndMeters = 2_500),
        Map3DWeatherAtmospherePreset(weather = Kind.LIGHT_RAIN, anchor = Anchor.NIGHT, colorTemperatureK = 6_500, sunIntensityPermille = 30, ambientIntensityPermille = 190, skyTintRGB = 0x1E242E, fogColorRGB = 0x2A303A, fogStartMeters = 400, fogEndMeters = 2_000),
        Map3DWeatherAtmospherePreset(weather = Kind.HEAVY_RAIN, anchor = Anchor.DAWN, colorTemperatureK = 5_200, sunIntensityPermille = 80, ambientIntensityPermille = 380, skyTintRGB = 0x8E98A4, fogColorRGB = 0x98A2AE, fogStartMeters = 220, fogEndMeters = 1_100),
        Map3DWeatherAtmospherePreset(weather = Kind.HEAVY_RAIN, anchor = Anchor.NOON, colorTemperatureK = 6_800, sunIntensityPermille = 200, ambientIntensityPermille = 650, skyTintRGB = 0x9CA6B2, fogColorRGB = 0xA4AEBA, fogStartMeters = 300, fogEndMeters = 1_400),
        Map3DWeatherAtmospherePreset(weather = Kind.HEAVY_RAIN, anchor = Anchor.DUSK, colorTemperatureK = 4_800, sunIntensityPermille = 70, ambientIntensityPermille = 360, skyTintRGB = 0x868E9A, fogColorRGB = 0x8E96A2, fogStartMeters = 240, fogEndMeters = 1_150),
        Map3DWeatherAtmospherePreset(weather = Kind.HEAVY_RAIN, anchor = Anchor.NIGHT, colorTemperatureK = 6_600, sunIntensityPermille = 20, ambientIntensityPermille = 180, skyTintRGB = 0x1A1F28, fogColorRGB = 0x262C36, fogStartMeters = 200, fogEndMeters = 950),
        Map3DWeatherAtmospherePreset(weather = Kind.MORNING_MIST, anchor = Anchor.DAWN, colorTemperatureK = 3_600, sunIntensityPermille = 220, ambientIntensityPermille = 460, skyTintRGB = 0xDCD8D2, fogColorRGB = 0xE4E2DE, fogStartMeters = 180, fogEndMeters = 620),
        Map3DWeatherAtmospherePreset(weather = Kind.MORNING_MIST, anchor = Anchor.NOON, colorTemperatureK = 5_400, sunIntensityPermille = 860, ambientIntensityPermille = 640, skyTintRGB = 0xB4CCE0, fogColorRGB = 0xDDE4EA, fogStartMeters = 900, fogEndMeters = 4_200),
        Map3DWeatherAtmospherePreset(weather = Kind.MORNING_MIST, anchor = Anchor.DUSK, colorTemperatureK = 3_000, sunIntensityPermille = 300, ambientIntensityPermille = 380, skyTintRGB = 0xD8B89C, fogColorRGB = 0xD6CCC2, fogStartMeters = 500, fogEndMeters = 2_400),
        Map3DWeatherAtmospherePreset(weather = Kind.MORNING_MIST, anchor = Anchor.NIGHT, colorTemperatureK = 6_000, sunIntensityPermille = 50, ambientIntensityPermille = 200, skyTintRGB = 0x20283A, fogColorRGB = 0x343C4C, fogStartMeters = 260, fogEndMeters = 1_200),
    )

    val weatherProfiles = listOf(
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.CLEAR, maxFogOpacityPermille = 520, precipitationDemand = 0),
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.PARTLY_CLOUDY, maxFogOpacityPermille = 580, precipitationDemand = 0),
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.OVERCAST, maxFogOpacityPermille = 650, precipitationDemand = 0),
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.LIGHT_RAIN, maxFogOpacityPermille = 700, precipitationDemand = 1_200),
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.HEAVY_RAIN, maxFogOpacityPermille = 780, precipitationDemand = 4_000),
        Map3DWeatherAtmosphereWeatherProfile(weather = Kind.MORNING_MIST, maxFogOpacityPermille = 760, precipitationDemand = 0),
    )

    // Seasons (shifts specified, climate game defaults)

    val seasonProfiles = listOf(
        Map3DWeatherAtmosphereSeasonProfile(season = Season.SPRING, dawnShiftMinutes = 0, duskShiftMinutes = 0, colorTemperatureShiftK = 0, sunIntensityPermille = 950, fogDistancePermille = 1_000),
        Map3DWeatherAtmosphereSeasonProfile(season = Season.SUMMER, dawnShiftMinutes = -45, duskShiftMinutes = 45, colorTemperatureShiftK = 100, sunIntensityPermille = 1_000, fogDistancePermille = 1_000),
        Map3DWeatherAtmosphereSeasonProfile(season = Season.AUTUMN, dawnShiftMinutes = 0, duskShiftMinutes = 0, colorTemperatureShiftK = 0, sunIntensityPermille = 950, fogDistancePermille = 1_080),
        Map3DWeatherAtmosphereSeasonProfile(season = Season.WINTER, dawnShiftMinutes = 45, duskShiftMinutes = -45, colorTemperatureShiftK = -150, sunIntensityPermille = 850, fogDistancePermille = 1_040),
    )

    // Devices (game defaults; shadow sizes specified)

    val deviceBudgets = listOf(
        Map3DWeatherAtmosphereDeviceBudget(tier = DeviceTier.GB4, particleCap = 900, shadowMapSize = 2_048, degradedShadowMapSize = 1_024, reflectionInLightRain = false, reflectionInHeavyRain = false, frameBudgetUnits = 220),
        Map3DWeatherAtmosphereDeviceBudget(tier = DeviceTier.GB6, particleCap = 1_800, shadowMapSize = 2_048, degradedShadowMapSize = 1_024, reflectionInLightRain = true, reflectionInHeavyRain = false, frameBudgetUnits = 420),
        Map3DWeatherAtmosphereDeviceBudget(tier = DeviceTier.GB8, particleCap = 3_000, shadowMapSize = 4_096, degradedShadowMapSize = 2_048, reflectionInLightRain = true, reflectionInHeavyRain = true, frameBudgetUnits = 800),
        Map3DWeatherAtmosphereDeviceBudget(tier = DeviceTier.GB12_PLUS, particleCap = 5_000, shadowMapSize = 4_096, degradedShadowMapSize = 4_096, reflectionInLightRain = true, reflectionInHeavyRain = true, frameBudgetUnits = 1_200),
    )

    val shadowCosts = listOf(
        Map3DWeatherAtmosphereShadowCost(size = 1_024, costUnits = 60),
        Map3DWeatherAtmosphereShadowCost(size = 2_048, costUnits = 160),
        Map3DWeatherAtmosphereShadowCost(size = 4_096, costUnits = 420),
    )

    val table = Map3DWeatherAtmosphereTable(anchorTimes, presets, weatherProfiles, seasonProfiles, deviceBudgets, shadowCosts)

    // The sixteen standard cases (outputs word for word)

    val cases = listOf(
        Map3DWeatherAtmosphereVerificationCase.sample("C01", Kind.CLEAR, Season.SPRING, minute = 720, expected = "C01 sample clear/spring@12:00 seg=noon>dusk+0/360 K=5600 sun=950 amb=600 sky=#9CC8F0 fog=#DCE6F0 fogRange=2400..9000 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C02", Kind.CLEAR, Season.SUMMER, minute = 285, expected = "C02 sample clear/summer@04:45 seg=dawn>noon+0/435 K=3300 sun=420 amb=360 sky=#F2C9A0 fog=#E8D4C0 fogRange=1400..6000 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C03", Kind.CLEAR, Season.WINTER, minute = 375, expected = "C03 sample clear/winter@06:15 seg=dawn>noon+0/345 K=3050 sun=357 amb=360 sky=#F2C9A0 fog=#E8D4C0 fogRange=1456..6240 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C04", Kind.HEAVY_RAIN, Season.SUMMER, minute = 930, expected = "C04 sample heavyRain/summer@15:30 seg=noon>dusk+210/405 K=5862 sun=132 amb=499 sky=#9099A5 fog=#98A1AD fogRange=268..1270 maxFog=780 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C05", Kind.MORNING_MIST, Season.AUTUMN, minute = 360, expected = "C05 sample morningMist/autumn@06:00 seg=dawn>noon+30/390 K=3738 sun=255 amb=473 sky=#D8D7D3 fog=#E3E2DE fogRange=253..966 maxFog=760 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C06", Kind.CLEAR, Season.AUTUMN, minute = 1_050, expected = "C06 sample clear/autumn@17:30 seg=noon>dusk+330/360 K=2850 sun=409 amb=361 sky=#E9AA82 fog=#E5C6AE fogRange=1799..7739 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C07", Kind.OVERCAST, Season.SUMMER, minute = 600, expected = "C07 sample overcast/summer@10:00 seg=dawn>noon+315/435 K=6075 sun=353 amb=622 sky=#C6CCD3 fog=#CDD1D7 fogRange=1089..4613 maxFog=650 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C08", Kind.MORNING_MIST, Season.SPRING, minute = 1_320, expected = "C08 sample morningMist/spring@22:00 seg=dusk>night+240/270 K=5666 sun=73 amb=220 sky=#343844 fog=#464C59 fogRange=286..1333 maxFog=760 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C09", Kind.PARTLY_CLOUDY, Season.WINTER, minute = 780, expected = "C09 sample partlyCloudy/winter@13:00 seg=noon>dusk+60/315 K=5078 sun=584 amb=586 sky=#B2C0CF fog=#D8DADD fogRange=1940..7755 maxFog=580 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C10", Kind.CLEAR, Season.SPRING, minute = 1_439, expected = "C10 sample clear/spring@23:59 seg=night>dawn+89/420 K=5564 sun=151 amb=249 sky=#494654 fog=#525567 fogRange=1005..4581 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.sample("C11", Kind.CLEAR, Season.SPRING, minute = 1, expected = "C11 sample clear/spring@00:01 seg=night>dawn+91/420 K=5550 sun=152 amb=250 sky=#4A4754 fog=#535668 fogRange=1008..4590 maxFog=520 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.contrast("C12", Kind.MORNING_MIST, Season.SPRING, minute = 330, rgb = 0xC8CCD0, distance = 400, expected = "C12 contrast morningMist/spring@05:30 d=400 src=#C8CCD0 fogF=500 shown=#D6D7D7 luma=214/226 contrast=12 verdict=liftRequired lift=-6 lifted=#D0D1D1 liftedContrast=18"),
        Map3DWeatherAtmosphereVerificationCase.contrast("C13", Kind.HEAVY_RAIN, Season.SUMMER, minute = 930, rgb = 0xE8532B, distance = 400, expected = "C13 contrast heavyRain/summer@15:30 d=400 src=#E8532B fogF=131 shown=#DE5D3C luma=118/159 contrast=41 verdict=ok"),
        Map3DWeatherAtmosphereVerificationCase.budget("C14", DeviceTier.GB4, Kind.HEAVY_RAIN, snow = false, expected = "C14 budget gb4/heavyRain snow=0 demand=4000 particles=900 reflection=0 shadow=1024 cost=150/220 verdict=degraded"),
        Map3DWeatherAtmosphereVerificationCase.reject("C15", Kind.CLEAR, Anchor.NOON, field = "fogStartMeters", value = 150, expected = "C15 reject clear/noon fogStartMeters=150 verdict=rejected problems=fogStartBelowMinimum"),
        Map3DWeatherAtmosphereVerificationCase.reject("C16", Kind.HEAVY_RAIN, Anchor.NIGHT, field = "ambientIntensityPermille", value = 120, expected = "C16 reject heavyRain/night ambientIntensityPermille=120 verdict=rejected problems=ambientBelowMinimum"),
    )

    // The twelve scenarios

    val scenarios = listOf(
        Map3DWeatherAtmosphereScenario(id = "S01", title = "台北盆地夏日午後雷陣雨", region = "taipei", caseIDs = listOf("C04", "C13"), expectedVerdicts = listOf("ok", "ok")),
        Map3DWeatherAtmosphereScenario(id = "S02", title = "花東縱谷清晨山谷薄霧", region = "hualien-taitung", caseIDs = listOf("C05"), expectedVerdicts = listOf("ok")),
        Map3DWeatherAtmosphereScenario(id = "S03", title = "東京丸之內秋日黃昏", region = "tokyo", caseIDs = listOf("C06"), expectedVerdicts = listOf("ok")),
        Map3DWeatherAtmosphereScenario(id = "S04", title = "大阪梅田晴朗正午", region = "osaka", caseIDs = listOf("C01"), expectedVerdicts = listOf("ok")),
        Map3DWeatherAtmosphereScenario(id = "S05", title = "名古屋梅雨季陰天", region = "nagoya", caseIDs = listOf("C07"), expectedVerdicts = listOf("ok")),
        Map3DWeatherAtmosphereScenario(id = "S06", title = "香港維港濃霧夜景", region = "hong-kong", caseIDs = listOf("C08"), expectedVerdicts = listOf("ok")),
        Map3DWeatherAtmosphereScenario(id = "S07", title = "赫爾辛基冬日低日照短晝", region = "helsinki", caseIDs = listOf("C09", "C03"), expectedVerdicts = listOf("ok", "ok")),
        Map3DWeatherAtmosphereScenario(id = "S08", title = "跨午夜 23:59 -> 00:01 無跳變驗證", region = "any", caseIDs = listOf("C10", "C11"), expectedVerdicts = listOf("ok", "ok")),
        Map3DWeatherAtmosphereScenario(id = "S09", title = "400 m 濃霧列車對比度護欄攔截", region = "any", caseIDs = listOf("C12"), expectedVerdicts = listOf("liftRequired")),
        Map3DWeatherAtmosphereScenario(id = "S10", title = "4 GB 舊機大雨特效降級", region = "any", caseIDs = listOf("C14"), expectedVerdicts = listOf("degraded")),
        Map3DWeatherAtmosphereScenario(id = "S11", title = "非法 fogStart < 180 配置攔截", region = "any", caseIDs = listOf("C15"), expectedVerdicts = listOf("rejected")),
        Map3DWeatherAtmosphereScenario(id = "S12", title = "非法 ambient < 180 配置攔截", region = "any", caseIDs = listOf("C16"), expectedVerdicts = listOf("rejected")),
    )

    // Provenance (every game default is pending)

    val provenance = listOf(
        Map3DWeatherAtmosphereProvenance(key = "cyclic-linear-interpolation", kind = ProvenanceKind.EXACT_MATH, note = "a + floorDiv((b - a) * elapsed, span) between neighbouring anchors, night to dawn across midnight"),
        Map3DWeatherAtmosphereProvenance(key = "floor-division", kind = ProvenanceKind.EXACT_MATH, note = "division rounds toward negative infinity in Swift and Python alike"),
        Map3DWeatherAtmosphereProvenance(key = "season-application", kind = ProvenanceKind.EXACT_MATH, note = "K + shift clamped to 2600...6800; sun and fog scaled by floorDiv(x * permille, 1000)"),
        Map3DWeatherAtmosphereProvenance(key = "fog-factor-linear", kind = ProvenanceKind.EXACT_MATH, note = "clamp(floorDiv((d - start) * 1000, end - start), 0, maxFogOpacity)"),
        Map3DWeatherAtmosphereProvenance(key = "fog-blend-rounding", kind = ProvenanceKind.EXACT_MATH, note = "channel floorDiv(c * (1000 - f) + fog * f + 500, 1000)"),
        Map3DWeatherAtmosphereProvenance(key = "rec709-luma", kind = ProvenanceKind.EXACT_MATH, note = "floorDiv(2126 R + 7152 G + 722 B, 10000)"),
        Map3DWeatherAtmosphereProvenance(key = "contrast-lift", kind = ProvenanceKind.EXACT_MATH, note = "every channel moved away from the fog by 18 - contrast steps, clamped 0...255"),
        Map3DWeatherAtmosphereProvenance(key = "anchor-minutes", kind = ProvenanceKind.SPECIFIED, note = "dawn 330, noon 720, dusk 1080, night 1350"),
        Map3DWeatherAtmosphereProvenance(key = "season-shift-45", kind = ProvenanceKind.SPECIFIED, note = "summer sunrise 45 minutes earlier and sunset 45 later, winter the reverse"),
        Map3DWeatherAtmosphereProvenance(key = "guard-thresholds", kind = ProvenanceKind.SPECIFIED, note = "ambient >= 180, fog start >= 180, fog gap >= 400, max fog opacity <= 780, 2600...6800 K, sun <= 1000, ambient <= 750"),
        Map3DWeatherAtmosphereProvenance(key = "near-contrast-check", kind = ProvenanceKind.SPECIFIED, note = "400 m, at least 18 luma steps"),
        Map3DWeatherAtmosphereProvenance(key = "shadow-map-sizes", kind = ProvenanceKind.SPECIFIED, note = "1024, 2048 and 4096 texels a side"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-clear", kind = ProvenanceKind.GAME_DEFAULT, note = "clear fog start and end at the four anchors"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-partlyCloudy", kind = ProvenanceKind.GAME_DEFAULT, note = "partly cloudy fog start and end"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-overcast", kind = ProvenanceKind.GAME_DEFAULT, note = "overcast fog start and end"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-lightRain", kind = ProvenanceKind.GAME_DEFAULT, note = "light rain fog start and end"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-heavyRain", kind = ProvenanceKind.GAME_DEFAULT, note = "heavy rain fog start and end"),
        Map3DWeatherAtmosphereProvenance(key = "fog-distance-morningMist", kind = ProvenanceKind.GAME_DEFAULT, note = "valley mist fog start and end"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-clear", kind = ProvenanceKind.GAME_DEFAULT, note = "clear sun strength by sun elevation"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-partlyCloudy", kind = ProvenanceKind.GAME_DEFAULT, note = "partly cloudy sun strength"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-overcast", kind = ProvenanceKind.GAME_DEFAULT, note = "overcast sun strength"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-lightRain", kind = ProvenanceKind.GAME_DEFAULT, note = "light rain sun strength"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-heavyRain", kind = ProvenanceKind.GAME_DEFAULT, note = "heavy rain sun strength"),
        Map3DWeatherAtmosphereProvenance(key = "sun-intensity-morningMist", kind = ProvenanceKind.GAME_DEFAULT, note = "valley mist sun strength"),
        Map3DWeatherAtmosphereProvenance(key = "ambient-and-colour-temperature", kind = ProvenanceKind.GAME_DEFAULT, note = "ambient light and colour temperature of the 24 cells"),
        Map3DWeatherAtmosphereProvenance(key = "sky-and-fog-colours", kind = ProvenanceKind.GAME_DEFAULT, note = "sky tint and fog colour of the 24 cells"),
        Map3DWeatherAtmosphereProvenance(key = "max-fog-opacity-per-weather", kind = ProvenanceKind.GAME_DEFAULT, note = "520 / 580 / 650 / 700 / 780 / 760"),
        Map3DWeatherAtmosphereProvenance(key = "season-climate", kind = ProvenanceKind.GAME_DEFAULT, note = "season colour temperature shift, sun scale and fog push"),
        Map3DWeatherAtmosphereProvenance(key = "precipitation-demand", kind = ProvenanceKind.GAME_DEFAULT, note = "light rain 1200, heavy rain 4000 particles"),
        Map3DWeatherAtmosphereProvenance(key = "snow-particle-share", kind = ProvenanceKind.GAME_DEFAULT, note = "snow asks for 600 permille of the rain"),
        Map3DWeatherAtmosphereProvenance(key = "particle-cap-gb4", kind = ProvenanceKind.GAME_DEFAULT, note = "900 particles"),
        Map3DWeatherAtmosphereProvenance(key = "particle-cap-gb6", kind = ProvenanceKind.GAME_DEFAULT, note = "1800 particles"),
        Map3DWeatherAtmosphereProvenance(key = "particle-cap-gb8", kind = ProvenanceKind.GAME_DEFAULT, note = "3000 particles"),
        Map3DWeatherAtmosphereProvenance(key = "particle-cap-gb12Plus", kind = ProvenanceKind.GAME_DEFAULT, note = "5000 particles"),
        Map3DWeatherAtmosphereProvenance(key = "shadow-map-per-tier", kind = ProvenanceKind.GAME_DEFAULT, note = "dry and wet shadow map size of each tier"),
        Map3DWeatherAtmosphereProvenance(key = "wet-road-reflection-per-tier", kind = ProvenanceKind.GAME_DEFAULT, note = "which tiers mirror wet roads under light and heavy rain"),
        Map3DWeatherAtmosphereProvenance(key = "frame-cost-model", kind = ProvenanceKind.GAME_DEFAULT, note = "particle divisor 10, reflection 140, shadow 60 / 160 / 420, budgets 220 / 420 / 800 / 1200"),
        Map3DWeatherAtmosphereProvenance(key = "exposure-ceiling", kind = ProvenanceKind.GAME_DEFAULT, note = "sun plus ambient at most 1600 permille"),
        Map3DWeatherAtmosphereProvenance(key = "display-luma-band", kind = ProvenanceKind.GAME_DEFAULT, note = "sky and fog luma 24...240"),
        Map3DWeatherAtmosphereProvenance(key = "fog-chroma-ceiling", kind = ProvenanceKind.GAME_DEFAULT, note = "fog colour channel spread at most 64"),
    )

    /** The game defaults not yet tuned by eye on a device. */
    val pendingKeys: List<String> get() = provenance.filter { it.kind == ProvenanceKind.GAME_DEFAULT }.map { it.key }
}
