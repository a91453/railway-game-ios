import Foundation
import GameCore

// Decision 2585 (H10: Hong Kong March–April spring morning mist rules and
// decision 1516 atmosphere integration).
//
// Pure value types, deterministic integer hashing, zero side effects:
// - Region gate: Hong Kong (`RegionID.hongKong`) only. All other playable
//   regions (Taiwan, Kyushu/Fukuoka, Kansai, Rovaniemi) and future regions
//   always produce zero mist.
// - Season/date gate: March and April only (Hong Kong Observatory spring fog
//   season). Deterministic SplitMix64 date hashing selects exactly 6 distinct
//   days in March and 6 distinct days in April per game year and seed.
// - Weather gate: clear sky (`WorldSky.clear`) only; rain, thunderstorm and
//   typhoon always produce zero mist.
// - Time window: 05:00–09:00 game time (minutes 300...540), rising smoothly
//   over 05:00–05:30 (to decision 1516's dawn anchor 330), holding at full
//   strength 05:30–08:30, and dissipating gently over 08:30–09:00.
// - Operational clarity red line: enabled only in viewing, follow-train, and
//   photo modes; track-building and route-editing modes always force intensity
//   to 0 so players' editing sightlines are never obscured.
// - Atmosphere bridge: blends decision 1516 `Map3DWeatherAtmosphereEngine`
//   `.clear` and `.morningMist` samples using the exact integer permille
//   weight so Swift and Kotlin produce bit-identical results.

/// Which 3D interaction mode is active when evaluating morning mist.
public enum Map3DMorningMistViewMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Free camera viewing with no construction or route editor open.
    case viewing
    /// Following a player or real-timetable train.
    case followTrain
    /// Photo / postcard camera mode.
    case photo
    /// Track / station / building construction mode (mist forced to 0).
    case trackBuilding
    /// Line / route / stop editing mode (mist forced to 0).
    case routeEditing

    /// Operational clarity red line: only viewing, follow-train, and photo
    /// modes permit morning mist; building and route-editing modes force 0.
    public var allowsMist: Bool {
        switch self {
        case .viewing, .followTrain, .photo:
            return true
        case .trackBuilding, .routeEditing:
            return false
        }
    }

    /// Maps presentation UI flags to a morning-mist view mode, prioritizing
    /// route-editing and construction suppression over viewing/follow/photo.
    public init(
        tool: ConstructionTool,
        isEditingRoute: Bool = false,
        isPhotoMode: Bool = false,
        isFollowingTrain: Bool = false
    ) {
        if isEditingRoute {
            self = .routeEditing
        } else if ScreenTools.showsBuildingTools(tool: tool) {
            self = .trackBuilding
        } else if isPhotoMode {
            self = .photo
        } else if isFollowingTrain {
            self = .followTrain
        } else {
            self = .viewing
        }
    }
}

/// Pure evaluation result of the Hong Kong spring morning mist rules at a
/// single point in game time and interaction mode.
public struct Map3DMorningMistState: Codable, Hashable, Sendable {
    /// Whether the calendar date is one of the 6 deterministic mist days for
    /// Hong Kong in March or April (independent of sky, time of day, or mode).
    public let isMistDay: Bool
    /// Whether morning mist would otherwise be active right now, except the
    /// operational clarity red line suppressed it for track building or route
    /// editing.
    public let suppressedByMode: Bool
    /// Exact integer mist weight in thousandths (`0...1_000`), shared across
    /// Swift and Kotlin for deterministic atmosphere blending.
    public let intensityPermille: Int
    /// Smooth mist weight in `0.0...1.0` (`Double(intensityPermille) / 1_000.0`).
    public var intensity: Double { Double(intensityPermille) / Double(Map3DMorningMist.permilleWhole) }
    /// Whether any mist is currently visible (`intensityPermille > 0`).
    public var isActive: Bool { intensityPermille > 0 }

    public init(isMistDay: Bool, suppressedByMode: Bool, intensityPermille: Int) {
        self.isMistDay = isMistDay
        self.suppressedByMode = suppressedByMode
        self.intensityPermille = min(max(intensityPermille, 0), Map3DMorningMist.permilleWhole)
    }

    /// Inactive reading with zero mist.
    public static let none = Map3DMorningMistState(isMistDay: false, suppressedByMode: false, intensityPermille: 0)
}

/// Decision 2585 (H10): deterministic Hong Kong March–April spring morning mist
/// rule engine and decision 1516 atmosphere blender.
public enum Map3DMorningMist {
    // MARK: Constants

    /// Whole permille scale matching decision 1516.
    public static let permilleWhole = 1_000
    /// Calendar months eligible for Hong Kong spring mist (March and April).
    public static let mistMonths: [Int] = [3, 4]
    /// Exact number of misty mornings per eligible month (HKO spring fog).
    public static let mistDaysPerMonth = 6
    /// Game-time window start: 05:00 (`5 * 60`).
    public static let windowStartMinute = 300
    /// End of 30-minute smooth fade-in: 05:30 (`5 * 60 + 30`, decision 1516 dawn anchor).
    public static let rampUpEndMinute = 330
    /// Start of 30-minute smooth fade-out: 08:30 (`8 * 60 + 30`).
    public static let fadeOutStartMinute = 510
    /// Game-time window end: 09:00 (`9 * 60`).
    public static let windowEndMinute = 540
    /// Length of fade-in ramp (minutes).
    public static let rampUpMinutes = rampUpEndMinute - windowStartMinute
    /// Length of fade-out ramp (minutes).
    public static let fadeOutMinutes = windowEndMinute - fadeOutStartMinute
    /// Domain separation constant (`"HKMIST01"` in ASCII) for SplitMix64 hashing.
    public static let hashDomain: UInt64 = 0x484B_4D49_5354_3031

    // MARK: Region gate

    /// Whether `region` is eligible for spring morning mist (Hong Kong only).
    public static func supports(region: RegionID) -> Bool {
        region == .hongKong
    }

    /// Infers the morning-mist region from a live `GameWorld`'s geo anchor
    /// (Hong Kong maps map to `.hongKong`; all other maps map to non-HK).
    public static func region(for world: GameWorld) -> RegionID {
        switch Map3DRegionLook(world: world).streets {
        case .hongKong: return .hongKong
        case .taiwan: return .taiwan
        case .japan: return .fukuoka
        case .finland: return .rovaniemi
        }
    }

    // MARK: Deterministic 6-day monthly hash

    /// Standard SplitMix64 mixing step using unsigned wrapping arithmetic,
    /// identical between Swift `UInt64` and Kotlin `ULong`.
    public static func splitMix64(_ x: UInt64) -> UInt64 {
        var z = x &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Deterministic 64-bit hash rank for a calendar date and world seed.
    public static func dayRank(year: Int64, month: Int, day: Int, seed: UInt64 = 0) -> UInt64 {
        var h = splitMix64(seed ^ hashDomain)
        h = splitMix64(h ^ UInt64(bitPattern: year))
        h = splitMix64(h ^ UInt64(bitPattern: Int64(month)))
        h = splitMix64(h ^ UInt64(bitPattern: Int64(day)))
        return h
    }

    /// The exact 6 distinct misty days (1-based, sorted ascending) for `month`
    /// of `year` under `seed`. Returns `[]` outside March (3) and April (4).
    public static func mistDays(year: Int64, month: Int, seed: UInt64 = 0) -> [Int] {
        guard month == 3 || month == 4 else { return [] }
        let totalDays = month == 3 ? 31 : 30
        let ranked = (1...totalDays).map { day in
            (rank: dayRank(year: year, month: month, day: day, seed: seed), day: day)
        }
        let chosen = ranked
            .sorted { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
                return lhs.day < rhs.day
            }
            .prefix(mistDaysPerMonth)
            .map(\.day)
            .sorted()
        return chosen
    }

    /// Whether `(year, month, day)` is one of Hong Kong's 6 spring mist days.
    public static func isMistDay(year: Int64, month: Int, day: Int, seed: UInt64 = 0) -> Bool {
        guard month == 3 || month == 4 else { return false }
        let totalDays = month == 3 ? 31 : 30
        guard (1...totalDays).contains(day) else { return false }
        return mistDays(year: year, month: month, seed: seed).contains(day)
    }

    /// Whether `date` is one of Hong Kong's 6 spring mist days.
    public static func isMistDay(date: CalendarDate, seed: UInt64 = 0) -> Bool {
        isMistDay(year: date.year, month: date.month, day: date.day, seed: seed)
    }

    /// Whether game day `gameDay` (via `GameCalendar`) is a Hong Kong spring
    /// mist day.
    public static func isMistDay(gameDay: Int64, seed: UInt64 = 0) -> Bool {
        isMistDay(date: GameCalendar.date(ofDay: gameDay), seed: seed)
    }

    // MARK: Smooth 05:00–09:00 intensity curve

    /// Exact integer smoothstep `u^2 * (3 - 2u)` in permille (`0...1_000`) for
    /// `step` in `0...span` (`span > 0`), rounded half-up.
    public static func smoothstepPermille(step: Int, span: Int) -> Int {
        guard span > 0 else { return step > 0 ? permilleWhole : 0 }
        if step <= 0 { return 0 }
        if step >= span { return permilleWhole }
        let x = Int64(step)
        let s = Int64(span)
        let denom = s * s * s
        let numerator = x * x * (3 * s - 2 * x) * Int64(permilleWhole) + denom / 2
        return Int(numerator / denom)
    }

    /// Smooth mist weight in thousandths (`0...1_000`) at integer `minuteOfDay`
    /// (wrapped modulo 1,440):
    /// - `<= 05:00` (300) and `>= 09:00` (540): `0`
    /// - `05:00–05:30` (300..<330): cubic smoothstep ramp-up
    /// - `05:30–08:30` (330...510): full `1_000`
    /// - `08:30–09:00` (510..<540): cubic smoothstep fade-out
    public static func timeWeightPermille(minuteOfDay: Int) -> Int {
        let minute = Map3DWeatherAtmosphereEngine.normalizedMinute(minuteOfDay)
        if minute <= windowStartMinute || minute >= windowEndMinute {
            return 0
        }
        if minute < rampUpEndMinute {
            return smoothstepPermille(step: minute - windowStartMinute, span: rampUpMinutes)
        }
        if minute <= fadeOutStartMinute {
            return permilleWhole
        }
        return smoothstepPermille(step: windowEndMinute - minute, span: fadeOutMinutes)
    }

    /// Continuous smooth mist weight in `0.0...1.0` for fractional minutes of
    /// the day (e.g. per-frame rendering at 1× speed).
    public static func smoothWeight(minuteOfDay: Double) -> Double {
        guard minuteOfDay.isFinite else { return 0 }
        let day = Double(Map3DWeatherAtmosphereRegistry.minutesPerDay)
        var minute = minuteOfDay.truncatingRemainder(dividingBy: day)
        if minute < 0 { minute += day }
        let start = Double(windowStartMinute)
        let rampEnd = Double(rampUpEndMinute)
        let fadeStart = Double(fadeOutStartMinute)
        let end = Double(windowEndMinute)
        if minute <= start || minute >= end { return 0 }
        if minute < rampEnd {
            let u = (minute - start) / Double(rampUpMinutes)
            return u * u * (3.0 - 2.0 * u)
        }
        if minute <= fadeStart { return 1.0 }
        let u = (end - minute) / Double(fadeOutMinutes)
        return u * u * (3.0 - 2.0 * u)
    }

    // MARK: Rule evaluation

    /// Evaluates Hong Kong spring morning mist rules for explicit calendar,
    /// clock, sky, region, and interaction mode inputs.
    public static func evaluate(
        region: RegionID,
        year: Int64,
        month: Int,
        day: Int,
        minuteOfDay: Int,
        sky: WorldSky,
        mode: Map3DMorningMistViewMode,
        seed: UInt64 = 0
    ) -> Map3DMorningMistState {
        guard supports(region: region) else { return .none }
        let mistDay = isMistDay(year: year, month: month, day: day, seed: seed)
        guard mistDay else { return .none }
        guard sky == .clear else {
            return Map3DMorningMistState(isMistDay: true, suppressedByMode: false, intensityPermille: 0)
        }
        let rawWeight = timeWeightPermille(minuteOfDay: minuteOfDay)
        guard rawWeight > 0 else {
            return Map3DMorningMistState(isMistDay: true, suppressedByMode: false, intensityPermille: 0)
        }
        if !mode.allowsMist {
            return Map3DMorningMistState(isMistDay: true, suppressedByMode: true, intensityPermille: 0)
        }
        return Map3DMorningMistState(isMistDay: true, suppressedByMode: false, intensityPermille: rawWeight)
    }

    /// Convenience overload taking a `CalendarDate`.
    public static func evaluate(
        region: RegionID,
        date: CalendarDate,
        minuteOfDay: Int,
        sky: WorldSky,
        mode: Map3DMorningMistViewMode,
        seed: UInt64 = 0
    ) -> Map3DMorningMistState {
        evaluate(
            region: region,
            year: date.year,
            month: date.month,
            day: date.day,
            minuteOfDay: minuteOfDay,
            sky: sky,
            mode: mode,
            seed: seed
        )
    }

    /// Convenience overload taking a `GameTime` (resolves calendar date and
    /// minute of day via `GameCalendar`).
    public static func evaluate(
        region: RegionID,
        gameTime: GameTime,
        sky: WorldSky,
        mode: Map3DMorningMistViewMode,
        seed: UInt64 = 0
    ) -> Map3DMorningMistState {
        let daySeconds = GameTime.secondsPerDay
        let rawDay = gameTime.seconds / daySeconds
        let remainder = gameTime.seconds % daySeconds
        let gameDay = remainder < 0 ? rawDay - 1 : rawDay
        let secondsOfDay = remainder < 0 ? remainder + daySeconds : remainder
        let minuteOfDay = Int(secondsOfDay / GameTime.secondsPerMinute)
        return evaluate(
            region: region,
            date: GameCalendar.date(ofDay: gameDay),
            minuteOfDay: minuteOfDay,
            sky: sky,
            mode: mode,
            seed: seed
        )
    }

    /// Convenience overload reading region, clock, sky, and weather seed from
    /// a `GameWorld` without mutating any state.
    public static func evaluate(
        world: GameWorld,
        mode: Map3DMorningMistViewMode,
        seedOverride: UInt64? = nil
    ) -> Map3DMorningMistState {
        let resolvedSeed = seedOverride ?? world.disruptions?.seed.map(UInt64.init) ?? 0
        return evaluate(
            region: region(for: world),
            gameTime: world.clock.now,
            sky: world.skyToday,
            mode: mode,
            seed: resolvedSeed
        )
    }

    // MARK: Decision 1516 atmosphere bridge

    /// Maps `WorldSky` to its baseline decision 1516 atmosphere weather kind.
    public static func baseAtmosphereKind(for sky: WorldSky) -> Map3DWeatherAtmosphereKind {
        switch sky {
        case .clear: return .clear
        case .rain: return .lightRain
        case .thunderstorm, .typhoon: return .heavyRain
        }
    }

    /// Blends a decision 1516 `.clear` sample toward a `.morningMist` sample by
    /// `intensityPermille` (`0...1_000`) using exact integer `floorDiv`
    /// interpolation, preserving every decision 1516 lighting and fog guard.
    public static func blendAtmosphere(
        clear: Map3DWeatherAtmosphereSample,
        morningMist: Map3DWeatherAtmosphereSample,
        intensityPermille: Int
    ) -> Map3DWeatherAtmosphereSample {
        let t = Map3DWeatherAtmosphereEngine.clamp(intensityPermille, 0, permilleWhole)
        if t == 0 { return clear }
        if t == permilleWhole { return morningMist }
        return Map3DWeatherAtmosphereSample(
            weather: .morningMist,
            season: clear.season,
            minuteOfDay: clear.minuteOfDay,
            fromAnchor: clear.fromAnchor,
            toAnchor: clear.toAnchor,
            elapsedMinutes: clear.elapsedMinutes,
            spanMinutes: clear.spanMinutes,
            colorTemperatureK: Map3DWeatherAtmosphereEngine.lerp(
                clear.colorTemperatureK, morningMist.colorTemperatureK, elapsed: t, span: permilleWhole
            ),
            sunIntensityPermille: Map3DWeatherAtmosphereEngine.lerp(
                clear.sunIntensityPermille, morningMist.sunIntensityPermille, elapsed: t, span: permilleWhole
            ),
            ambientIntensityPermille: Map3DWeatherAtmosphereEngine.lerp(
                clear.ambientIntensityPermille, morningMist.ambientIntensityPermille, elapsed: t, span: permilleWhole
            ),
            skyTintRGB: Map3DWeatherAtmosphereEngine.lerpRGB(
                clear.skyTintRGB, morningMist.skyTintRGB, elapsed: t, span: permilleWhole
            ),
            fogColorRGB: Map3DWeatherAtmosphereEngine.lerpRGB(
                clear.fogColorRGB, morningMist.fogColorRGB, elapsed: t, span: permilleWhole
            ),
            fogStartMeters: Map3DWeatherAtmosphereEngine.lerp(
                clear.fogStartMeters, morningMist.fogStartMeters, elapsed: t, span: permilleWhole
            ),
            fogEndMeters: Map3DWeatherAtmosphereEngine.lerp(
                clear.fogEndMeters, morningMist.fogEndMeters, elapsed: t, span: permilleWhole
            ),
            maxFogOpacityPermille: Map3DWeatherAtmosphereEngine.lerp(
                clear.maxFogOpacityPermille, morningMist.maxFogOpacityPermille, elapsed: t, span: permilleWhole
            )
        )
    }

    /// Produces the decision 1516 `Map3DWeatherAtmosphereSample` corresponding
    /// to `state` at `minuteOfDay` in `season`. When `state` is inactive or
    /// `baseWeather` is not `.clear`, returns the baseline sample untouched.
    public static func atmosphereSample(
        for state: Map3DMorningMistState,
        minuteOfDay: Int,
        season: Map3DWeatherAtmosphereSeason = .spring,
        baseWeather: Map3DWeatherAtmosphereKind = .clear,
        in table: Map3DWeatherAtmosphereTable = Map3DWeatherAtmosphereRegistry.table
    ) -> Map3DWeatherAtmosphereSample? {
        guard state.intensityPermille > 0, baseWeather == .clear else {
            return Map3DWeatherAtmosphereEngine.sample(baseWeather, season: season, minuteOfDay: minuteOfDay, in: table)
        }
        guard let clear = Map3DWeatherAtmosphereEngine.sample(.clear, season: season, minuteOfDay: minuteOfDay, in: table),
              let mist = Map3DWeatherAtmosphereEngine.sample(.morningMist, season: season, minuteOfDay: minuteOfDay, in: table)
        else { return nil }
        return blendAtmosphere(clear: clear, morningMist: mist, intensityPermille: state.intensityPermille)
    }

    /// Evaluates both the morning mist state and its blended decision 1516
    /// atmosphere sample in a single deterministic call.
    public static func evaluateAtmosphere(
        region: RegionID,
        year: Int64,
        month: Int,
        day: Int,
        minuteOfDay: Int,
        sky: WorldSky,
        mode: Map3DMorningMistViewMode,
        seed: UInt64 = 0,
        season: Map3DWeatherAtmosphereSeason = .spring,
        in table: Map3DWeatherAtmosphereTable = Map3DWeatherAtmosphereRegistry.table
    ) -> (state: Map3DMorningMistState, atmosphere: Map3DWeatherAtmosphereSample?) {
        let state = evaluate(
            region: region,
            year: year,
            month: month,
            day: day,
            minuteOfDay: minuteOfDay,
            sky: sky,
            mode: mode,
            seed: seed
        )
        let sample = atmosphereSample(
            for: state,
            minuteOfDay: minuteOfDay,
            season: season,
            baseWeather: baseAtmosphereKind(for: sky),
            in: table
        )
        return (state, sample)
    }
}
