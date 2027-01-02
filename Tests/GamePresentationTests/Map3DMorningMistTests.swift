import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2585 (H10): Hong Kong March–April spring morning mist rule engine
/// (`Map3DMorningMist`) and its seamless bridge to decision 1516
/// (`Map3DWeatherAtmosphereEngine`).
final class Map3DMorningMistTests: XCTestCase {
    // MARK: - Cross-platform fixed-seed golden table (shared 1:1 with Android Map3DMorningMistEngineTest)

    private struct MistDayGolden {
        let seed: UInt64
        let year: Int64
        let month: Int
        let expectedDays: [Int]
    }

    private static let fixedSeedGoldens: [MistDayGolden] = [
        MistDayGolden(seed: 0x0, year: 0, month: 3, expectedDays: [3, 12, 14, 20, 22, 28]),
        MistDayGolden(seed: 0x0, year: 0, month: 4, expectedDays: [10, 14, 21, 23, 26, 30]),
        MistDayGolden(seed: 0x0, year: 1, month: 3, expectedDays: [2, 4, 8, 18, 23, 27]),
        MistDayGolden(seed: 0x0, year: 1, month: 4, expectedDays: [6, 10, 18, 19, 21, 30]),
        MistDayGolden(seed: 0x0, year: 5, month: 3, expectedDays: [1, 2, 3, 9, 15, 24]),
        MistDayGolden(seed: 0x0, year: 5, month: 4, expectedDays: [4, 7, 12, 17, 22, 30]),
        MistDayGolden(seed: 0x2a, year: 0, month: 3, expectedDays: [5, 12, 14, 20, 24, 27]),
        MistDayGolden(seed: 0x2a, year: 0, month: 4, expectedDays: [2, 5, 6, 9, 10, 14]),
        MistDayGolden(seed: 0x2a, year: 1, month: 3, expectedDays: [3, 8, 10, 11, 13, 19]),
        MistDayGolden(seed: 0x2a, year: 1, month: 4, expectedDays: [6, 12, 17, 23, 26, 29]),
        MistDayGolden(seed: 0x13525cd, year: 0, month: 3, expectedDays: [4, 6, 10, 22, 27, 28]),
        MistDayGolden(seed: 0x13525cd, year: 0, month: 4, expectedDays: [10, 14, 17, 21, 24, 30]),
        MistDayGolden(seed: 0xcafebabe12345678, year: 0, month: 3, expectedDays: [9, 10, 13, 17, 28, 30]),
        MistDayGolden(seed: 0xcafebabe12345678, year: 0, month: 4, expectedDays: [2, 6, 10, 13, 17, 29]),
    ]

    private static let fixedWeightGoldens: [(minute: Int, permille: Int)] = [
        (0, 0), (299, 0), (300, 0), (301, 3), (305, 74), (310, 259), (315, 500),
        (320, 741), (325, 926), (329, 997), (330, 1_000), (360, 1_000), (450, 1_000),
        (510, 1_000), (511, 997), (515, 926), (520, 741), (525, 500), (530, 259),
        (535, 74), (539, 3), (540, 0), (541, 0), (720, 0), (1_380, 0),
    ]

    // MARK: - Calendar & exact 6-day monthly hash

    func testMarchAndAprilHaveExactlySixMistDaysAcrossYearsAndSeeds() {
        let seeds: [UInt64] = [0, 1, 42, 20_260_301, 0xCAFE_BABE_1234_5678, UInt64.max]
        for seed in seeds {
            for year in Int64(0) ..< Int64(12) {
                for month in [3, 4] {
                    let days = Map3DMorningMist.mistDays(year: year, month: month, seed: seed)
                    let maxDay = month == 3 ? 31 : 30
                    XCTAssertEqual(days.count, 6, "seed=\(seed) year=\(year) month=\(month)")
                    XCTAssertEqual(Set(days).count, 6, "must be 6 distinct days")
                    XCTAssertEqual(days, days.sorted(), "must be sorted ascending")
                    XCTAssertTrue(days.allSatisfy { (1...maxDay).contains($0) })

                    // Counting isMistDay over every day in the month equals exactly 6.
                    let count = (1...maxDay).filter {
                        Map3DMorningMist.isMistDay(year: year, month: month, day: $0, seed: seed)
                    }.count
                    XCTAssertEqual(count, 6, "isMistDay count mismatch for year=\(year) month=\(month)")
                }
            }
        }
    }

    func testNonMarchAndAprilMonthsHaveZeroMistDays() {
        let nonMistMonths = [0, 1, 2, 5, 6, 7, 8, 9, 10, 11, 12, 13]
        for month in nonMistMonths {
            XCTAssertEqual(Map3DMorningMist.mistDays(year: 0, month: month, seed: 42), [], "month=\(month)")
            for day in 1...31 {
                XCTAssertFalse(Map3DMorningMist.isMistDay(year: 0, month: month, day: day, seed: 42))
                let state = Map3DMorningMist.evaluate(
                    region: .hongKong,
                    year: 0,
                    month: month,
                    day: day,
                    minuteOfDay: 390,
                    sky: .clear,
                    mode: .viewing,
                    seed: 42
                )
                XCTAssertFalse(state.isMistDay)
                XCTAssertFalse(state.isActive)
                XCTAssertEqual(state.intensityPermille, 0)
                XCTAssertEqual(state.intensity, 0.0)
            }
        }
        // Out-of-range days inside March/April are also rejected.
        XCTAssertFalse(Map3DMorningMist.isMistDay(year: 0, month: 3, day: 0, seed: 0))
        XCTAssertFalse(Map3DMorningMist.isMistDay(year: 0, month: 3, day: 32, seed: 0))
        XCTAssertFalse(Map3DMorningMist.isMistDay(year: 0, month: 4, day: 31, seed: 0))
    }

    func testFixedSeedGoldensMatchCrossPlatformVectors() {
        for item in Self.fixedSeedGoldens {
            let actual = Map3DMorningMist.mistDays(year: item.year, month: item.month, seed: item.seed)
            XCTAssertEqual(actual, item.expectedDays, "seed=\(item.seed) year=\(item.year) month=\(item.month)")
        }
        for pair in Self.fixedWeightGoldens {
            XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: pair.minute), pair.permille, "minute=\(pair.minute)")
        }
    }

    // MARK: - Region gate

    func testOnlyHongKongSupportsMorningMist() {
        let nonHKRegions: [RegionID] = [.taiwan, .fukuoka, .jpKansai, .rovaniemi, .jpNagoya, .jpTokyo, .jpSanyo, .jpHokuriku]
        XCTAssertTrue(Map3DMorningMist.supports(region: .hongKong))
        // Seed 0, year 0, March day 3 is a verified Hong Kong mist day.
        let hkState = Map3DMorningMist.evaluate(
            region: .hongKong,
            year: 0,
            month: 3,
            day: 3,
            minuteOfDay: 420,
            sky: .clear,
            mode: .viewing,
            seed: 0
        )
        XCTAssertTrue(hkState.isMistDay)
        XCTAssertTrue(hkState.isActive)
        XCTAssertEqual(hkState.intensityPermille, 1_000)
        XCTAssertEqual(hkState.intensity, 1.0)

        for region in nonHKRegions {
            XCTAssertFalse(Map3DMorningMist.supports(region: region), "\(region)")
            for month in [3, 4] {
                let mistDays = Map3DMorningMist.mistDays(year: 0, month: month, seed: 0)
                for day in mistDays {
                    let state = Map3DMorningMist.evaluate(
                        region: region,
                        year: 0,
                        month: month,
                        day: day,
                        minuteOfDay: 420,
                        sky: .clear,
                        mode: .viewing,
                        seed: 0
                    )
                    XCTAssertEqual(state, .none, "\(region) month=\(month) day=\(day)")
                    XCTAssertEqual(state.intensity, 0.0)
                }
            }
        }
    }

    // MARK: - Weather & time-of-day gates

    func testRainThunderstormTyphoonAndNightProduceZeroMist() {
        // Year 0, March 3 (seed 0) is a Hong Kong mist day.
        for wetSky in [WorldSky.rain, .thunderstorm, .typhoon] {
            let state = Map3DMorningMist.evaluate(
                region: .hongKong,
                year: 0,
                month: 3,
                day: 3,
                minuteOfDay: 390,
                sky: wetSky,
                mode: .viewing,
                seed: 0
            )
            XCTAssertTrue(state.isMistDay)
            XCTAssertFalse(state.isActive, "\(wetSky)")
            XCTAssertFalse(state.suppressedByMode)
            XCTAssertEqual(state.intensityPermille, 0)
            XCTAssertEqual(state.intensity, 0.0)
        }

        // Night, pre-05:00, and 09:00+ produce 0 mist even on a clear HK mist day.
        for minute in [0, 60, 180, 299, 300, 540, 541, 720, 1_080, 1_350, 1_439] {
            let state = Map3DMorningMist.evaluate(
                region: .hongKong,
                year: 0,
                month: 3,
                day: 3,
                minuteOfDay: minute,
                sky: .clear,
                mode: .viewing,
                seed: 0
            )
            XCTAssertTrue(state.isMistDay)
            XCTAssertFalse(state.isActive, "minute=\(minute)")
            XCTAssertEqual(state.intensityPermille, 0, "minute=\(minute)")
        }
    }

    // MARK: - Operational clarity red line

    func testBuildAndRouteEditingModesForceZeroWhileViewingFollowPhotoAllowMist() {
        for mode in [Map3DMorningMistViewMode.viewing, .followTrain, .photo] {
            XCTAssertTrue(mode.allowsMist, "\(mode)")
            let state = Map3DMorningMist.evaluate(
                region: .hongKong,
                year: 0,
                month: 3,
                day: 3,
                minuteOfDay: 390,
                sky: .clear,
                mode: mode,
                seed: 0
            )
            XCTAssertTrue(state.isActive, "\(mode)")
            XCTAssertFalse(state.suppressedByMode, "\(mode)")
            XCTAssertEqual(state.intensityPermille, 1_000, "\(mode)")
            XCTAssertEqual(state.intensity, 1.0, "\(mode)")
        }

        for blockedMode in [Map3DMorningMistViewMode.trackBuilding, .routeEditing] {
            XCTAssertFalse(blockedMode.allowsMist, "\(blockedMode)")
            let state = Map3DMorningMist.evaluate(
                region: .hongKong,
                year: 0,
                month: 3,
                day: 3,
                minuteOfDay: 390,
                sky: .clear,
                mode: blockedMode,
                seed: 0
            )
            XCTAssertTrue(state.isMistDay)
            XCTAssertFalse(state.isActive, "\(blockedMode)")
            XCTAssertTrue(state.suppressedByMode, "\(blockedMode)")
            XCTAssertEqual(state.intensityPermille, 0, "\(blockedMode)")
            XCTAssertEqual(state.intensity, 0.0, "\(blockedMode)")
        }

        // ConstructionTool mapper prioritizes route-editing and building suppression.
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .network, isPhotoMode: true), .trackBuilding)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .building, isFollowingTrain: true), .trackBuilding)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .bus), .trackBuilding)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .train), .trackBuilding)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .select, isEditingRoute: true, isPhotoMode: true), .routeEditing)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .select, isPhotoMode: true), .photo)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .select, isFollowingTrain: true), .followTrain)
        XCTAssertEqual(Map3DMorningMistViewMode(tool: .select), .viewing)
    }

    // MARK: - Smooth 05:00–09:00 transition

    func testSmoothRampUpPlateauAndFadeOutTransition() {
        // 05:00..05:30 strictly non-decreasing from 0 to 1_000, symmetric around 05:15 = 500.
        var prev = 0
        for minute in 300...330 {
            let weight = Map3DMorningMist.timeWeightPermille(minuteOfDay: minute)
            XCTAssertGreaterThanOrEqual(weight, prev, "ramp-up must be monotone at minute \(minute)")
            prev = weight
        }
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 300), 0)
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 315), 500)
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 330), 1_000)

        // 05:30..08:30 steady full plateau.
        for minute in 330...510 {
            XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: minute), 1_000, "plateau at minute \(minute)")
        }

        // 08:30..09:00 exact mirror fade-out from 1_000 to 0.
        prev = 1_000
        for offset in 0...30 {
            let fadeWeight = Map3DMorningMist.timeWeightPermille(minuteOfDay: 510 + offset)
            let mirrorRamp = Map3DMorningMist.timeWeightPermille(minuteOfDay: 330 - offset)
            XCTAssertLessThanOrEqual(fadeWeight, prev, "fade-out must be monotone at offset \(offset)")
            XCTAssertEqual(fadeWeight, mirrorRamp, "fade-out must mirror ramp-up at offset \(offset)")
            prev = fadeWeight
        }
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 525), 500)
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 540), 0)

        // Wrapping across day boundaries works identically.
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: 1_440 + 315), 500)
        XCTAssertEqual(Map3DMorningMist.timeWeightPermille(minuteOfDay: -1_440 + 525), 500)

        // Continuous Double smoothWeight matches integer permille within 0.0006 and handles non-finite safely.
        for minute in 0..<1_440 {
            let continuous = Map3DMorningMist.smoothWeight(minuteOfDay: Double(minute))
            let integer = Double(Map3DMorningMist.timeWeightPermille(minuteOfDay: minute)) / 1_000.0
            XCTAssertEqual(continuous, integer, accuracy: 0.0006, "minute=\(minute)")
        }
        XCTAssertEqual(Map3DMorningMist.smoothWeight(minuteOfDay: 300.5), 0.0008148, accuracy: 0.0001)
        XCTAssertEqual(Map3DMorningMist.smoothWeight(minuteOfDay: .nan), 0.0)
        XCTAssertEqual(Map3DMorningMist.smoothWeight(minuteOfDay: .infinity), 0.0)
    }

    // MARK: - Decision 1516 atmosphere bridge

    func testAtmosphereBridgeBlendsCleanlyAndHoldsAllDecision1516Guards() throws {
        // Every minute of the day on a clear HK mist day produces a valid decision 1516 sample.
        for minute in 0..<1_440 {
            let (state, maybeSample) = Map3DMorningMist.evaluateAtmosphere(
                region: .hongKong,
                year: 0,
                month: 3,
                day: 3,
                minuteOfDay: minute,
                sky: .clear,
                mode: .viewing,
                seed: 0
            )
            let sample = try XCTUnwrap(maybeSample, "minute=\(minute)")
            XCTAssertEqual(Map3DWeatherAtmosphereEngine.validate(sample: sample), [], "minute=\(minute)")
            if state.intensityPermille == 0 {
                XCTAssertEqual(sample.weather, .clear, "minute=\(minute)")
                XCTAssertEqual(
                    sample,
                    Map3DWeatherAtmosphereEngine.sample(.clear, season: .spring, minuteOfDay: minute),
                    "minute=\(minute)"
                )
            } else if state.intensityPermille == 1_000 {
                XCTAssertEqual(sample.weather, .morningMist, "minute=\(minute)")
                XCTAssertEqual(
                    sample,
                    Map3DWeatherAtmosphereEngine.sample(.morningMist, season: .spring, minuteOfDay: minute),
                    "minute=\(minute)"
                )
            } else {
                XCTAssertEqual(sample.weather, .morningMist, "minute=\(minute)")
                let clear = try XCTUnwrap(Map3DWeatherAtmosphereEngine.sample(.clear, season: .spring, minuteOfDay: minute))
                let mist = try XCTUnwrap(Map3DWeatherAtmosphereEngine.sample(.morningMist, season: .spring, minuteOfDay: minute))
                XCTAssertTrue(
                    (min(clear.fogStartMeters, mist.fogStartMeters)...max(clear.fogStartMeters, mist.fogStartMeters))
                        .contains(sample.fogStartMeters),
                    "blended fogStart out of bounds at minute=\(minute)"
                )
                XCTAssertTrue(
                    (min(clear.maxFogOpacityPermille, mist.maxFogOpacityPermille)...max(clear.maxFogOpacityPermille, mist.maxFogOpacityPermille))
                        .contains(sample.maxFogOpacityPermille),
                    "blended maxFogOpacity out of bounds at minute=\(minute)"
                )
            }
        }

        // Track-building mode falls back cleanly to exact `.clear` sample (zero mist haze).
        let (buildState, buildSample) = Map3DMorningMist.evaluateAtmosphere(
            region: .hongKong,
            year: 0,
            month: 3,
            day: 3,
            minuteOfDay: 390,
            sky: .clear,
            mode: .trackBuilding,
            seed: 0
        )
        XCTAssertTrue(buildState.suppressedByMode)
        XCTAssertEqual(buildState.intensityPermille, 0)
        XCTAssertEqual(buildSample, Map3DWeatherAtmosphereEngine.sample(.clear, season: .spring, minuteOfDay: 390))

        // Rainy sky maps to `.lightRain` baseline with zero mist.
        let (rainState, rainSample) = Map3DMorningMist.evaluateAtmosphere(
            region: .hongKong,
            year: 0,
            month: 3,
            day: 3,
            minuteOfDay: 390,
            sky: .rain,
            mode: .viewing,
            seed: 0
        )
        XCTAssertFalse(rainState.isActive)
        XCTAssertEqual(rainSample, Map3DWeatherAtmosphereEngine.sample(.lightRain, season: .spring, minuteOfDay: 390))
    }

    // MARK: - GameTime, GameWorld & Codable conveniences

    func testGameTimeAndGameWorldConveniences() throws {
        // Game day of Year 0, March 3 at 06:30 (minute 390).
        let day = GameCalendar.day(year: 0, month: 3, day: 3)
        let gameTime = GameTime(seconds: day * GameTime.secondsPerDay + 390 * GameTime.secondsPerMinute)
        XCTAssertTrue(Map3DMorningMist.isMistDay(gameDay: day, seed: 0))

        let state = Map3DMorningMist.evaluate(
            region: .hongKong,
            gameTime: gameTime,
            sky: .clear,
            mode: .followTrain,
            seed: 0
        )
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.intensityPermille, 1_000)

        // World anchored in Hong Kong vs Taiwan.
        let hkAnchor = try XCTUnwrap(GeoAnchor(latitude: 223_000_000, longitude: 1_141_700_000))
        let twAnchor = try XCTUnwrap(GeoAnchor(latitude: 250_470_000, longitude: 1_215_170_000))
        let clock = GameClock(now: gameTime, speed: .x1)
        var hkWorld = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: clock)
        hkWorld.setGeoAnchor(hkAnchor)
        var twWorld = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: clock)
        twWorld.setGeoAnchor(twAnchor)

        XCTAssertEqual(Map3DMorningMist.region(for: hkWorld), .hongKong)
        XCTAssertEqual(Map3DMorningMist.region(for: twWorld), .taiwan)
        XCTAssertEqual(Map3DMorningMist.evaluate(world: hkWorld, mode: .photo, seedOverride: 0).intensityPermille, 1_000)
        XCTAssertEqual(Map3DMorningMist.evaluate(world: hkWorld, mode: .routeEditing, seedOverride: 0).intensityPermille, 0)
        XCTAssertEqual(Map3DMorningMist.evaluate(world: twWorld, mode: .photo, seedOverride: 0), .none)
    }

    func testCodableRoundTrip() throws {
        let state = Map3DMorningMistState(isMistDay: true, suppressedByMode: false, intensityPermille: 741)
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(Map3DMorningMistState.self, from: data), state)
        for mode in Map3DMorningMistViewMode.allCases {
            let encoded = try JSONEncoder().encode(mode)
            XCTAssertEqual(try JSONDecoder().decode(Map3DMorningMistViewMode.self, from: encoded), mode)
        }
    }
}
