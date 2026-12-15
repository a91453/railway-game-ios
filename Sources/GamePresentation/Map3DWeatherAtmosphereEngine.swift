import Foundation

// Decision 1516: the integer engine over ``Map3DWeatherAtmosphereRegistry``.
// Four parts: the season-shifted, cyclic interpolation round the day; the
// fog blend and the Rec. 709 luma contrast check; the device's rain, snow,
// wet road and shadow budget; and the standard cases' word-for-word output.
// Every division is ``Map3DWeatherAtmosphereEngine/floorDiv(_:_:)``, which
// rounds as Python's `//` does, so the checker reproduces every digit.

/// The light at one minute of one season under one weather.
public struct Map3DWeatherAtmosphereSample: Hashable, Codable, Sendable {
    public var weather: Map3DWeatherAtmosphereKind
    public var season: Map3DWeatherAtmosphereSeason
    public var minuteOfDay: Int
    /// The anchors the minute lies between, how far past the first and
    /// how long the span is (minutes).
    public var fromAnchor: Map3DWeatherAtmosphereAnchor
    public var toAnchor: Map3DWeatherAtmosphereAnchor
    public var elapsedMinutes: Int
    public var spanMinutes: Int
    public var colorTemperatureK: Int
    public var sunIntensityPermille: Int
    public var ambientIntensityPermille: Int
    public var skyTintRGB: Int
    public var fogColorRGB: Int
    public var fogStartMeters: Int
    public var fogEndMeters: Int
    public var maxFogOpacityPermille: Int
}

/// A colour seen through the fog, and whether it still stands out of it.
public struct Map3DWeatherAtmosphereContrastReport: Hashable, Codable, Sendable {
    public var distanceMeters: Int
    public var sourceRGB: Int
    public var fogFactorPermille: Int
    public var shownRGB: Int
    public var lumaShown: Int
    public var lumaFog: Int
    public var contrast: Int
    /// `ok`, `liftRequired` (the lift below reaches the threshold) or
    /// `liftSaturated` (a channel ran out before it did).
    public var verdict: String
    /// The steps every channel of the shown colour is moved, away from the
    /// fog (negative darkens); 0 when the contrast is enough.
    public var suggestedLiftSteps: Int
    public var liftedRGB: Int
    public var liftedContrast: Int

    public var contrastLiftRequired: Bool { verdict != "ok" }
}

/// What a device draws of the weather.
public struct Map3DWeatherAtmosphereBudgetDecision: Hashable, Codable, Sendable {
    public var tier: Map3DWeatherAtmosphereDeviceTier
    public var weather: Map3DWeatherAtmosphereKind
    public var snow: Bool
    public var demand: Int
    public var particles: Int
    public var wetRoadReflection: Bool
    public var shadowMapSize: Int
    public var costUnits: Int
    public var budgetUnits: Int
    /// `full`, `degraded` (fewer particles, no mirror or a smaller shadow
    /// map than the tier's best) or `overBudget`.
    public var verdict: String
}

public enum Map3DWeatherAtmosphereEngine {
    public typealias Registry = Map3DWeatherAtmosphereRegistry

    // MARK: Integer arithmetic

    /// `a / b` rounded toward negative infinity (`b > 0`), as Python's `//`.
    public static func floorDiv(_ a: Int, _ b: Int) -> Int {
        precondition(b > 0, "floorDiv needs a positive divisor")
        let quotient = a / b
        return (a % b != 0 && a < 0) ? quotient - 1 : quotient
    }

    public static func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(max(value, low), high)
    }

    /// The value `elapsed / span` of the way from `a` to `b`.
    public static func lerp(_ a: Int, _ b: Int, elapsed: Int, span: Int) -> Int {
        a + floorDiv((b - a) * elapsed, span)
    }

    public static func red(_ rgb: Int) -> Int { (rgb >> 16) & 0xFF }
    public static func green(_ rgb: Int) -> Int { (rgb >> 8) & 0xFF }
    public static func blue(_ rgb: Int) -> Int { rgb & 0xFF }

    public static func rgb(_ r: Int, _ g: Int, _ b: Int) -> Int {
        (clamp(r, 0, 255) << 16) | (clamp(g, 0, 255) << 8) | clamp(b, 0, 255)
    }

    public static func lerpRGB(_ a: Int, _ b: Int, elapsed: Int, span: Int) -> Int {
        rgb(
            lerp(red(a), red(b), elapsed: elapsed, span: span),
            lerp(green(a), green(b), elapsed: elapsed, span: span),
            lerp(blue(a), blue(b), elapsed: elapsed, span: span)
        )
    }

    /// Rec. 709 luma, 0...255.
    public static func luma(_ color: Int) -> Int {
        floorDiv(
            Registry.lumaWeightRed * red(color) + Registry.lumaWeightGreen * green(color)
                + Registry.lumaWeightBlue * blue(color),
            Registry.lumaWeightTotal
        )
    }

    /// The largest channel minus the smallest.
    public static func chroma(_ color: Int) -> Int {
        let channels = [red(color), green(color), blue(color)]
        return (channels.max() ?? 0) - (channels.min() ?? 0)
    }

    // MARK: 1. The day round the clock

    public static func normalizedMinute(_ minute: Int) -> Int {
        let day = Registry.minutesPerDay
        return ((minute % day) + day) % day
    }

    public static func seasonProfile(
        _ season: Map3DWeatherAtmosphereSeason, in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> Map3DWeatherAtmosphereSeasonProfile? {
        table.seasonProfiles.first { $0.season == season }
    }

    public static func weatherProfile(
        _ weather: Map3DWeatherAtmosphereKind, in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> Map3DWeatherAtmosphereWeatherProfile? {
        table.weatherProfiles.first { $0.weather == weather }
    }

    public static func preset(
        _ weather: Map3DWeatherAtmosphereKind, _ anchor: Map3DWeatherAtmosphereAnchor,
        in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> Map3DWeatherAtmospherePreset? {
        table.presets.first { $0.weather == weather && $0.anchor == anchor }
    }

    /// The anchors' minutes in a season: dawn and dusk moved by its shifts.
    public static func anchorTimes(
        season: Map3DWeatherAtmosphereSeason, in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> [Map3DWeatherAtmosphereAnchorTime] {
        let profile = seasonProfile(season, in: table)
        return table.anchorTimes.map { time in
            switch time.anchor {
            case .dawn: return .init(anchor: .dawn, minuteOfDay: time.minuteOfDay + (profile?.dawnShiftMinutes ?? 0))
            case .dusk: return .init(anchor: .dusk, minuteOfDay: time.minuteOfDay + (profile?.duskShiftMinutes ?? 0))
            case .noon, .night: return time
            }
        }
    }

    /// The anchors a minute lies between, how far past the first, and the span.
    public static func segment(
        minuteOfDay: Int, season: Map3DWeatherAtmosphereSeason,
        in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> (from: Map3DWeatherAtmosphereAnchor, to: Map3DWeatherAtmosphereAnchor, elapsed: Int, span: Int)? {
        let times = anchorTimes(season: season, in: table)
        guard times.count >= 2, let first = times.first, let last = times.last else { return nil }
        let minute = normalizedMinute(minuteOfDay)
        for index in 0 ..< times.count - 1 where times[index].minuteOfDay <= minute && minute < times[index + 1].minuteOfDay {
            return (
                times[index].anchor, times[index + 1].anchor,
                minute - times[index].minuteOfDay, times[index + 1].minuteOfDay - times[index].minuteOfDay
            )
        }
        let day = Registry.minutesPerDay
        let elapsed = minute >= last.minuteOfDay ? minute - last.minuteOfDay : minute + day - last.minuteOfDay
        return (last.anchor, first.anchor, elapsed, first.minuteOfDay + day - last.minuteOfDay)
    }

    /// The light at `minuteOfDay` (any integer, taken round the clock).
    public static func sample(
        _ weather: Map3DWeatherAtmosphereKind, season: Map3DWeatherAtmosphereSeason, minuteOfDay: Int,
        in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> Map3DWeatherAtmosphereSample? {
        guard let seg = segment(minuteOfDay: minuteOfDay, season: season, in: table),
              seg.span > 0,
              let a = preset(weather, seg.from, in: table),
              let b = preset(weather, seg.to, in: table),
              let climate = seasonProfile(season, in: table),
              let profile = weatherProfile(weather, in: table)
        else { return nil }
        let e = seg.elapsed
        let s = seg.span
        let kelvin = lerp(a.colorTemperatureK, b.colorTemperatureK, elapsed: e, span: s)
        let sun = lerp(a.sunIntensityPermille, b.sunIntensityPermille, elapsed: e, span: s)
        let fogStart = lerp(a.fogStartMeters, b.fogStartMeters, elapsed: e, span: s)
        let fogEnd = lerp(a.fogEndMeters, b.fogEndMeters, elapsed: e, span: s)
        return Map3DWeatherAtmosphereSample(
            weather: weather, season: season, minuteOfDay: normalizedMinute(minuteOfDay),
            fromAnchor: seg.from, toAnchor: seg.to, elapsedMinutes: e, spanMinutes: s,
            colorTemperatureK: clamp(
                kelvin + climate.colorTemperatureShiftK,
                Registry.minimumColorTemperatureK, Registry.maximumColorTemperatureK
            ),
            sunIntensityPermille: floorDiv(sun * climate.sunIntensityPermille, 1_000),
            ambientIntensityPermille: lerp(a.ambientIntensityPermille, b.ambientIntensityPermille, elapsed: e, span: s),
            skyTintRGB: lerpRGB(a.skyTintRGB, b.skyTintRGB, elapsed: e, span: s),
            fogColorRGB: lerpRGB(a.fogColorRGB, b.fogColorRGB, elapsed: e, span: s),
            fogStartMeters: floorDiv(fogStart * climate.fogDistancePermille, 1_000),
            fogEndMeters: floorDiv(fogEnd * climate.fogDistancePermille, 1_000),
            maxFogOpacityPermille: profile.maxFogOpacityPermille
        )
    }

    /// The guards a sample breaks (none, for every minute of the table).
    public static func validate(sample: Map3DWeatherAtmosphereSample) -> [String] {
        var problems: [String] = []
        if sample.colorTemperatureK < Registry.minimumColorTemperatureK
            || sample.colorTemperatureK > Registry.maximumColorTemperatureK {
            problems.append("colorTemperatureOutOfRange")
        }
        if sample.sunIntensityPermille < 0 || sample.sunIntensityPermille > Registry.maximumSunIntensityPermille {
            problems.append("sunIntensityOutOfRange")
        }
        if sample.ambientIntensityPermille < Registry.minimumAmbientPermille { problems.append("ambientBelowMinimum") }
        if sample.ambientIntensityPermille > Registry.maximumAmbientPermille { problems.append("ambientAboveMaximum") }
        if sample.sunIntensityPermille + sample.ambientIntensityPermille > Registry.exposureCeilingPermille {
            problems.append("exposureAboveCeiling")
        }
        if sample.fogStartMeters < Registry.minimumFogStartMeters { problems.append("fogStartBelowMinimum") }
        if sample.fogEndMeters - sample.fogStartMeters < Registry.minimumFogGapMeters { problems.append("fogGapBelowMinimum") }
        if sample.maxFogOpacityPermille < 0 || sample.maxFogOpacityPermille > Registry.maxFogOpacityCeilingPermille {
            problems.append("maxFogOpacityAboveCeiling")
        }
        return problems
    }

    /// The guards a grid cell breaks.
    public static func validate(preset: Map3DWeatherAtmospherePreset) -> [String] {
        var problems: [String] = []
        if preset.colorTemperatureK < Registry.minimumColorTemperatureK
            || preset.colorTemperatureK > Registry.maximumColorTemperatureK {
            problems.append("colorTemperatureOutOfRange")
        }
        if preset.sunIntensityPermille < 0 || preset.sunIntensityPermille > Registry.maximumSunIntensityPermille {
            problems.append("sunIntensityOutOfRange")
        }
        if preset.ambientIntensityPermille < Registry.minimumAmbientPermille { problems.append("ambientBelowMinimum") }
        if preset.ambientIntensityPermille > Registry.maximumAmbientPermille { problems.append("ambientAboveMaximum") }
        if preset.sunIntensityPermille + preset.ambientIntensityPermille > Registry.exposureCeilingPermille {
            problems.append("exposureAboveCeiling")
        }
        if preset.fogStartMeters < Registry.minimumFogStartMeters { problems.append("fogStartBelowMinimum") }
        if preset.fogEndMeters - preset.fogStartMeters < Registry.minimumFogGapMeters { problems.append("fogGapBelowMinimum") }
        if !(0 ... 0xFFFFFF).contains(preset.skyTintRGB) || !(0 ... 0xFFFFFF).contains(preset.fogColorRGB) {
            problems.append("rgbOutOfRange")
            return problems
        }
        let band = Registry.displayLumaFloor ... Registry.displayLumaCeiling
        if !band.contains(luma(preset.skyTintRGB)) { problems.append("skyLumaOutOfBand") }
        if !band.contains(luma(preset.fogColorRGB)) { problems.append("fogLumaOutOfBand") }
        if chroma(preset.fogColorRGB) > Registry.fogChromaCeiling { problems.append("fogChromaAboveCeiling") }
        return problems
    }

    // MARK: 2. Fog and readability

    public static func fogFactorPermille(distanceMeters: Int, fogStartMeters: Int, fogEndMeters: Int, maxOpacityPermille: Int) -> Int {
        let gap = max(fogEndMeters - fogStartMeters, 1)
        return clamp(floorDiv((distanceMeters - fogStartMeters) * 1_000, gap), 0, maxOpacityPermille)
    }

    public static func blend(_ color: Int, fog: Int, factorPermille f: Int) -> Int {
        func mix(_ c: Int, _ g: Int) -> Int { floorDiv(c * (1_000 - f) + g * f + 500, 1_000) }
        return rgb(mix(red(color), red(fog)), mix(green(color), green(fog)), mix(blue(color), blue(fog)))
    }

    /// `color` at `distanceMeters` through the sample's fog, and the lift it
    /// needs to keep ``Map3DWeatherAtmosphereRegistry/minimumContrastLumaSteps``.
    public static func contrast(
        of color: Int, distanceMeters: Int, sample: Map3DWeatherAtmosphereSample
    ) -> Map3DWeatherAtmosphereContrastReport {
        let factor = fogFactorPermille(
            distanceMeters: distanceMeters, fogStartMeters: sample.fogStartMeters,
            fogEndMeters: sample.fogEndMeters, maxOpacityPermille: sample.maxFogOpacityPermille
        )
        let shown = blend(color, fog: sample.fogColorRGB, factorPermille: factor)
        let lumaShown = luma(shown)
        let lumaFog = luma(sample.fogColorRGB)
        let contrast = abs(lumaShown - lumaFog)
        let threshold = Registry.minimumContrastLumaSteps
        guard contrast < threshold else {
            return .init(
                distanceMeters: distanceMeters, sourceRGB: color, fogFactorPermille: factor, shownRGB: shown,
                lumaShown: lumaShown, lumaFog: lumaFog, contrast: contrast, verdict: "ok",
                suggestedLiftSteps: 0, liftedRGB: shown, liftedContrast: contrast
            )
        }
        let darken = lumaShown < lumaFog || (lumaShown == lumaFog && lumaFog >= 128)
        let steps = (threshold - contrast) * (darken ? -1 : 1)
        let lifted = rgb(red(shown) + steps, green(shown) + steps, blue(shown) + steps)
        let liftedContrast = abs(luma(lifted) - lumaFog)
        return .init(
            distanceMeters: distanceMeters, sourceRGB: color, fogFactorPermille: factor, shownRGB: shown,
            lumaShown: lumaShown, lumaFog: lumaFog, contrast: contrast,
            verdict: liftedContrast >= threshold ? "liftRequired" : "liftSaturated",
            suggestedLiftSteps: steps, liftedRGB: lifted, liftedContrast: liftedContrast
        )
    }

    // MARK: 3. Rain, snow, wet roads and shadows by device

    public static func shadowCost(_ size: Int, in table: Map3DWeatherAtmosphereTable = Registry.table) -> Int? {
        table.shadowCosts.first { $0.size == size }?.costUnits
    }

    public static func budget(
        tier: Map3DWeatherAtmosphereDeviceTier, weather: Map3DWeatherAtmosphereKind, snow: Bool,
        in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> Map3DWeatherAtmosphereBudgetDecision? {
        guard let device = table.deviceBudgets.first(where: { $0.tier == tier }),
              let profile = weatherProfile(weather, in: table)
        else { return nil }
        let wet = profile.precipitationDemand > 0
        let demand = snow ? floorDiv(profile.precipitationDemand * Registry.snowParticlePermille, 1_000) : profile.precipitationDemand
        let particles = min(demand, device.particleCap)
        let reflection: Bool
        switch weather {
        case .lightRain: reflection = !snow && device.reflectionInLightRain
        case .heavyRain: reflection = !snow && device.reflectionInHeavyRain
        case .clear, .partlyCloudy, .overcast, .morningMist: reflection = false
        }
        let shadow = wet ? device.degradedShadowMapSize : device.shadowMapSize
        guard let shadowUnits = shadowCost(shadow, in: table) else { return nil }
        let cost = floorDiv(particles, Registry.particleCostDivisor) + (reflection ? Registry.reflectionCostUnits : 0) + shadowUnits
        let mirrorLost = wet && !snow && !reflection
        let verdict: String
        if cost > device.frameBudgetUnits {
            verdict = "overBudget"
        } else if particles < demand || mirrorLost || shadow < device.shadowMapSize {
            verdict = "degraded"
        } else {
            verdict = "full"
        }
        return .init(
            tier: tier, weather: weather, snow: snow, demand: demand, particles: particles,
            wetRoadReflection: reflection, shadowMapSize: shadow, costUnits: cost,
            budgetUnits: device.frameBudgetUnits, verdict: verdict
        )
    }

    // MARK: 4. The standard cases

    public static func hhmm(_ minute: Int) -> String {
        let m = normalizedMinute(minute)
        let hours = m / 60
        let minutes = m % 60
        return (hours < 10 ? "0" : "") + String(hours) + ":" + (minutes < 10 ? "0" : "") + String(minutes)
    }

    public static func hex(_ color: Int) -> String {
        let digits = String(color & 0xFFFFFF, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    /// A grid cell with one field set to `value`.
    public static func tampered(_ preset: Map3DWeatherAtmospherePreset, field: String, value: Int) -> Map3DWeatherAtmospherePreset? {
        var changed = preset
        switch field {
        case "colorTemperatureK": changed.colorTemperatureK = value
        case "sunIntensityPermille": changed.sunIntensityPermille = value
        case "ambientIntensityPermille": changed.ambientIntensityPermille = value
        case "skyTintRGB": changed.skyTintRGB = value
        case "fogColorRGB": changed.fogColorRGB = value
        case "fogStartMeters": changed.fogStartMeters = value
        case "fogEndMeters": changed.fogEndMeters = value
        default: return nil
        }
        return changed
    }

    /// The case's output line, word for word.
    public static func format(
        _ item: Map3DWeatherAtmosphereVerificationCase, in table: Map3DWeatherAtmosphereTable = Registry.table
    ) -> String {
        let head = item.id + " " + item.kind.rawValue + " "
        switch item.kind {
        case .sample:
            guard let s = sample(item.weather, season: item.season, minuteOfDay: item.minuteOfDay, in: table) else {
                return head + "unavailable"
            }
            let problems = validate(sample: s)
            return head + item.weather.rawValue + "/" + item.season.rawValue + "@" + hhmm(s.minuteOfDay)
                + " seg=" + s.fromAnchor.rawValue + ">" + s.toAnchor.rawValue
                + "+" + String(s.elapsedMinutes) + "/" + String(s.spanMinutes)
                + " K=" + String(s.colorTemperatureK) + " sun=" + String(s.sunIntensityPermille)
                + " amb=" + String(s.ambientIntensityPermille)
                + " sky=" + hex(s.skyTintRGB) + " fog=" + hex(s.fogColorRGB)
                + " fogRange=" + String(s.fogStartMeters) + ".." + String(s.fogEndMeters)
                + " maxFog=" + String(s.maxFogOpacityPermille)
                + " verdict=" + (problems.isEmpty ? "ok" : "guard:" + problems.joined(separator: ","))
        case .contrast:
            guard let s = sample(item.weather, season: item.season, minuteOfDay: item.minuteOfDay, in: table) else {
                return head + "unavailable"
            }
            let r = contrast(of: item.colorRGB, distanceMeters: item.distanceMeters, sample: s)
            var line = head + item.weather.rawValue + "/" + item.season.rawValue + "@" + hhmm(s.minuteOfDay)
                + " d=" + String(r.distanceMeters) + " src=" + hex(r.sourceRGB)
                + " fogF=" + String(r.fogFactorPermille) + " shown=" + hex(r.shownRGB)
                + " luma=" + String(r.lumaShown) + "/" + String(r.lumaFog)
                + " contrast=" + String(r.contrast) + " verdict=" + r.verdict
            if r.contrastLiftRequired {
                line += " lift=" + String(r.suggestedLiftSteps) + " lifted=" + hex(r.liftedRGB)
                    + " liftedContrast=" + String(r.liftedContrast)
            }
            return line
        case .budget:
            guard let d = budget(tier: item.tier, weather: item.weather, snow: item.snow, in: table) else {
                return head + "unavailable"
            }
            return head + d.tier.rawValue + "/" + d.weather.rawValue + " snow=" + (d.snow ? "1" : "0")
                + " demand=" + String(d.demand) + " particles=" + String(d.particles)
                + " reflection=" + (d.wetRoadReflection ? "1" : "0") + " shadow=" + String(d.shadowMapSize)
                + " cost=" + String(d.costUnits) + "/" + String(d.budgetUnits) + " verdict=" + d.verdict
        case .reject:
            guard let cell = preset(item.weather, item.anchor, in: table),
                  let changed = tampered(cell, field: item.field, value: item.value)
            else { return head + "unavailable" }
            let problems = validate(preset: changed)
            return head + item.weather.rawValue + "/" + item.anchor.rawValue + " " + item.field + "=" + String(item.value)
                + (problems.isEmpty ? " verdict=accepted" : " verdict=rejected problems=" + problems.joined(separator: ","))
        }
    }

    /// The verdict word of an output line.
    public static func verdict(of line: String) -> String {
        guard let range = line.range(of: " verdict=") else { return "" }
        let rest = line[range.upperBound...]
        return String(rest.prefix { $0 != " " })
    }

    // MARK: The whole registry

    /// Every problem of the registry; empty when it holds.
    public static func validateRegistry(
        _ table: Map3DWeatherAtmosphereTable = Registry.table,
        cases: [Map3DWeatherAtmosphereVerificationCase] = Registry.cases,
        scenarios: [Map3DWeatherAtmosphereScenario] = Registry.scenarios,
        provenance: [Map3DWeatherAtmosphereProvenance] = Registry.provenance
    ) -> [String] {
        var problems: [String] = []
        // Anchors: the four, in order, inside the day.
        if table.anchorTimes.map(\.anchor) != Map3DWeatherAtmosphereAnchor.allCases {
            problems.append("anchorsNotInOrder")
        }
        let minutes = table.anchorTimes.map(\.minuteOfDay)
        if zip(minutes, minutes.dropFirst()).contains(where: { $0 >= $1 })
            || minutes.contains(where: { $0 < 0 || $0 >= Registry.minutesPerDay }) {
            problems.append("anchorMinutesInvalid")
        }
        // The grid: every cell once, each inside its guards.
        for weather in Map3DWeatherAtmosphereKind.allCases {
            for anchor in Map3DWeatherAtmosphereAnchor.allCases {
                let cells = table.presets.filter { $0.weather == weather && $0.anchor == anchor }
                let name = weather.rawValue + "/" + anchor.rawValue
                if cells.isEmpty { problems.append("missingPreset:" + name) }
                if cells.count > 1 { problems.append("duplicatePreset:" + name) }
                for cell in cells {
                    problems += validate(preset: cell).map { "preset:" + name + ":" + $0 }
                }
            }
        }
        // Weathers.
        for weather in Map3DWeatherAtmosphereKind.allCases {
            let profiles = table.weatherProfiles.filter { $0.weather == weather }
            guard profiles.count == 1, let profile = profiles.first else {
                problems.append("weatherProfileCount:" + weather.rawValue)
                continue
            }
            if profile.maxFogOpacityPermille < 0 || profile.maxFogOpacityPermille > Registry.maxFogOpacityCeilingPermille {
                problems.append("maxFogOpacityAboveCeiling:" + weather.rawValue)
            }
            let wet = weather == .lightRain || weather == .heavyRain
            if profile.precipitationDemand < 0 || wet != (profile.precipitationDemand > 0) {
                problems.append("precipitationDemandInvalid:" + weather.rawValue)
            }
        }
        // Seasons: inside their limits, and the day's anchors still in order.
        for season in Map3DWeatherAtmosphereSeason.allCases {
            let profiles = table.seasonProfiles.filter { $0.season == season }
            guard profiles.count == 1, let p = profiles.first else {
                problems.append("seasonProfileCount:" + season.rawValue)
                continue
            }
            let limit = Registry.maximumSeasonShiftMinutes
            if abs(p.dawnShiftMinutes) > limit || abs(p.duskShiftMinutes) > limit {
                problems.append("seasonShiftTooLarge:" + season.rawValue)
            }
            if p.sunIntensityPermille <= 0 || p.sunIntensityPermille > 1_000 {
                problems.append("seasonSunInvalid:" + season.rawValue)
            }
            if p.fogDistancePermille < 1_000 || p.fogDistancePermille > Registry.maximumFogDistancePermille {
                problems.append("seasonFogInvalid:" + season.rawValue)
            }
            let shifted = anchorTimes(season: season, in: table).map(\.minuteOfDay)
            if zip(shifted, shifted.dropFirst()).contains(where: { $0 >= $1 })
                || shifted.contains(where: { $0 < 0 || $0 >= Registry.minutesPerDay }) {
                problems.append("seasonAnchorsOutOfOrder:" + season.rawValue)
            }
        }
        // Every minute of every season and weather holds the guards.
        if problems.isEmpty {
            dayLoop: for weather in Map3DWeatherAtmosphereKind.allCases {
                for season in Map3DWeatherAtmosphereSeason.allCases {
                    for minute in 0 ..< Registry.minutesPerDay {
                        guard let s = sample(weather, season: season, minuteOfDay: minute, in: table) else {
                            problems.append("dayGuard:" + weather.rawValue + "/" + season.rawValue + ":unavailable")
                            break dayLoop
                        }
                        let found = validate(sample: s)
                        if !found.isEmpty {
                            problems.append(
                                "dayGuard:" + weather.rawValue + "/" + season.rawValue + "@" + String(minute) + ":"
                                    + found.joined(separator: ",")
                            )
                            break dayLoop
                        }
                    }
                }
            }
        }
        // Devices.
        let sizes = Set(table.shadowCosts.map(\.size))
        if sizes != [1_024, 2_048, 4_096] { problems.append("shadowSizesInvalid") }
        var previousCap = -1
        for tier in Map3DWeatherAtmosphereDeviceTier.allCases {
            let budgets = table.deviceBudgets.filter { $0.tier == tier }
            guard budgets.count == 1, let b = budgets.first else {
                problems.append("deviceBudgetCount:" + tier.rawValue)
                continue
            }
            if !sizes.contains(b.shadowMapSize) || !sizes.contains(b.degradedShadowMapSize)
                || b.degradedShadowMapSize > b.shadowMapSize {
                problems.append("shadowMapInvalid:" + tier.rawValue)
            }
            if b.particleCap < previousCap { problems.append("particleCapNotIncreasing:" + tier.rawValue) }
            previousCap = b.particleCap
            if tier == .gb4 && (b.reflectionInLightRain || b.reflectionInHeavyRain) {
                problems.append("reflectionOnLowestTier")
            }
            for weather in Map3DWeatherAtmosphereKind.allCases {
                for snow in [false, true] {
                    let label = tier.rawValue + "/" + weather.rawValue + "/" + (snow ? "snow" : "rain")
                    guard let d = budget(tier: tier, weather: weather, snow: snow, in: table) else {
                        problems.append("budgetUnavailable:" + label)
                        continue
                    }
                    if d.verdict == "overBudget" { problems.append("overBudget:" + label) }
                }
            }
        }
        // Cases.
        if cases.count != 16 { problems.append("caseCount") }
        if Set(cases.map(\.id)).count != cases.count { problems.append("duplicateCaseID") }
        for item in cases where format(item, in: table) != item.expected {
            problems.append("caseMismatch:" + item.id)
        }
        // Scenarios.
        if scenarios.count != 12 { problems.append("scenarioCount") }
        if Set(scenarios.map(\.id)).count != scenarios.count { problems.append("duplicateScenarioID") }
        for scenario in scenarios {
            if scenario.caseIDs.count != scenario.expectedVerdicts.count || scenario.caseIDs.isEmpty {
                problems.append("scenarioShape:" + scenario.id)
                continue
            }
            for (id, expected) in zip(scenario.caseIDs, scenario.expectedVerdicts) {
                guard let item = cases.first(where: { $0.id == id }) else {
                    problems.append("scenarioUnknownCase:" + scenario.id + ":" + id)
                    continue
                }
                if verdict(of: format(item, in: table)) != expected {
                    problems.append("scenarioVerdict:" + scenario.id + ":" + id)
                }
            }
        }
        // Provenance.
        if Set(provenance.map(\.key)).count != provenance.count { problems.append("duplicateProvenanceKey") }
        if !provenance.contains(where: { $0.kind == .gameDefault }) { problems.append("noPendingGameDefaults") }
        return problems
    }
}
