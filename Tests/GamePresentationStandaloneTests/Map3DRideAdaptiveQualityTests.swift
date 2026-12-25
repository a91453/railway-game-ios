import GameCore
import XCTest
@testable import GamePresentation

/// Decision 2001: the four looks of the views that follow something, and
/// the light of the picture that only changes with the train at a station.
final class Map3DRideAdaptiveQualityTests: XCTestCase {
    private typealias Ride = Map3DRideAdaptiveQuality
    private typealias Sample = Map3DLoadGovernor.Sample

    private let day: Double = 24 * 60 * 60
    private let began: Double = 1_800_000_000

    /// 60 asked for, 40 drawn, the GPU at 25 ms.
    private let behind = Sample(framesPerSecond: 40, aim: 60, gpuMilliseconds: 25, drawingStreets: true)
    /// 60 asked for, 20 drawn, the GPU at 50 ms.
    private let farBehind = Sample(framesPerSecond: 20, aim: 60, gpuMilliseconds: 50, drawingStreets: true)
    private let smooth = Sample(framesPerSecond: 60, aim: 60, gpuMilliseconds: 6, drawingStreets: true)

    private func ride(base: Map3DRideTier = .standard, stored: String? = nil, at time: Double? = nil) -> Ride {
        var ride = Ride(base: base, stored: stored, system: "27.2")
        ride.move(.moving, at: time ?? began)
        return ride
    }

    /// Takes `sample` until the tier changes; how many half seconds it took.
    private func windowsUntilStep(_ ride: inout Ride, _ sample: Sample?, heat: Map3DQuality.Heat = .nominal, lowPower: Bool = false,
                                  most: Int = 500) -> Int? {
        for window in 1...most where ride.record(sample, heat: heat, lowPower: lowPower, at: began) { return window }
        return nil
    }

    // MARK: - Where it starts

    func testAPhoneStartsOnStandardAndStrongerDevicesHigher() {
        XCTAssertEqual(Map3DRideTier.base(device: nil, isPad: false), .standard)
        XCTAssertEqual(Map3DRideTier.base(device: .lower, isPad: false), .standard)
        XCTAssertEqual(Map3DRideTier.base(device: .standard, isPad: false), .standard)
        XCTAssertEqual(Map3DRideTier.base(device: .higher, isPad: false), .high)
        XCTAssertEqual(Map3DRideTier.base(device: .lower, isPad: true), .standard)
        XCTAssertEqual(Map3DRideTier.base(device: .standard, isPad: true), .high)
        XCTAssertEqual(Map3DRideTier.base(device: .higher, isPad: true), .ultra)
    }

    func testAColdStartIsOnTheBaseAndOnlyWhileFollowing() {
        var ride = Ride(base: .standard)
        XCTAssertNil(ride.tier, "the map's own look while nothing is followed")
        XCTAssertNil(ride.stored(system: "27.2"))
        XCTAssertTrue(ride.move(.moving, at: began))
        XCTAssertFalse(ride.move(.moving, at: began), "nothing new")
        XCTAssertEqual(ride.tier, .standard)
        ride.move(.stoppedAtStation, at: began)
        XCTAssertEqual(ride.tier, .standard)
        ride.move(.free, at: began)
        XCTAssertNil(ride.tier)
    }

    // MARK: - What a tier draws

    func testEachTierDrawsNoMoreThanTheOneAboveAndNoneMoreThanAutomatic() throws {
        let full = try XCTUnwrap(Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: false, finest: true))
        for (lower, upper) in zip(Map3DRideTier.allCases, Map3DRideTier.allCases.dropFirst()) {
            XCTAssertLessThanOrEqual(lower.mostScale, upper.mostScale)
            XCTAssertLessThan(lower.vegetationReach, upper.vegetationReach)
            XCTAssertLessThanOrEqual(try XCTUnwrap(lower.sunPlan(full)).size, try XCTUnwrap(upper.sunPlan(full)).size)
        }
        XCTAssertEqual(Map3DRideTier.ultra.sunPlan(full), full)
        XCTAssertEqual(Map3DRideTier.ultra.vegetationReach, 1)
        XCTAssertEqual(Map3DRideTier.high.sunPlan(full), full)
        XCTAssertEqual(Map3DRideTier.standard.sunPlan(full), Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: false))
        XCTAssertEqual(Map3DRideTier.light.sunPlan(full), Map3DSunShadow.plan(.automatic, lowPower: false, heat: .nominal, overBudget: true))
        for tier in Map3DRideTier.allCases { XCTAssertNil(tier.sunPlan(nil), "a tier never adds shadows") }
    }

    func testOnlyLightDrawsFewerPixelsAndTheHeatStillDecides() {
        func scale(_ tier: Map3DRideTier?, heat: Map3DQuality.Heat = .nominal, native: Double = 3) -> Double {
            Map3DThermalPacer.effectiveContentScale(nativeScale: native, thermalState: heat, powerSaver: false, ride: tier)
        }
        for tier in [nil, .ultra, .high, .standard] as [Map3DRideTier?] { XCTAssertEqual(scale(tier), 2) }
        XCTAssertEqual(scale(.light), 1.5)
        for tier in Map3DRideTier.allCases { XCTAssertEqual(scale(tier, heat: .serious), 1.5) }
        XCTAssertEqual(scale(.light, native: 1), 1, "never more than the screen has")
    }

    func testTheTreesTurnSimpleNearerAndNothingElseChanges() throws {
        let pack = Map3DModelPack.standard, table = Map3DPropLOD.Table(pack: pack)
        let tree = try XCTUnwrap(pack.index(of: Map3DNatureTrees.Unit.broadleaf.modelName))
        let farTree = try XCTUnwrap(pack.index(of: Map3DNatureTrees.Unit.broadleafFar.modelName))
        for tier in Map3DRideTier.allCases {
            let swap = Map3DNatureTrees.treeFarDistance * tier.vegetationReach
            XCTAssertEqual(table.drawn(model: tree, chunkDistance: swap - 1, tier: tier), tree, "\(tier)")
            XCTAssertEqual(table.drawn(model: tree, chunkDistance: swap + 1, tier: tier), farTree, "\(tier)")
        }
        for model in pack.models.indices {
            for distance in stride(from: Float(0), through: 1_200, by: 60) {
                let own = table.drawn(model: model, chunkDistance: distance)
                XCTAssertEqual(table.drawn(model: model, chunkDistance: distance, tier: nil), own)
                let ridden = table.drawn(model: model, chunkDistance: distance, tier: .light)
                XCTAssertEqual(ridden == nil, own == nil, "\(pack.models[model].name) at \(distance): nothing is left out sooner")
                if Map3DFoliage.models[model] == nil { XCTAssertEqual(ridden, own, "\(pack.models[model].name) at \(distance)") }
            }
        }
    }

    // MARK: - Stepping down

    func testFramesBehindForTenSecondsStepDownOnce() {
        var ride = ride(base: .ultra)
        XCTAssertEqual(windowsUntilStep(&ride, behind), Ride.heavyWindows)
        XCTAssertEqual(ride.tier, .high)
        XCTAssertEqual(ride.steppedDownAt, began)
        XCTAssertEqual(windowsUntilStep(&ride, behind), Ride.heavyWindows, "counted anew for the next")
        XCTAssertEqual(ride.tier, .standard)
    }

    func testOneSmoothHalfSecondBeginsTheCountAgain() {
        var ride = ride()
        for _ in 1..<Ride.heavyWindows { XCTAssertFalse(ride.record(behind, heat: .nominal, lowPower: false, at: began)) }
        XCTAssertFalse(ride.record(smooth, heat: .nominal, lowPower: false, at: began))
        XCTAssertEqual(windowsUntilStep(&ride, behind), Ride.heavyWindows)
    }

    func testFramesFarBehindDropStraightToLight() {
        for base in [Map3DRideTier.ultra, .high, .standard] {
            var ride = ride(base: base)
            XCTAssertEqual(windowsUntilStep(&ride, farBehind), Ride.severeWindows)
            XCTAssertEqual(ride.tier, .light)
            XCTAssertNil(windowsUntilStep(&ride, farBehind), "nothing below")
        }
    }

    func testAHotPhoneStepsDownAndACriticalOneDropsToLight() {
        var hot = ride(base: .high)
        XCTAssertNil(windowsUntilStep(&hot, nil, heat: .fair))
        XCTAssertEqual(windowsUntilStep(&hot, nil, heat: .serious), Ride.heavyWindows, "the frames held back, the heat still counts")
        XCTAssertEqual(hot.tier, .standard)
        var critical = ride(base: .ultra)
        XCTAssertEqual(windowsUntilStep(&critical, nil, heat: .critical), Ride.severeWindows)
        XCTAssertEqual(critical.tier, .light)
    }

    /// At ×600 the game's own work holds the frames up, not the GPU.
    func testFramesHeldUpByTheGameItselfDoNotCount() {
        var ride = ride()
        let simulation = Sample(framesPerSecond: 15, aim: 60, cpuMilliseconds: 60, gpuMilliseconds: 6, drawingStreets: true)
        XCTAssertNil(windowsUntilStep(&ride, simulation))
        let unknown = Sample(framesPerSecond: 15, aim: 60, gpuMilliseconds: 0, drawingStreets: true)
        XCTAssertNil(windowsUntilStep(&ride, unknown))
        XCTAssertNil(windowsUntilStep(&ride, smooth))
        XCTAssertNil(windowsUntilStep(&ride, nil))
    }

    func testNothingIsLearnedInLowPowerModeOrOffTheTrain() {
        var ride = ride()
        XCTAssertNil(windowsUntilStep(&ride, farBehind, heat: .critical, lowPower: true))
        ride.move(.free, at: began)
        XCTAssertNil(windowsUntilStep(&ride, farBehind, heat: .critical))
        XCTAssertEqual(ride.kept, .standard)
    }

    // MARK: - The player's own choice

    func testAChosenLookIsNeverAdapted() {
        for quality in [Map3DQuality.high, .saving, .off] {
            var ride = Ride(base: .high, quality: quality, stored: "2|0|\(began)|27.2", system: "27.2")
            ride.move(.moving, at: began)
            XCTAssertNil(ride.tier)
            XCTAssertNil(windowsUntilStep(&ride, farBehind, heat: .critical))
            XCTAssertNil(ride.stored(system: "27.2"))
        }
    }

    func testChoosingALookForgetsTheStepDownAndShowsAtOnce() throws {
        var ride = ride()
        _ = ride.settle(lighting(.automatic), heat: .nominal)
        XCTAssertNotNil(windowsUntilStep(&ride, farBehind))
        _ = ride.settle(lighting(.automatic), heat: .nominal)
        XCTAssertNotNil(ride.pendingLighting)

        ride.choose(.saving)
        XCTAssertNil(ride.tier)
        XCTAssertNil(ride.settle(lighting(.saving), heat: .nominal).sun, "on the way, but the player asked for it")
        XCTAssertNil(ride.pendingLighting)
        ride.choose(.automatic)
        XCTAssertEqual(ride.tier, .standard, "handed back to the game: from the base again")
        XCTAssertNil(ride.stored(system: "27.2"))
    }

    // MARK: - What waits for a station

    private func lighting(_ quality: Map3DQuality, heat: Map3DQuality.Heat = .nominal, overBudget: Bool = false) -> Ride.Lighting {
        Ride.Lighting(sun: Map3DSunShadow.plan(quality, lowPower: false, heat: heat, overBudget: overBudget),
                      drawsGlows: Map3DGlow.draws(quality: quality, lowPower: false, heat: heat, tier: .standard, overBudget: overBudget),
                      trainMaterials: Map3DReflection.trainStrength(quality, heat: heat))
    }

    func testAStepDownOnTheWayChangesThePixelsAtOnceAndTheShadowsAtTheStation() {
        var ride = ride()
        let full = lighting(.automatic)
        XCTAssertEqual(ride.settle(full, heat: .nominal), full)
        XCTAssertNotNil(windowsUntilStep(&ride, farBehind))
        XCTAssertEqual(ride.tier?.mostScale, 1.5, "at once")

        for _ in 0..<100 { XCTAssertEqual(ride.settle(full, heat: .nominal), full, "still on the way") }
        XCTAssertEqual(ride.pendingLighting?.sun?.size, Map3DSunShadow.loweredSize)

        XCTAssertTrue(ride.move(.stoppedAtStation, at: began))
        let stopped = ride.settle(full, heat: .nominal)
        XCTAssertEqual(stopped.sun?.size, Map3DSunShadow.loweredSize)
        XCTAssertEqual(stopped.sun?.taps, Map3DSunShadow.loweredTaps)
        XCTAssertNil(ride.pendingLighting)
        ride.move(.moving, at: began)
        XCTAssertEqual(ride.settle(full, heat: .nominal), stopped, "and stays on the way to the next")
    }

    func testTheHeatAndTheLoadWaitForTheStationToo() {
        var ride = ride()
        let full = lighting(.automatic), hot = lighting(.automatic, heat: .serious), over = lighting(.automatic, overBudget: true)
        XCTAssertNil(hot.sun)
        XCTAssertNotEqual(full, over)
        XCTAssertEqual(ride.settle(full, heat: .nominal), full)
        XCTAssertEqual(ride.settle(over, heat: .nominal), full)
        XCTAssertEqual(ride.pendingLighting, over)
        XCTAssertEqual(ride.settle(hot, heat: .serious), full)
        XCTAssertEqual(ride.pendingLighting, hot, "the newest one waits")
        XCTAssertEqual(ride.settle(full, heat: .fair), full)
        XCTAssertNil(ride.pendingLighting, "cool again before the station: nothing to change")
        XCTAssertEqual(ride.settle(hot, heat: .serious), full)
        ride.move(.stoppedAtStation, at: began)
        XCTAssertEqual(ride.settle(hot, heat: .serious), hot)
    }

    func testLeavingTheTrainAppliesWhatWaits() {
        var ride = ride()
        let full = lighting(.automatic), hot = lighting(.automatic, heat: .serious)
        _ = ride.settle(full, heat: .nominal)
        XCTAssertEqual(ride.settle(hot, heat: .serious), full)
        ride.move(.free, at: began)
        XCTAssertEqual(ride.settle(hot, heat: .serious), hot)
        XCTAssertEqual(ride.settle(full, heat: .fair), full, "nothing waits on the map itself")
    }

    func testACriticallyHotPhoneDoesNotWait() {
        var ride = ride()
        _ = ride.settle(lighting(.automatic), heat: .nominal)
        let critical = lighting(.automatic, heat: .critical)
        XCTAssertEqual(ride.settle(critical, heat: .critical), critical)
        XCTAssertNil(ride.pendingLighting)
    }

    func testARideBeginsInItsOwnLight() {
        var ride = Ride(base: .standard, stored: "1|0|\(began)|27.2", system: "27.2")
        let full = lighting(.automatic)
        XCTAssertEqual(ride.settle(full, heat: .nominal), full, "the map itself is not lowered")
        ride.move(.moving, at: began + day)
        XCTAssertEqual(ride.settle(full, heat: .nominal).sun?.size, Map3DSunShadow.loweredSize, "as the camera flies to the train")
        XCTAssertNil(ride.pendingLighting)
    }

    // MARK: - A week later

    func testTheStepDownIsKeptForSevenDaysThenTheBaseIsTriedAgain() throws {
        var first = ride()
        XCTAssertNotNil(windowsUntilStep(&first, farBehind))
        let stored = try XCTUnwrap(first.stored(system: "27.2"))

        XCTAssertEqual(ride(stored: stored, at: began + 1).tier, .light)
        XCTAssertEqual(ride(stored: stored, at: began + 7 * day - 1).tier, .light)
        var again = ride(stored: stored, at: began + 7 * day)
        XCTAssertEqual(again.tier, .standard)
        XCTAssertNil(again.stored(system: "27.2"), "nothing kept any more")
        XCTAssertEqual(windowsUntilStep(&again, farBehind), Ride.severeWindows, "and stepped down again if it still cannot")
    }

    func testTheWeekIsLookedAtOnlyAsARideBegins() {
        var ride = ride()
        XCTAssertNotNil(windowsUntilStep(&ride, farBehind))
        ride.move(.stoppedAtStation, at: began + 8 * day)
        XCTAssertEqual(ride.tier, .light, "the picture does not change in the middle of a ride")
        ride.move(.free, at: began + 8 * day)
        ride.move(.moving, at: began + 8 * day)
        XCTAssertEqual(ride.tier, .standard)
    }

    func testAClockSetBackDoesNotKeepTheStepDownForLonger() {
        XCTAssertEqual(ride(stored: "1|0|\(began)|27.2", at: began - day).tier, .standard)
    }

    func testWhatIsKeptIsReadOnlyOnTheSameDeviceAndSystem() {
        XCTAssertEqual(ride(base: .high, stored: "2|1|\(began)|27.2").tier, .standard)
        for stored in ["2|1|\(began)|27.1", "3|1|\(began)|27.2", "2|2|\(began)|27.2", "2|3|\(began)|27.2", "2|9|\(began)|27.2", "2|1|nan|27.2",
                       "2|1|27.2", "", "|||"] {
            XCTAssertEqual(ride(base: .high, stored: stored).tier, .high, stored)
        }
    }

    // MARK: - The train

    func testATrainWaitingAtAStopIsStoppedAtAStation() throws {
        var world = DemoWorld.make(in: .english)
        XCTAssertEqual(Map3DFollow.rideMotion(nil, in: world), .free)
        var seen: Set<Bool> = []
        for _ in 0..<400 where seen.count < 2 {
            try world.advance(ticks: 1)
            for train in world.trains {
                guard let execution = train.execution else { continue }
                var waits = false
                if case .waitingAtStop = execution { waits = true }
                XCTAssertEqual(Map3DFollow.rideMotion(Map3DFollow(train: train.id), in: world), waits ? .stoppedAtStation : .moving)
                seen.insert(waits)
            }
        }
        XCTAssertEqual(seen, [true, false])
    }

    // MARK: - The view

    /// Metal is not built on Linux, so the view is read as text: all of the
    /// lighting comes from ``Map3DRideAdaptiveQuality/settle(_:heat:)``, and
    /// the pipelines follow the shadows drawn, not the load itself.
    func testTheViewDrawsOnlyTheSettledLighting() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let view = try String(contentsOf: folder.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        for (name, count) in [("sunPlan = ", 1), ("drawsGlows = ", 2), ("trainMaterials = ", 1)] {
            XCTAssertEqual(view.components(separatedBy: name).count - 1, count, name)
        }
        for line in ["sunPlan = lighting.sun", "drawsGlows = lighting.drawsGlows", "trainMaterials = lighting.trainMaterials"] {
            XCTAssertTrue(view.contains(line), line)
        }
        XCTAssertTrue(view.contains("} else if sunPlan?.taps == 1 {\n            activeChunkPipeline = specialized.chunkFull1Tap\n"))
        XCTAssertTrue(view.contains("sharpest: quality == .high, ride: ride.tier)"))
        XCTAssertEqual(view.components(separatedBy: "chunkDistance: chunkDistance, tier: ride.tier)").count - 1, 2, "a tree and its shadow alike")
        let representable = try String(contentsOf: folder.appendingPathComponent("Map3DViewRepresentable.swift"), encoding: .utf8)
        XCTAssertTrue(representable.contains("view.setRideMotion(Map3DFollow.rideMotion(view.following, in: world))"))
    }
}
