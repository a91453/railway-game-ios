@testable import GamePresentation
import XCTest

final class Map3DQualityTests: XCTestCase {
    func testAutomaticIsTheSharpestUntilLowPowerOrHeat() {
        let sharp = Map3DQuality.Plan(framesPerSecond: 60, fewerPixels: false, lowersWhenOver: true)
        let saving = Map3DQuality.Plan(framesPerSecond: 30, fewerPixels: true, lowersWhenOver: true)
        XCTAssertEqual(Map3DQuality.automatic.plan(lowPower: false, heat: .nominal), sharp)
        XCTAssertEqual(Map3DQuality.automatic.plan(lowPower: false, heat: .fair), sharp)
        XCTAssertEqual(Map3DQuality.automatic.plan(lowPower: true, heat: .nominal), saving)
        XCTAssertEqual(Map3DQuality.automatic.plan(lowPower: false, heat: .serious), saving)
        XCTAssertEqual(Map3DQuality.automatic.plan(lowPower: false, heat: .critical), saving)
    }

    func testSavingAlwaysSaves() {
        for heat in [Map3DQuality.Heat.nominal, .critical] {
            XCTAssertEqual(Map3DQuality.saving.plan(lowPower: false, heat: heat),
                           Map3DQuality.Plan(framesPerSecond: 30, fewerPixels: true, lowersWhenOver: true))
        }
    }

    func testHighNeverLowersButWhenThePhoneIsAboutToSlowItselfDown() {
        for heat in [Map3DQuality.Heat.nominal, .fair, .serious] {
            for lowPower in [false, true] {
                XCTAssertEqual(Map3DQuality.high.plan(lowPower: lowPower, heat: heat),
                               Map3DQuality.Plan(framesPerSecond: 60, fewerPixels: false, lowersWhenOver: lowPower))
            }
        }
        XCTAssertTrue(Map3DQuality.high.plan(lowPower: false, heat: .critical).fewerPixels)
    }

    // Decision 1062: in Low Power Mode High Quality steps down under load
    // as far as fewer pixels, and without it never for the load.
    func testHighStepsDownUnderLoadOnlyInLowPowerMode() {
        let heavy = Map3DLoadGovernor.Sample(framesPerSecond: 33, aim: 60, cpuMilliseconds: 8.4, gpuMilliseconds: 39.9, drawingStreets: true)
        for lowPower in [false, true] {
            let plan = Map3DQuality.high.plan(lowPower: lowPower, heat: .nominal)
            var governor = Map3DLoadGovernor()
            governor.deepest = Map3DLoadGovernor.deepest(lowersWhenOver: plan.lowersWhenOver)
            governor.stepsDownForLoad = plan.lowersWhenOver
            for _ in 0..<60 { governor.record(heavy) }
            XCTAssertEqual(governor.level.drawing, lowPower ? .fewerPixels : .full)
            XCTAssertEqual(governor.level.tier, lowPower ? .lower : .higher)
        }
    }

    // Decision 1062: the debug numbers say both budgets, what moves and
    // the still scene, so the frame's triangles are read against their sum.
    func testTheDebugLineSaysBothBudgets() {
        let level = Map3DLoadLevel(tier: .higher, streets: .full)
        XCTAssertEqual(level.debugLine(lowPower: false), "higher full · moving 1000000 + scene 2400000")
        XCTAssertEqual(level.debugLine(lowPower: true), "higher full · moving 1000000 + scene 2400000 · low power")
        XCTAssertEqual(level.summary, "higher full · moving 1000000 + scene 2400000 triangles")
    }

    func testTheChoiceIsKeptByName() {
        XCTAssertEqual(Map3DQuality.allCases.map(\.rawValue), ["automatic", "saving", "high", "off"])
        XCTAssertEqual(Map3DQuality.key, "map3D.quality")
    }

    // Decision 365.
    func testOldGPUsStartWithTheFlatMapOnly() {
        XCTAssertEqual(Map3DQuality.startingChoice(gpuFamily: 0), .off)
        XCTAssertEqual(Map3DQuality.startingChoice(gpuFamily: 5), .off)
        XCTAssertEqual(Map3DQuality.startingChoice(gpuFamily: 6), .off)
        XCTAssertEqual(Map3DQuality.startingChoice(gpuFamily: 7), .automatic)
        XCTAssertEqual(Map3DQuality.startingChoice(gpuFamily: 9), .automatic)
        XCTAssertEqual((10...11).map(Map3DQuality.startingChoice(gpuFamily:)), [.automatic, .automatic])
    }

    func testOffPutsAway3DAndDrawsTheLightestLookIfOpened() {
        XCTAssertFalse(Map3DQuality.off.shows3D)
        for quality in [Map3DQuality.automatic, .saving, .high] {
            XCTAssertTrue(quality.shows3D)
            XCTAssertEqual(quality.drawn, quality)
        }
        XCTAssertEqual(Map3DQuality.off.drawn, .saving)
        XCTAssertNil(Map3DSunShadow.plan(.off, lowPower: false, heat: .nominal, overBudget: false))
    }

    func testOnlySavingDrawsOneSampleAPixel() {
        XCTAssertEqual(Map3DQuality.allCases.map(\.samplesPerPixel), [4, 1, 4, 1])
    }

    /// Map3D phone performance, step 4: Automatic keeps four samples on
    /// the highest tier and takes two below it; High Quality and Battery
    /// Saver as they were whatever the device.
    /// A GPU without two samples (the iOS Simulator's) draws with four, so
    /// the 3D map still opens; without four either, with one.
    func testAGPUWithoutTheSamplesAskedTakesFourOrOne() {
        XCTAssertEqual(Map3DQuality.supportedSamples(2) { [1, 2, 4].contains($0) }, 2)
        XCTAssertEqual(Map3DQuality.supportedSamples(2) { [1, 4].contains($0) }, 4)
        XCTAssertEqual(Map3DQuality.supportedSamples(4) { [1].contains($0) }, 1)
        XCTAssertEqual(Map3DQuality.supportedSamples(1) { [1, 4].contains($0) }, 1)
    }

    func testAutomaticTakesTwoSamplesBelowTheHighestTier() {
        let tiers: [Map3DDeviceTier?] = [nil, .lower, .standard, .higher]
        XCTAssertEqual(tiers.map { Map3DQuality.automatic.samplesPerPixel(device: $0) }, [2, 2, 2, 4])
        for quality in [Map3DQuality.saving, .high, .off] {
            XCTAssertEqual(tiers.map { quality.samplesPerPixel(device: $0) }, Array(repeating: quality.samplesPerPixel, count: 4), "\(quality)")
        }
    }

    func testAKeptChoiceReadsBackAsItWas() {
        for quality in Map3DQuality.allCases {
            XCTAssertEqual(Map3DQuality(rawValue: quality.rawValue), quality)
        }
    }
}
