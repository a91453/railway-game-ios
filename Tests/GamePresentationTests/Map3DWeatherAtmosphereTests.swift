import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1516: the weather, time-of-day and season lighting table
/// (``Map3DWeatherAtmosphereRegistry``) and its integer engine
/// (``Map3DWeatherAtmosphereEngine``). The sixteen case lines are the same
/// word for word here, in docs/decisions/1516.md and in
/// tools/map3d-preview/weather_atmosphere_lighting_audit.py's recomputation.
final class Map3DWeatherAtmosphereTests: XCTestCase {
    private typealias Registry = Map3DWeatherAtmosphereRegistry
    private typealias Engine = Map3DWeatherAtmosphereEngine
    private typealias Weather = Map3DWeatherAtmosphereKind
    private typealias Season = Map3DWeatherAtmosphereSeason

    // MARK: Registry

    func testRegistryHasNoProblems() {
        XCTAssertEqual(Engine.validateRegistry(), [])
    }

    func testGridHasEveryWeatherAndAnchorOnce() {
        XCTAssertEqual(Weather.allCases.count, 6)
        XCTAssertEqual(Map3DWeatherAtmosphereAnchor.allCases.count, 4)
        XCTAssertEqual(Registry.presets.count, 24)
        for weather in Weather.allCases {
            for anchor in Map3DWeatherAtmosphereAnchor.allCases {
                XCTAssertEqual(
                    Registry.presets.filter { $0.weather == weather && $0.anchor == anchor }.count, 1,
                    "\(weather)/\(anchor)"
                )
            }
        }
        XCTAssertEqual(Registry.weatherProfiles.map(\.weather), Weather.allCases)
        XCTAssertEqual(Registry.seasonProfiles.map(\.season), Season.allCases)
        XCTAssertEqual(Registry.deviceBudgets.map(\.tier), Map3DWeatherAtmosphereDeviceTier.allCases)
    }

    func testSpecifiedConstants() {
        XCTAssertEqual(Registry.minutesPerDay, 1_440)
        XCTAssertEqual(Registry.minimumColorTemperatureK, 2_600)
        XCTAssertEqual(Registry.maximumColorTemperatureK, 6_800)
        XCTAssertEqual(Registry.maximumSunIntensityPermille, 1_000)
        XCTAssertEqual(Registry.minimumAmbientPermille, 180)
        XCTAssertEqual(Registry.maximumAmbientPermille, 750)
        XCTAssertEqual(Registry.minimumFogStartMeters, 180)
        XCTAssertEqual(Registry.minimumFogGapMeters, 400)
        XCTAssertEqual(Registry.maxFogOpacityCeilingPermille, 780)
        XCTAssertEqual(Registry.nearCheckDistanceMeters, 400)
        XCTAssertEqual(Registry.minimumContrastLumaSteps, 18)
        XCTAssertEqual(
            [Registry.lumaWeightRed, Registry.lumaWeightGreen, Registry.lumaWeightBlue, Registry.lumaWeightTotal],
            [2_126, 7_152, 722, 10_000]
        )
        XCTAssertEqual(Registry.lumaWeightRed + Registry.lumaWeightGreen + Registry.lumaWeightBlue, Registry.lumaWeightTotal)
        XCTAssertEqual(Registry.anchorTimes.map(\.minuteOfDay), [330, 720, 1_080, 1_350])
        XCTAssertEqual(Set(Registry.shadowCosts.map(\.size)), [1_024, 2_048, 4_096])
    }

    func testEveryCellHoldsItsGuards() {
        for preset in Registry.presets {
            let name = "\(preset.weather)/\(preset.anchor)"
            XCTAssertGreaterThanOrEqual(preset.ambientIntensityPermille, 180, name)
            XCTAssertLessThanOrEqual(preset.ambientIntensityPermille, 750, name)
            XCTAssertGreaterThanOrEqual(preset.fogStartMeters, 180, name)
            XCTAssertGreaterThanOrEqual(preset.fogEndMeters - preset.fogStartMeters, 400, name)
            XCTAssertTrue((2_600 ... 6_800).contains(preset.colorTemperatureK), name)
            XCTAssertTrue((0 ... 1_000).contains(preset.sunIntensityPermille), name)
            XCTAssertLessThanOrEqual(preset.sunIntensityPermille + preset.ambientIntensityPermille, Registry.exposureCeilingPermille, name)
            XCTAssertEqual(Engine.validate(preset: preset), [], name)
        }
        for profile in Registry.weatherProfiles {
            XCTAssertLessThanOrEqual(profile.maxFogOpacityPermille, 780, "\(profile.weather)")
        }
    }

    // MARK: 1. The day round the clock

    func testSeasonsMoveSunriseAndSunsetBy45Minutes() {
        func minutes(_ season: Season) -> [Int] { Engine.anchorTimes(season: season).map(\.minuteOfDay) }
        XCTAssertEqual(minutes(.spring), [330, 720, 1_080, 1_350])
        XCTAssertEqual(minutes(.autumn), [330, 720, 1_080, 1_350])
        XCTAssertEqual(minutes(.summer), [285, 720, 1_125, 1_350])
        XCTAssertEqual(minutes(.winter), [375, 720, 1_035, 1_350])
    }

    func testAnchorsGiveTheirCellInSpring() throws {
        // Spring moves nothing and pushes no fog; only the sun is scaled (950 ‰).
        for preset in Registry.presets {
            let minute = try XCTUnwrap(Registry.anchorTimes.first { $0.anchor == preset.anchor }).minuteOfDay
            let s = try XCTUnwrap(Engine.sample(preset.weather, season: .spring, minuteOfDay: minute))
            XCTAssertEqual(s.fromAnchor, preset.anchor)
            XCTAssertEqual(s.elapsedMinutes, 0)
            XCTAssertEqual(s.colorTemperatureK, preset.colorTemperatureK)
            XCTAssertEqual(s.ambientIntensityPermille, preset.ambientIntensityPermille)
            XCTAssertEqual(s.sunIntensityPermille, preset.sunIntensityPermille * 950 / 1_000)
            XCTAssertEqual(s.skyTintRGB, preset.skyTintRGB)
            XCTAssertEqual(s.fogColorRGB, preset.fogColorRGB)
            XCTAssertEqual(s.fogStartMeters, preset.fogStartMeters)
            XCTAssertEqual(s.fogEndMeters, preset.fogEndMeters)
        }
    }

    func testEveryMinuteOfEverySeasonHoldsTheGuards() throws {
        for weather in Weather.allCases {
            for season in Season.allCases {
                for minute in 0 ..< 1_440 {
                    let s = try XCTUnwrap(Engine.sample(weather, season: season, minuteOfDay: minute))
                    XCTAssertGreaterThanOrEqual(s.ambientIntensityPermille, 180)
                    XCTAssertGreaterThanOrEqual(s.fogStartMeters, 180)
                    XCTAssertGreaterThanOrEqual(s.fogEndMeters - s.fogStartMeters, 400)
                    XCTAssertLessThanOrEqual(s.maxFogOpacityPermille, 780)
                    XCTAssertEqual(Engine.validate(sample: s), [], "\(weather)/\(season)@\(minute)")
                }
            }
        }
    }

    func testMidnightHasNoJump() throws {
        for weather in Weather.allCases {
            for season in Season.allCases {
                let before = try XCTUnwrap(Engine.sample(weather, season: season, minuteOfDay: 1_439))
                let after = try XCTUnwrap(Engine.sample(weather, season: season, minuteOfDay: 0))
                XCTAssertEqual(before.fromAnchor, .night)
                XCTAssertEqual(after.fromAnchor, .night)
                XCTAssertEqual(after.elapsedMinutes, before.elapsedMinutes + 1)
                XCTAssertEqual(after.spanMinutes, before.spanMinutes)
                let bounds = stepBounds(weather, season)
                for (key, a, b) in values(before, after) {
                    XCTAssertLessThanOrEqual(abs(b - a), bounds[key] ?? 0, "\(weather)/\(season) \(key)")
                }
            }
        }
        // Minute 1,440 is midnight again, and a negative minute counts back.
        XCTAssertEqual(Engine.sample(.clear, season: .spring, minuteOfDay: 1_440), Engine.sample(.clear, season: .spring, minuteOfDay: 0))
        XCTAssertEqual(Engine.sample(.clear, season: .spring, minuteOfDay: -1), Engine.sample(.clear, season: .spring, minuteOfDay: 1_439))
    }

    func testNoMinuteJumpsAnywhereInTheDay() throws {
        for weather in Weather.allCases {
            for season in Season.allCases {
                let bounds = stepBounds(weather, season)
                var previous = try XCTUnwrap(Engine.sample(weather, season: season, minuteOfDay: 1_439))
                for minute in 0 ..< 1_440 {
                    let current = try XCTUnwrap(Engine.sample(weather, season: season, minuteOfDay: minute))
                    for (key, a, b) in values(previous, current) where abs(b - a) > bounds[key] ?? 0 {
                        XCTFail("\(weather)/\(season)@\(minute) \(key) jumps \(a) -> \(b)")
                    }
                    previous = current
                }
            }
        }
    }

    func testEachSegmentIsMonotone() throws {
        for weather in Weather.allCases {
            let times = Engine.anchorTimes(season: .spring)
            for index in 0 ..< times.count - 1 {
                var last = try XCTUnwrap(Engine.sample(weather, season: .spring, minuteOfDay: times[index].minuteOfDay))
                let end = try XCTUnwrap(Engine.sample(weather, season: .spring, minuteOfDay: times[index + 1].minuteOfDay))
                let rising = end.colorTemperatureK >= last.colorTemperatureK
                for minute in times[index].minuteOfDay + 1 ... times[index + 1].minuteOfDay {
                    let s = try XCTUnwrap(Engine.sample(weather, season: .spring, minuteOfDay: minute))
                    if rising {
                        XCTAssertGreaterThanOrEqual(s.colorTemperatureK, last.colorTemperatureK)
                    } else {
                        XCTAssertLessThanOrEqual(s.colorTemperatureK, last.colorTemperatureK)
                    }
                    last = s
                }
            }
        }
    }

    func testFloorDivisionMatchesPython() {
        XCTAssertEqual(Engine.floorDiv(7, 2), 3)
        XCTAssertEqual(Engine.floorDiv(-7, 2), -4)
        XCTAssertEqual(Engine.floorDiv(-6, 2), -3)
        XCTAssertEqual(Engine.lerp(6_200, 3_200, elapsed: 89, span: 420), 5_564)
    }

    // MARK: 2. Fog and readability

    func testFogFactorIsLinearAndClamped() {
        XCTAssertEqual(Engine.fogFactorPermille(distanceMeters: 100, fogStartMeters: 180, fogEndMeters: 620, maxOpacityPermille: 760), 0)
        XCTAssertEqual(Engine.fogFactorPermille(distanceMeters: 400, fogStartMeters: 180, fogEndMeters: 620, maxOpacityPermille: 760), 500)
        XCTAssertEqual(Engine.fogFactorPermille(distanceMeters: 5_000, fogStartMeters: 180, fogEndMeters: 620, maxOpacityPermille: 760), 760)
        XCTAssertEqual(Engine.blend(0x000000, fog: 0xFFFFFF, factorPermille: 500), 0x808080)
        XCTAssertEqual(Engine.blend(0x123456, fog: 0xABCDEF, factorPermille: 0), 0x123456)
    }

    func testRec709Luma() {
        XCTAssertEqual(Engine.luma(0xFFFFFF), 255)
        XCTAssertEqual(Engine.luma(0x000000), 0)
        XCTAssertEqual(Engine.luma(0x00FF00), 182)
        XCTAssertEqual(Engine.luma(0xFF0000), 54)
        XCTAssertEqual(Engine.luma(0x0000FF), 18)
    }

    func testStainlessTrainInMistAt400mNeedsALift() throws {
        let s = try XCTUnwrap(Engine.sample(.morningMist, season: .spring, minuteOfDay: 330))
        let report = Engine.contrast(of: 0xC8CCD0, distanceMeters: Registry.nearCheckDistanceMeters, sample: s)
        XCTAssertTrue(report.contrastLiftRequired)
        XCTAssertEqual(report.verdict, "liftRequired")
        XCTAssertEqual(report.contrast, 12)
        XCTAssertEqual(report.suggestedLiftSteps, -6)
        XCTAssertGreaterThanOrEqual(report.liftedContrast, Registry.minimumContrastLumaSteps)
        // An orange livery in heavy rain stands out without help.
        let rain = try XCTUnwrap(Engine.sample(.heavyRain, season: .summer, minuteOfDay: 930))
        XCTAssertFalse(Engine.contrast(of: 0xE8532B, distanceMeters: 400, sample: rain).contrastLiftRequired)
    }

    func testFogNeverSwallowsAColourWhole() throws {
        // However far, at most 780 ‰ of the fog: a black silhouette keeps some of itself.
        for weather in Weather.allCases {
            let s = try XCTUnwrap(Engine.sample(weather, season: .spring, minuteOfDay: 330))
            let report = Engine.contrast(of: 0x000000, distanceMeters: 100_000, sample: s)
            XCTAssertLessThanOrEqual(report.fogFactorPermille, 780)
            XCTAssertNotEqual(report.shownRGB, s.fogColorRGB, "\(weather)")
        }
    }

    // MARK: 3. Devices

    func testEveryTierStaysInsideItsBudget() throws {
        for tier in Map3DWeatherAtmosphereDeviceTier.allCases {
            for weather in Weather.allCases {
                for snow in [false, true] {
                    let d = try XCTUnwrap(Engine.budget(tier: tier, weather: weather, snow: snow))
                    XCTAssertLessThanOrEqual(d.costUnits, d.budgetUnits, "\(tier)/\(weather)/\(snow)")
                    XCTAssertNotEqual(d.verdict, "overBudget")
                    XCTAssertTrue([1_024, 2_048, 4_096].contains(d.shadowMapSize))
                }
            }
        }
    }

    func testHeavyRainDegradesOnFourGigabytes() throws {
        let old = try XCTUnwrap(Engine.budget(tier: .gb4, weather: .heavyRain, snow: false))
        XCTAssertEqual(old.particles, 900)
        XCTAssertFalse(old.wetRoadReflection)
        XCTAssertEqual(old.shadowMapSize, 1_024)
        XCTAssertEqual(old.verdict, "degraded")
        let top = try XCTUnwrap(Engine.budget(tier: .gb12Plus, weather: .heavyRain, snow: false))
        XCTAssertEqual(top.particles, 4_000)
        XCTAssertTrue(top.wetRoadReflection)
        XCTAssertEqual(top.shadowMapSize, 4_096)
        XCTAssertEqual(top.verdict, "full")
        let snow = try XCTUnwrap(Engine.budget(tier: .gb12Plus, weather: .heavyRain, snow: true))
        XCTAssertEqual(snow.demand, 2_400)
        XCTAssertFalse(snow.wetRoadReflection)
        let dry = try XCTUnwrap(Engine.budget(tier: .gb4, weather: .clear, snow: false))
        XCTAssertEqual(dry.particles, 0)
        XCTAssertEqual(dry.verdict, "full")
        // More memory never draws less rain.
        let caps = Map3DWeatherAtmosphereDeviceTier.allCases.compactMap {
            Engine.budget(tier: $0, weather: .heavyRain, snow: false)?.particles
        }
        XCTAssertEqual(caps, caps.sorted())
    }

    // MARK: Guard rejections

    func testInvalidConfigurationsAreRejected() throws {
        let noon = try XCTUnwrap(Engine.preset(.clear, .noon))
        let night = try XCTUnwrap(Engine.preset(.heavyRain, .night))
        func problems(_ p: Map3DWeatherAtmospherePreset, _ field: String, _ value: Int) throws -> [String] {
            Engine.validate(preset: try XCTUnwrap(Engine.tampered(p, field: field, value: value)))
        }
        XCTAssertEqual(try problems(noon, "fogStartMeters", 150), ["fogStartBelowMinimum"])
        XCTAssertEqual(try problems(night, "ambientIntensityPermille", 120), ["ambientBelowMinimum"])
        XCTAssertEqual(try problems(night, "fogEndMeters", 500), ["fogGapBelowMinimum"])
        XCTAssertEqual(try problems(noon, "colorTemperatureK", 7_200), ["colorTemperatureOutOfRange"])
        XCTAssertEqual(try problems(noon, "fogColorRGB", 0xFFFFFF), ["fogLumaOutOfBand"])
        XCTAssertNil(Engine.tampered(noon, field: "noSuchField", value: 0))
    }

    // MARK: 4. The sixteen cases

    func testSixteenCasesWordForWord() {
        XCTAssertEqual(Registry.cases.count, 16)
        XCTAssertEqual(Set(Registry.cases.map(\.id)).count, 16)
        for item in Registry.cases {
            XCTAssertEqual(Engine.format(item), item.expected, item.id)
        }
    }

    func testCasesMatchTheDecisionWordForWord() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("docs/decisions/1516.md"), encoding: .utf8)
        let marker = try XCTUnwrap(text.range(of: "<!-- cases -->\n```text\n"))
        let rest = text[marker.upperBound...]
        let end = try XCTUnwrap(rest.range(of: "\n```"))
        let lines = rest[..<end.lowerBound].split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, Registry.cases.map(\.expected))
        XCTAssertTrue(text.hasPrefix("### 1516. "))
    }

    func testScenariosStandForTheirCases() {
        XCTAssertEqual(Registry.scenarios.count, 12)
        let byID = Dictionary(uniqueKeysWithValues: Registry.cases.map { ($0.id, $0) })
        for scenario in Registry.scenarios {
            XCTAssertEqual(scenario.caseIDs.count, scenario.expectedVerdicts.count, scenario.id)
            for (id, verdict) in zip(scenario.caseIDs, scenario.expectedVerdicts) {
                guard let item = byID[id] else { return XCTFail("\(scenario.id) names \(id)") }
                XCTAssertEqual(Engine.verdict(of: Engine.format(item)), verdict, "\(scenario.id) \(id)")
            }
        }
    }

    func testEveryGameDefaultIsPending() {
        let pending = Registry.pendingKeys
        XCTAssertEqual(pending.count, Registry.provenance.filter { $0.kind == .gameDefault }.count)
        for weather in Weather.allCases {
            XCTAssertTrue(pending.contains("fog-distance-" + weather.rawValue))
            XCTAssertTrue(pending.contains("sun-intensity-" + weather.rawValue))
        }
        for tier in Map3DWeatherAtmosphereDeviceTier.allCases {
            XCTAssertTrue(pending.contains("particle-cap-" + tier.rawValue))
        }
        XCTAssertTrue(Registry.provenance.contains { $0.kind == .exactMath && $0.key == "rec709-luma" })
    }

    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(Registry.table)
        XCTAssertEqual(try JSONDecoder().decode(Map3DWeatherAtmosphereTable.self, from: data), Registry.table)
        let cases = try JSONEncoder().encode(Registry.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DWeatherAtmosphereVerificationCase].self, from: cases), Registry.cases)
    }

    func testTamperedTablesAreCaught() {
        var table = Registry.table
        table.presets[0].ambientIntensityPermille = 170
        XCTAssertTrue(Engine.validateRegistry(table).contains("preset:clear/dawn:ambientBelowMinimum"))

        table = Registry.table
        table.presets.removeLast()
        XCTAssertTrue(Engine.validateRegistry(table).contains("missingPreset:morningMist/night"))

        table = Registry.table
        table.weatherProfiles[4].maxFogOpacityPermille = 900
        XCTAssertTrue(Engine.validateRegistry(table).contains("maxFogOpacityAboveCeiling:heavyRain"))

        table = Registry.table
        table.seasonProfiles[3].fogDistancePermille = 900
        XCTAssertTrue(Engine.validateRegistry(table).contains("seasonFogInvalid:winter"))

        table = Registry.table
        table.deviceBudgets[0].particleCap = 5_000
        XCTAssertTrue(Engine.validateRegistry(table).contains("overBudget:gb4/heavyRain/rain"))

        table = Registry.table
        table.deviceBudgets[0].reflectionInHeavyRain = true
        XCTAssertTrue(Engine.validateRegistry(table).contains("reflectionOnLowestTier"))

        var cases = Registry.cases
        cases[0].expected += " "
        XCTAssertTrue(Engine.validateRegistry(cases: cases).contains("caseMismatch:C01"))
    }

    // MARK: Helpers

    /// Each value's largest step a minute: the steepest segment's slope,
    /// rounded up, plus two for the floor divisions.
    private func stepBounds(_ weather: Weather, _ season: Season) -> [String: Int] {
        let times = Engine.anchorTimes(season: season)
        let anchors = times.compactMap { Engine.sample(weather, season: season, minuteOfDay: $0.minuteOfDay) }
        var bounds: [String: Int] = [:]
        for index in anchors.indices {
            let next = (index + 1) % anchors.count
            let span = ((times[next].minuteOfDay - times[index].minuteOfDay) % 1_440 + 1_440) % 1_440
            for (key, a, b) in values(anchors[index], anchors[next]) {
                let slope = (abs(b - a) + span - 1) / span + 2
                bounds[key] = max(bounds[key] ?? 0, slope)
            }
        }
        return bounds
    }

    private func values(
        _ a: Map3DWeatherAtmosphereSample, _ b: Map3DWeatherAtmosphereSample
    ) -> [(String, Int, Int)] {
        [
            ("K", a.colorTemperatureK, b.colorTemperatureK),
            ("sun", a.sunIntensityPermille, b.sunIntensityPermille),
            ("amb", a.ambientIntensityPermille, b.ambientIntensityPermille),
            ("fs", a.fogStartMeters, b.fogStartMeters),
            ("fe", a.fogEndMeters, b.fogEndMeters),
            ("skyR", Engine.red(a.skyTintRGB), Engine.red(b.skyTintRGB)),
            ("skyG", Engine.green(a.skyTintRGB), Engine.green(b.skyTintRGB)),
            ("skyB", Engine.blue(a.skyTintRGB), Engine.blue(b.skyTintRGB)),
            ("fogR", Engine.red(a.fogColorRGB), Engine.red(b.fogColorRGB)),
            ("fogG", Engine.green(a.fogColorRGB), Engine.green(b.fogColorRGB)),
            ("fogB", Engine.blue(a.fogColorRGB), Engine.blue(b.fogColorRGB)),
        ]
    }
}
