import Foundation

// Decision 1516 (MAP3D-WEATHER-ATMOSPHERE-LIGHTING-SPEC): the native 3D
// map's atmosphere as a table of whole numbers. Six weathers, four anchor
// times of the day and four seasons give the sun's colour temperature and
// strength, the ambient light, the sky's and the fog's colour and where the
// fog starts and ends; ``Map3DWeatherAtmosphereEngine`` interpolates them
// round the clock, blends a train's or the ballast's colour into the fog and
// asks whether it still stands out, and decides how much rain or snow a
// device of 4, 6, 8 or 12 GB draws.
//
// Everything is an integer: kelvin, metres, permille (‰) and sRGB channels
// 0...255, so every device and the Python checker
// (`tools/map3d-preview/weather_atmosphere_lighting_audit.py`) get the same
// numbers. Nothing here is drawn yet; the existing look (``Map3DLook``,
// ``Map3DPalette``, ``Map3DWeather``, ``Map3DRain``, ``Map3DNight``) is not
// changed. The Python checker reads the tables below line by line: keep one
// `.init(` or factory call a line.

/// The six atmospheres.
public enum Map3DWeatherAtmosphereKind: String, CaseIterable, Codable, Hashable, Sendable {
    case clear
    case partlyCloudy
    case overcast
    case lightRain
    case heavyRain
    case morningMist
}

/// The four anchor times a day is interpolated between.
public enum Map3DWeatherAtmosphereAnchor: String, CaseIterable, Codable, Hashable, Sendable {
    case dawn
    case noon
    case dusk
    case night
}

/// The four seasons, which move sunrise and sunset and shade the light.
public enum Map3DWeatherAtmosphereSeason: String, CaseIterable, Codable, Hashable, Sendable {
    case spring
    case summer
    case autumn
    case winter
}

/// The device's memory class (`DeviceMemoryTier` tight ≈ ``gb4``, roomy ≈
/// ``gb6``, ample ≈ ``gb8`` and ``gb12Plus``).
public enum Map3DWeatherAtmosphereDeviceTier: String, CaseIterable, Codable, Hashable, Sendable {
    case gb4
    case gb6
    case gb8
    case gb12Plus
}

/// One cell of the weather × time-of-day grid.
public struct Map3DWeatherAtmospherePreset: Hashable, Codable, Sendable {
    public var weather: Map3DWeatherAtmosphereKind
    public var anchor: Map3DWeatherAtmosphereAnchor
    /// The sun's (or after dark the moon's) colour temperature, 2,600–6,800 K.
    public var colorTemperatureK: Int
    /// The direct light, 0–1,000 ‰.
    public var sunIntensityPermille: Int
    /// The ambient light, 180–750 ‰: never under 180 ‰, so a night never
    /// goes black.
    public var ambientIntensityPermille: Int
    /// The sky's tint and the fog's colour, `0xRRGGBB`.
    public var skyTintRGB: Int
    public var fogColorRGB: Int
    /// Where the fog starts and is full, in metres: the start at least
    /// 180 m and the end at least 400 m past it, so a near train is never
    /// eaten by the fog.
    public var fogStartMeters: Int
    public var fogEndMeters: Int

    public init(
        weather: Map3DWeatherAtmosphereKind, anchor: Map3DWeatherAtmosphereAnchor,
        colorTemperatureK: Int, sunIntensityPermille: Int, ambientIntensityPermille: Int,
        skyTintRGB: Int, fogColorRGB: Int, fogStartMeters: Int, fogEndMeters: Int
    ) {
        self.weather = weather
        self.anchor = anchor
        self.colorTemperatureK = colorTemperatureK
        self.sunIntensityPermille = sunIntensityPermille
        self.ambientIntensityPermille = ambientIntensityPermille
        self.skyTintRGB = skyTintRGB
        self.fogColorRGB = fogColorRGB
        self.fogStartMeters = fogStartMeters
        self.fogEndMeters = fogEndMeters
    }
}

/// An anchor and its minute of the day (0 ..< 1,440) in spring and autumn.
public struct Map3DWeatherAtmosphereAnchorTime: Hashable, Codable, Sendable {
    public var anchor: Map3DWeatherAtmosphereAnchor
    public var minuteOfDay: Int

    public init(anchor: Map3DWeatherAtmosphereAnchor, minuteOfDay: Int) {
        self.anchor = anchor
        self.minuteOfDay = minuteOfDay
    }
}

/// What a weather does beyond its grid row: how much of a far landmark the
/// fog may hide at most, and how many rain particles it asks for.
public struct Map3DWeatherAtmosphereWeatherProfile: Hashable, Codable, Sendable {
    public var weather: Map3DWeatherAtmosphereKind
    /// At most 780 ‰: a landmark's silhouette always shows through.
    public var maxFogOpacityPermille: Int
    /// The rain particles the weather asks for before the device's cap;
    /// 0 for a dry weather.
    public var precipitationDemand: Int

    public init(weather: Map3DWeatherAtmosphereKind, maxFogOpacityPermille: Int, precipitationDemand: Int) {
        self.weather = weather
        self.maxFogOpacityPermille = maxFogOpacityPermille
        self.precipitationDemand = precipitationDemand
    }
}

/// A season's climate: sunrise and sunset moved (minutes, earlier is
/// negative), the colour temperature moved, the sun scaled and the fog
/// pushed out (never in, so the fog guards hold in every season).
public struct Map3DWeatherAtmosphereSeasonProfile: Hashable, Codable, Sendable {
    public var season: Map3DWeatherAtmosphereSeason
    public var dawnShiftMinutes: Int
    public var duskShiftMinutes: Int
    public var colorTemperatureShiftK: Int
    public var sunIntensityPermille: Int
    public var fogDistancePermille: Int

    public init(
        season: Map3DWeatherAtmosphereSeason, dawnShiftMinutes: Int, duskShiftMinutes: Int,
        colorTemperatureShiftK: Int, sunIntensityPermille: Int, fogDistancePermille: Int
    ) {
        self.season = season
        self.dawnShiftMinutes = dawnShiftMinutes
        self.duskShiftMinutes = duskShiftMinutes
        self.colorTemperatureShiftK = colorTemperatureShiftK
        self.sunIntensityPermille = sunIntensityPermille
        self.fogDistancePermille = fogDistancePermille
    }
}

/// What a device class may spend on rain, snow, wet roads and shadows.
public struct Map3DWeatherAtmosphereDeviceBudget: Hashable, Codable, Sendable {
    public var tier: Map3DWeatherAtmosphereDeviceTier
    /// The most rain drops or snow flakes drawn at once.
    public var particleCap: Int
    /// The shadow map's texels a side on a dry day, and under rain or snow.
    public var shadowMapSize: Int
    public var degradedShadowMapSize: Int
    /// Whether wet roads mirror the lights under light and under heavy rain.
    public var reflectionInLightRain: Bool
    public var reflectionInHeavyRain: Bool
    /// The frame's weather effects may cost at most this (cost units).
    public var frameBudgetUnits: Int

    public init(
        tier: Map3DWeatherAtmosphereDeviceTier, particleCap: Int, shadowMapSize: Int, degradedShadowMapSize: Int,
        reflectionInLightRain: Bool, reflectionInHeavyRain: Bool, frameBudgetUnits: Int
    ) {
        self.tier = tier
        self.particleCap = particleCap
        self.shadowMapSize = shadowMapSize
        self.degradedShadowMapSize = degradedShadowMapSize
        self.reflectionInLightRain = reflectionInLightRain
        self.reflectionInHeavyRain = reflectionInHeavyRain
        self.frameBudgetUnits = frameBudgetUnits
    }
}

/// What a shadow map of a size costs a frame (cost units).
public struct Map3DWeatherAtmosphereShadowCost: Hashable, Codable, Sendable {
    public var size: Int
    public var costUnits: Int

    public init(size: Int, costUnits: Int) {
        self.size = size
        self.costUnits = costUnits
    }
}

/// The four kinds of standard verification case.
public enum Map3DWeatherAtmosphereCaseKind: String, CaseIterable, Codable, Hashable, Sendable {
    /// The light at a minute of a season.
    case sample
    /// A colour seen through the fog at a distance.
    case contrast
    /// A device's rain and shadow budget.
    case budget
    /// A grid cell with one field set to a value, validated.
    case reject
}

/// A standard verification case and its output, word for word.
public struct Map3DWeatherAtmosphereVerificationCase: Hashable, Codable, Sendable {
    public var id: String
    public var kind: Map3DWeatherAtmosphereCaseKind
    public var weather: Map3DWeatherAtmosphereKind
    public var season: Map3DWeatherAtmosphereSeason
    public var minuteOfDay: Int
    public var anchor: Map3DWeatherAtmosphereAnchor
    public var colorRGB: Int
    public var distanceMeters: Int
    public var tier: Map3DWeatherAtmosphereDeviceTier
    public var snow: Bool
    public var field: String
    public var value: Int
    public var expected: String

    public init(
        id: String, kind: Map3DWeatherAtmosphereCaseKind, weather: Map3DWeatherAtmosphereKind,
        season: Map3DWeatherAtmosphereSeason = .spring, minuteOfDay: Int = 0,
        anchor: Map3DWeatherAtmosphereAnchor = .dawn, colorRGB: Int = 0, distanceMeters: Int = 0,
        tier: Map3DWeatherAtmosphereDeviceTier = .gb4, snow: Bool = false, field: String = "", value: Int = 0,
        expected: String
    ) {
        self.id = id
        self.kind = kind
        self.weather = weather
        self.season = season
        self.minuteOfDay = minuteOfDay
        self.anchor = anchor
        self.colorRGB = colorRGB
        self.distanceMeters = distanceMeters
        self.tier = tier
        self.snow = snow
        self.field = field
        self.value = value
        self.expected = expected
    }

    public static func sample(
        _ id: String, _ weather: Map3DWeatherAtmosphereKind, _ season: Map3DWeatherAtmosphereSeason,
        minute: Int, expected: String
    ) -> Self {
        .init(id: id, kind: .sample, weather: weather, season: season, minuteOfDay: minute, expected: expected)
    }

    public static func contrast(
        _ id: String, _ weather: Map3DWeatherAtmosphereKind, _ season: Map3DWeatherAtmosphereSeason,
        minute: Int, rgb: Int, distance: Int, expected: String
    ) -> Self {
        .init(
            id: id, kind: .contrast, weather: weather, season: season, minuteOfDay: minute,
            colorRGB: rgb, distanceMeters: distance, expected: expected
        )
    }

    public static func budget(
        _ id: String, _ tier: Map3DWeatherAtmosphereDeviceTier, _ weather: Map3DWeatherAtmosphereKind,
        snow: Bool, expected: String
    ) -> Self {
        .init(id: id, kind: .budget, weather: weather, tier: tier, snow: snow, expected: expected)
    }

    public static func reject(
        _ id: String, _ weather: Map3DWeatherAtmosphereKind, _ anchor: Map3DWeatherAtmosphereAnchor,
        field: String, value: Int, expected: String
    ) -> Self {
        .init(id: id, kind: .reject, weather: weather, anchor: anchor, field: field, value: value, expected: expected)
    }
}

/// A real-world atmosphere the table must handle, and the verdicts of the
/// cases that stand for it.
public struct Map3DWeatherAtmosphereScenario: Hashable, Codable, Sendable {
    public var id: String
    public var title: String
    public var region: String
    public var caseIDs: [String]
    public var expectedVerdicts: [String]

    public init(id: String, title: String, region: String, caseIDs: [String], expectedVerdicts: [String]) {
        self.id = id
        self.title = title
        self.region = region
        self.caseIDs = caseIDs
        self.expectedVerdicts = expectedVerdicts
    }
}

/// Where a number comes from: a formula (exact), the decision's own
/// specification, or a game default not yet tuned by eye on a device
/// (every one of which is pending).
public enum Map3DWeatherAtmosphereProvenanceKind: String, CaseIterable, Codable, Hashable, Sendable {
    case exactMath
    case specified
    case gameDefault
}

public struct Map3DWeatherAtmosphereProvenance: Hashable, Codable, Sendable {
    public var key: String
    public var kind: Map3DWeatherAtmosphereProvenanceKind
    public var note: String

    public init(key: String, kind: Map3DWeatherAtmosphereProvenanceKind, note: String) {
        self.key = key
        self.kind = kind
        self.note = note
    }
}

/// The tables the engine reads, bundled so a test can hand it a changed copy.
public struct Map3DWeatherAtmosphereTable: Hashable, Codable, Sendable {
    public var anchorTimes: [Map3DWeatherAtmosphereAnchorTime]
    public var presets: [Map3DWeatherAtmospherePreset]
    public var weatherProfiles: [Map3DWeatherAtmosphereWeatherProfile]
    public var seasonProfiles: [Map3DWeatherAtmosphereSeasonProfile]
    public var deviceBudgets: [Map3DWeatherAtmosphereDeviceBudget]
    public var shadowCosts: [Map3DWeatherAtmosphereShadowCost]

    public init(
        anchorTimes: [Map3DWeatherAtmosphereAnchorTime], presets: [Map3DWeatherAtmospherePreset],
        weatherProfiles: [Map3DWeatherAtmosphereWeatherProfile], seasonProfiles: [Map3DWeatherAtmosphereSeasonProfile],
        deviceBudgets: [Map3DWeatherAtmosphereDeviceBudget], shadowCosts: [Map3DWeatherAtmosphereShadowCost]
    ) {
        self.anchorTimes = anchorTimes
        self.presets = presets
        self.weatherProfiles = weatherProfiles
        self.seasonProfiles = seasonProfiles
        self.deviceBudgets = deviceBudgets
        self.shadowCosts = shadowCosts
    }
}

/// Decision 1516's registry: the guards, the tables, the scenarios and the
/// sixteen standard cases.
public enum Map3DWeatherAtmosphereRegistry {
    // MARK: Guards (specified)

    public static let minutesPerDay = 1_440
    public static let minimumColorTemperatureK = 2_600
    public static let maximumColorTemperatureK = 6_800
    public static let maximumSunIntensityPermille = 1_000
    public static let minimumAmbientPermille = 180
    public static let maximumAmbientPermille = 750
    public static let minimumFogStartMeters = 180
    public static let minimumFogGapMeters = 400
    public static let maxFogOpacityCeilingPermille = 780
    public static let nearCheckDistanceMeters = 400
    public static let minimumContrastLumaSteps = 18
    public static let lumaWeightRed = 2_126
    public static let lumaWeightGreen = 7_152
    public static let lumaWeightBlue = 722
    public static let lumaWeightTotal = 10_000
    public static let maximumSeasonShiftMinutes = 90

    // MARK: Guards (game defaults)

    /// Sun and ambient together at most this: nothing washes out white.
    public static let exposureCeilingPermille = 1_600
    /// The sky's and the fog's luma stay inside this band: never a black
    /// mass, never a white sheet.
    public static let displayLumaFloor = 24
    public static let displayLumaCeiling = 240
    /// The fog's colour keeps low saturation (largest channel minus
    /// smallest), so the miniature's own colours stay its own.
    public static let fogChromaCeiling = 64
    /// The season may push the fog out at most this far (‰).
    public static let maximumFogDistancePermille = 1_200
    /// Snow asks for this share (‰) of the rain's particles.
    public static let snowParticlePermille = 600
    /// Cost units: a particle costs 1 / this, a wet road's mirror this much.
    public static let particleCostDivisor = 10
    public static let reflectionCostUnits = 140

    // MARK: Anchors (specified)

    public static let anchorTimes: [Map3DWeatherAtmosphereAnchorTime] = [
        .init(anchor: .dawn, minuteOfDay: 330),
        .init(anchor: .noon, minuteOfDay: 720),
        .init(anchor: .dusk, minuteOfDay: 1_080),
        .init(anchor: .night, minuteOfDay: 1_350),
    ]

    // MARK: Weather × time of day (game defaults)

    public static let presets: [Map3DWeatherAtmospherePreset] = [
        .init(weather: .clear, anchor: .dawn, colorTemperatureK: 3_200, sunIntensityPermille: 420, ambientIntensityPermille: 360, skyTintRGB: 0xF2C9A0, fogColorRGB: 0xE8D4C0, fogStartMeters: 1_400, fogEndMeters: 6_000),
        .init(weather: .clear, anchor: .noon, colorTemperatureK: 5_600, sunIntensityPermille: 1_000, ambientIntensityPermille: 600, skyTintRGB: 0x9CC8F0, fogColorRGB: 0xDCE6F0, fogStartMeters: 2_400, fogEndMeters: 9_000),
        .init(weather: .clear, anchor: .dusk, colorTemperatureK: 2_600, sunIntensityPermille: 380, ambientIntensityPermille: 340, skyTintRGB: 0xF0A878, fogColorRGB: 0xE6C4A8, fogStartMeters: 1_600, fogEndMeters: 7_000),
        .init(weather: .clear, anchor: .night, colorTemperatureK: 6_200, sunIntensityPermille: 90, ambientIntensityPermille: 220, skyTintRGB: 0x1C2440, fogColorRGB: 0x2A3450, fogStartMeters: 900, fogEndMeters: 4_200),
        .init(weather: .partlyCloudy, anchor: .dawn, colorTemperatureK: 3_400, sunIntensityPermille: 340, ambientIntensityPermille: 380, skyTintRGB: 0xE6C8AC, fogColorRGB: 0xDCD0C4, fogStartMeters: 1_200, fogEndMeters: 5_200),
        .init(weather: .partlyCloudy, anchor: .noon, colorTemperatureK: 5_800, sunIntensityPermille: 780, ambientIntensityPermille: 640, skyTintRGB: 0xA8C4DE, fogColorRGB: 0xD8E0E8, fogStartMeters: 2_000, fogEndMeters: 7_800),
        .init(weather: .partlyCloudy, anchor: .dusk, colorTemperatureK: 2_800, sunIntensityPermille: 300, ambientIntensityPermille: 360, skyTintRGB: 0xE0B090, fogColorRGB: 0xDCC4B0, fogStartMeters: 1_300, fogEndMeters: 6_000),
        .init(weather: .partlyCloudy, anchor: .night, colorTemperatureK: 6_300, sunIntensityPermille: 70, ambientIntensityPermille: 210, skyTintRGB: 0x1E2638, fogColorRGB: 0x2C3446, fogStartMeters: 800, fogEndMeters: 3_600),
        .init(weather: .overcast, anchor: .dawn, colorTemperatureK: 4_600, sunIntensityPermille: 180, ambientIntensityPermille: 420, skyTintRGB: 0xC4C8CE, fogColorRGB: 0xC8CCD0, fogStartMeters: 800, fogEndMeters: 3_600),
        .init(weather: .overcast, anchor: .noon, colorTemperatureK: 6_500, sunIntensityPermille: 420, ambientIntensityPermille: 700, skyTintRGB: 0xC8CED6, fogColorRGB: 0xD0D4DA, fogStartMeters: 1_200, fogEndMeters: 5_000),
        .init(weather: .overcast, anchor: .dusk, colorTemperatureK: 4_200, sunIntensityPermille: 160, ambientIntensityPermille: 400, skyTintRGB: 0xB8B6B8, fogColorRGB: 0xC0BEC0, fogStartMeters: 900, fogEndMeters: 3_800),
        .init(weather: .overcast, anchor: .night, colorTemperatureK: 6_400, sunIntensityPermille: 40, ambientIntensityPermille: 200, skyTintRGB: 0x22262E, fogColorRGB: 0x30343C, fogStartMeters: 600, fogEndMeters: 2_800),
        .init(weather: .lightRain, anchor: .dawn, colorTemperatureK: 4_800, sunIntensityPermille: 140, ambientIntensityPermille: 400, skyTintRGB: 0xAEB6C0, fogColorRGB: 0xB4BCC6, fogStartMeters: 500, fogEndMeters: 2_400),
        .init(weather: .lightRain, anchor: .noon, colorTemperatureK: 6_600, sunIntensityPermille: 320, ambientIntensityPermille: 680, skyTintRGB: 0xB8C2CC, fogColorRGB: 0xC0C8D2, fogStartMeters: 700, fogEndMeters: 3_200),
        .init(weather: .lightRain, anchor: .dusk, colorTemperatureK: 4_400, sunIntensityPermille: 120, ambientIntensityPermille: 380, skyTintRGB: 0xA2A8B2, fogColorRGB: 0xACB2BC, fogStartMeters: 550, fogEndMeters: 2_500),
        .init(weather: .lightRain, anchor: .night, colorTemperatureK: 6_500, sunIntensityPermille: 30, ambientIntensityPermille: 190, skyTintRGB: 0x1E242E, fogColorRGB: 0x2A303A, fogStartMeters: 400, fogEndMeters: 2_000),
        .init(weather: .heavyRain, anchor: .dawn, colorTemperatureK: 5_200, sunIntensityPermille: 80, ambientIntensityPermille: 380, skyTintRGB: 0x8E98A4, fogColorRGB: 0x98A2AE, fogStartMeters: 220, fogEndMeters: 1_100),
        .init(weather: .heavyRain, anchor: .noon, colorTemperatureK: 6_800, sunIntensityPermille: 200, ambientIntensityPermille: 650, skyTintRGB: 0x9CA6B2, fogColorRGB: 0xA4AEBA, fogStartMeters: 300, fogEndMeters: 1_400),
        .init(weather: .heavyRain, anchor: .dusk, colorTemperatureK: 4_800, sunIntensityPermille: 70, ambientIntensityPermille: 360, skyTintRGB: 0x868E9A, fogColorRGB: 0x8E96A2, fogStartMeters: 240, fogEndMeters: 1_150),
        .init(weather: .heavyRain, anchor: .night, colorTemperatureK: 6_600, sunIntensityPermille: 20, ambientIntensityPermille: 180, skyTintRGB: 0x1A1F28, fogColorRGB: 0x262C36, fogStartMeters: 200, fogEndMeters: 950),
        .init(weather: .morningMist, anchor: .dawn, colorTemperatureK: 3_600, sunIntensityPermille: 220, ambientIntensityPermille: 460, skyTintRGB: 0xDCD8D2, fogColorRGB: 0xE4E2DE, fogStartMeters: 180, fogEndMeters: 620),
        .init(weather: .morningMist, anchor: .noon, colorTemperatureK: 5_400, sunIntensityPermille: 860, ambientIntensityPermille: 640, skyTintRGB: 0xB4CCE0, fogColorRGB: 0xDDE4EA, fogStartMeters: 900, fogEndMeters: 4_200),
        .init(weather: .morningMist, anchor: .dusk, colorTemperatureK: 3_000, sunIntensityPermille: 300, ambientIntensityPermille: 380, skyTintRGB: 0xD8B89C, fogColorRGB: 0xD6CCC2, fogStartMeters: 500, fogEndMeters: 2_400),
        .init(weather: .morningMist, anchor: .night, colorTemperatureK: 6_000, sunIntensityPermille: 50, ambientIntensityPermille: 200, skyTintRGB: 0x20283A, fogColorRGB: 0x343C4C, fogStartMeters: 260, fogEndMeters: 1_200),
    ]

    public static let weatherProfiles: [Map3DWeatherAtmosphereWeatherProfile] = [
        .init(weather: .clear, maxFogOpacityPermille: 520, precipitationDemand: 0),
        .init(weather: .partlyCloudy, maxFogOpacityPermille: 580, precipitationDemand: 0),
        .init(weather: .overcast, maxFogOpacityPermille: 650, precipitationDemand: 0),
        .init(weather: .lightRain, maxFogOpacityPermille: 700, precipitationDemand: 1_200),
        .init(weather: .heavyRain, maxFogOpacityPermille: 780, precipitationDemand: 4_000),
        .init(weather: .morningMist, maxFogOpacityPermille: 760, precipitationDemand: 0),
    ]

    // MARK: Seasons (shifts specified, climate game defaults)

    public static let seasonProfiles: [Map3DWeatherAtmosphereSeasonProfile] = [
        .init(season: .spring, dawnShiftMinutes: 0, duskShiftMinutes: 0, colorTemperatureShiftK: 0, sunIntensityPermille: 950, fogDistancePermille: 1_000),
        .init(season: .summer, dawnShiftMinutes: -45, duskShiftMinutes: 45, colorTemperatureShiftK: 100, sunIntensityPermille: 1_000, fogDistancePermille: 1_000),
        .init(season: .autumn, dawnShiftMinutes: 0, duskShiftMinutes: 0, colorTemperatureShiftK: 0, sunIntensityPermille: 950, fogDistancePermille: 1_080),
        .init(season: .winter, dawnShiftMinutes: 45, duskShiftMinutes: -45, colorTemperatureShiftK: -150, sunIntensityPermille: 850, fogDistancePermille: 1_040),
    ]

    // MARK: Devices (game defaults; shadow sizes specified)

    public static let deviceBudgets: [Map3DWeatherAtmosphereDeviceBudget] = [
        .init(tier: .gb4, particleCap: 900, shadowMapSize: 2_048, degradedShadowMapSize: 1_024, reflectionInLightRain: false, reflectionInHeavyRain: false, frameBudgetUnits: 220),
        .init(tier: .gb6, particleCap: 1_800, shadowMapSize: 2_048, degradedShadowMapSize: 1_024, reflectionInLightRain: true, reflectionInHeavyRain: false, frameBudgetUnits: 420),
        .init(tier: .gb8, particleCap: 3_000, shadowMapSize: 4_096, degradedShadowMapSize: 2_048, reflectionInLightRain: true, reflectionInHeavyRain: true, frameBudgetUnits: 800),
        .init(tier: .gb12Plus, particleCap: 5_000, shadowMapSize: 4_096, degradedShadowMapSize: 4_096, reflectionInLightRain: true, reflectionInHeavyRain: true, frameBudgetUnits: 1_200),
    ]

    public static let shadowCosts: [Map3DWeatherAtmosphereShadowCost] = [
        .init(size: 1_024, costUnits: 60),
        .init(size: 2_048, costUnits: 160),
        .init(size: 4_096, costUnits: 420),
    ]

    public static let table = Map3DWeatherAtmosphereTable(
        anchorTimes: anchorTimes, presets: presets, weatherProfiles: weatherProfiles,
        seasonProfiles: seasonProfiles, deviceBudgets: deviceBudgets, shadowCosts: shadowCosts
    )

    // MARK: The sixteen standard cases (outputs word for word)

    public static let cases: [Map3DWeatherAtmosphereVerificationCase] = [
        .sample("C01", .clear, .spring, minute: 720, expected: "C01 sample clear/spring@12:00 seg=noon>dusk+0/360 K=5600 sun=950 amb=600 sky=#9CC8F0 fog=#DCE6F0 fogRange=2400..9000 maxFog=520 verdict=ok"),
        .sample("C02", .clear, .summer, minute: 285, expected: "C02 sample clear/summer@04:45 seg=dawn>noon+0/435 K=3300 sun=420 amb=360 sky=#F2C9A0 fog=#E8D4C0 fogRange=1400..6000 maxFog=520 verdict=ok"),
        .sample("C03", .clear, .winter, minute: 375, expected: "C03 sample clear/winter@06:15 seg=dawn>noon+0/345 K=3050 sun=357 amb=360 sky=#F2C9A0 fog=#E8D4C0 fogRange=1456..6240 maxFog=520 verdict=ok"),
        .sample("C04", .heavyRain, .summer, minute: 930, expected: "C04 sample heavyRain/summer@15:30 seg=noon>dusk+210/405 K=5862 sun=132 amb=499 sky=#9099A5 fog=#98A1AD fogRange=268..1270 maxFog=780 verdict=ok"),
        .sample("C05", .morningMist, .autumn, minute: 360, expected: "C05 sample morningMist/autumn@06:00 seg=dawn>noon+30/390 K=3738 sun=255 amb=473 sky=#D8D7D3 fog=#E3E2DE fogRange=253..966 maxFog=760 verdict=ok"),
        .sample("C06", .clear, .autumn, minute: 1_050, expected: "C06 sample clear/autumn@17:30 seg=noon>dusk+330/360 K=2850 sun=409 amb=361 sky=#E9AA82 fog=#E5C6AE fogRange=1799..7739 maxFog=520 verdict=ok"),
        .sample("C07", .overcast, .summer, minute: 600, expected: "C07 sample overcast/summer@10:00 seg=dawn>noon+315/435 K=6075 sun=353 amb=622 sky=#C6CCD3 fog=#CDD1D7 fogRange=1089..4613 maxFog=650 verdict=ok"),
        .sample("C08", .morningMist, .spring, minute: 1_320, expected: "C08 sample morningMist/spring@22:00 seg=dusk>night+240/270 K=5666 sun=73 amb=220 sky=#343844 fog=#464C59 fogRange=286..1333 maxFog=760 verdict=ok"),
        .sample("C09", .partlyCloudy, .winter, minute: 780, expected: "C09 sample partlyCloudy/winter@13:00 seg=noon>dusk+60/315 K=5078 sun=584 amb=586 sky=#B2C0CF fog=#D8DADD fogRange=1940..7755 maxFog=580 verdict=ok"),
        .sample("C10", .clear, .spring, minute: 1_439, expected: "C10 sample clear/spring@23:59 seg=night>dawn+89/420 K=5564 sun=151 amb=249 sky=#494654 fog=#525567 fogRange=1005..4581 maxFog=520 verdict=ok"),
        .sample("C11", .clear, .spring, minute: 1, expected: "C11 sample clear/spring@00:01 seg=night>dawn+91/420 K=5550 sun=152 amb=250 sky=#4A4754 fog=#535668 fogRange=1008..4590 maxFog=520 verdict=ok"),
        .contrast("C12", .morningMist, .spring, minute: 330, rgb: 0xC8CCD0, distance: 400, expected: "C12 contrast morningMist/spring@05:30 d=400 src=#C8CCD0 fogF=500 shown=#D6D7D7 luma=214/226 contrast=12 verdict=liftRequired lift=-6 lifted=#D0D1D1 liftedContrast=18"),
        .contrast("C13", .heavyRain, .summer, minute: 930, rgb: 0xE8532B, distance: 400, expected: "C13 contrast heavyRain/summer@15:30 d=400 src=#E8532B fogF=131 shown=#DE5D3C luma=118/159 contrast=41 verdict=ok"),
        .budget("C14", .gb4, .heavyRain, snow: false, expected: "C14 budget gb4/heavyRain snow=0 demand=4000 particles=900 reflection=0 shadow=1024 cost=150/220 verdict=degraded"),
        .reject("C15", .clear, .noon, field: "fogStartMeters", value: 150, expected: "C15 reject clear/noon fogStartMeters=150 verdict=rejected problems=fogStartBelowMinimum"),
        .reject("C16", .heavyRain, .night, field: "ambientIntensityPermille", value: 120, expected: "C16 reject heavyRain/night ambientIntensityPermille=120 verdict=rejected problems=ambientBelowMinimum"),
    ]

    // MARK: The twelve scenarios

    public static let scenarios: [Map3DWeatherAtmosphereScenario] = [
        .init(id: "S01", title: "台北盆地夏日午後雷陣雨", region: "taipei", caseIDs: ["C04", "C13"], expectedVerdicts: ["ok", "ok"]),
        .init(id: "S02", title: "花東縱谷清晨山谷薄霧", region: "hualien-taitung", caseIDs: ["C05"], expectedVerdicts: ["ok"]),
        .init(id: "S03", title: "東京丸之內秋日黃昏", region: "tokyo", caseIDs: ["C06"], expectedVerdicts: ["ok"]),
        .init(id: "S04", title: "大阪梅田晴朗正午", region: "osaka", caseIDs: ["C01"], expectedVerdicts: ["ok"]),
        .init(id: "S05", title: "名古屋梅雨季陰天", region: "nagoya", caseIDs: ["C07"], expectedVerdicts: ["ok"]),
        .init(id: "S06", title: "香港維港濃霧夜景", region: "hong-kong", caseIDs: ["C08"], expectedVerdicts: ["ok"]),
        .init(id: "S07", title: "赫爾辛基冬日低日照短晝", region: "helsinki", caseIDs: ["C09", "C03"], expectedVerdicts: ["ok", "ok"]),
        .init(id: "S08", title: "跨午夜 23:59 -> 00:01 無跳變驗證", region: "any", caseIDs: ["C10", "C11"], expectedVerdicts: ["ok", "ok"]),
        .init(id: "S09", title: "400 m 濃霧列車對比度護欄攔截", region: "any", caseIDs: ["C12"], expectedVerdicts: ["liftRequired"]),
        .init(id: "S10", title: "4 GB 舊機大雨特效降級", region: "any", caseIDs: ["C14"], expectedVerdicts: ["degraded"]),
        .init(id: "S11", title: "非法 fogStart < 180 配置攔截", region: "any", caseIDs: ["C15"], expectedVerdicts: ["rejected"]),
        .init(id: "S12", title: "非法 ambient < 180 配置攔截", region: "any", caseIDs: ["C16"], expectedVerdicts: ["rejected"]),
    ]

    // MARK: Provenance (every gameDefault is pending)

    public static let provenance: [Map3DWeatherAtmosphereProvenance] = [
        .init(key: "cyclic-linear-interpolation", kind: .exactMath, note: "a + floorDiv((b - a) * elapsed, span) between neighbouring anchors, night to dawn across midnight"),
        .init(key: "floor-division", kind: .exactMath, note: "division rounds toward negative infinity in Swift and Python alike"),
        .init(key: "season-application", kind: .exactMath, note: "K + shift clamped to 2600...6800; sun and fog scaled by floorDiv(x * permille, 1000)"),
        .init(key: "fog-factor-linear", kind: .exactMath, note: "clamp(floorDiv((d - start) * 1000, end - start), 0, maxFogOpacity)"),
        .init(key: "fog-blend-rounding", kind: .exactMath, note: "channel floorDiv(c * (1000 - f) + fog * f + 500, 1000)"),
        .init(key: "rec709-luma", kind: .exactMath, note: "floorDiv(2126 R + 7152 G + 722 B, 10000)"),
        .init(key: "contrast-lift", kind: .exactMath, note: "every channel moved away from the fog by 18 - contrast steps, clamped 0...255"),
        .init(key: "anchor-minutes", kind: .specified, note: "dawn 330, noon 720, dusk 1080, night 1350"),
        .init(key: "season-shift-45", kind: .specified, note: "summer sunrise 45 minutes earlier and sunset 45 later, winter the reverse"),
        .init(key: "guard-thresholds", kind: .specified, note: "ambient >= 180, fog start >= 180, fog gap >= 400, max fog opacity <= 780, 2600...6800 K, sun <= 1000, ambient <= 750"),
        .init(key: "near-contrast-check", kind: .specified, note: "400 m, at least 18 luma steps"),
        .init(key: "shadow-map-sizes", kind: .specified, note: "1024, 2048 and 4096 texels a side"),
        .init(key: "fog-distance-clear", kind: .gameDefault, note: "clear fog start and end at the four anchors"),
        .init(key: "fog-distance-partlyCloudy", kind: .gameDefault, note: "partly cloudy fog start and end"),
        .init(key: "fog-distance-overcast", kind: .gameDefault, note: "overcast fog start and end"),
        .init(key: "fog-distance-lightRain", kind: .gameDefault, note: "light rain fog start and end"),
        .init(key: "fog-distance-heavyRain", kind: .gameDefault, note: "heavy rain fog start and end"),
        .init(key: "fog-distance-morningMist", kind: .gameDefault, note: "valley mist fog start and end"),
        .init(key: "sun-intensity-clear", kind: .gameDefault, note: "clear sun strength by sun elevation"),
        .init(key: "sun-intensity-partlyCloudy", kind: .gameDefault, note: "partly cloudy sun strength"),
        .init(key: "sun-intensity-overcast", kind: .gameDefault, note: "overcast sun strength"),
        .init(key: "sun-intensity-lightRain", kind: .gameDefault, note: "light rain sun strength"),
        .init(key: "sun-intensity-heavyRain", kind: .gameDefault, note: "heavy rain sun strength"),
        .init(key: "sun-intensity-morningMist", kind: .gameDefault, note: "valley mist sun strength"),
        .init(key: "ambient-and-colour-temperature", kind: .gameDefault, note: "ambient light and colour temperature of the 24 cells"),
        .init(key: "sky-and-fog-colours", kind: .gameDefault, note: "sky tint and fog colour of the 24 cells"),
        .init(key: "max-fog-opacity-per-weather", kind: .gameDefault, note: "520 / 580 / 650 / 700 / 780 / 760"),
        .init(key: "season-climate", kind: .gameDefault, note: "season colour temperature shift, sun scale and fog push"),
        .init(key: "precipitation-demand", kind: .gameDefault, note: "light rain 1200, heavy rain 4000 particles"),
        .init(key: "snow-particle-share", kind: .gameDefault, note: "snow asks for 600 permille of the rain"),
        .init(key: "particle-cap-gb4", kind: .gameDefault, note: "900 particles"),
        .init(key: "particle-cap-gb6", kind: .gameDefault, note: "1800 particles"),
        .init(key: "particle-cap-gb8", kind: .gameDefault, note: "3000 particles"),
        .init(key: "particle-cap-gb12Plus", kind: .gameDefault, note: "5000 particles"),
        .init(key: "shadow-map-per-tier", kind: .gameDefault, note: "dry and wet shadow map size of each tier"),
        .init(key: "wet-road-reflection-per-tier", kind: .gameDefault, note: "which tiers mirror wet roads under light and heavy rain"),
        .init(key: "frame-cost-model", kind: .gameDefault, note: "particle divisor 10, reflection 140, shadow 60 / 160 / 420, budgets 220 / 420 / 800 / 1200"),
        .init(key: "exposure-ceiling", kind: .gameDefault, note: "sun plus ambient at most 1600 permille"),
        .init(key: "display-luma-band", kind: .gameDefault, note: "sky and fog luma 24...240"),
        .init(key: "fog-chroma-ceiling", kind: .gameDefault, note: "fog colour channel spread at most 64"),
    ]

    /// The game defaults not yet tuned by eye on a device.
    public static var pendingKeys: [String] {
        provenance.filter { $0.kind == .gameDefault }.map(\.key)
    }
}
