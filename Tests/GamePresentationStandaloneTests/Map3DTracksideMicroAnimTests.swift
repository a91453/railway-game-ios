import GameCore
@testable import GamePresentation
import XCTest

final class Map3DTracksideMicroAnimTests: XCTestCase {
    private static func makePack() -> Map3DModelPack {
        Map3DModelPack.standard
    }

    // MARK: - Budget Chaining

    func testBudgetRemainingClampsAtZero() {
        let budget = Map3DMicroAnim.Budget(mode: .full, maxActiveParts: 10, maxTriangles: 1_000, reachScale: 1.0)
        let usage = Map3DMicroAnim.FrameUsage(activeParts: 4, activeTriangles: 320, staticParts: 2, culledParts: 1, instancesAdded: 6)
        let left = budget.remaining(after: usage)
        XCTAssertEqual(left.mode, .full)
        XCTAssertEqual(left.maxActiveParts, 6)
        XCTAssertEqual(left.maxTriangles, 680)
        XCTAssertEqual(left.reachScale, 1.0)

        let exhausted = left.remaining(after: Map3DMicroAnim.FrameUsage(activeParts: 99, activeTriangles: 9_999))
        XCTAssertEqual(exhausted.maxActiveParts, 0)
        XCTAssertEqual(exhausted.maxTriangles, 0)
    }

    // MARK: - Gantry Crane Trolley Model & Motion

    func testGantryTrolleyModelsAreCompactAndRegistered() {
        let pack = Self.makePack()
        guard let nearIdx = pack.index(of: Map3DTracksideMicroAnim.gantryTrolleyName),
              let farIdx = pack.index(of: Map3DTracksideMicroAnim.gantryTrolleyFarName)
        else {
            XCTFail("Gantry trolley near/far models missing from Map3DModelPack.standard")
            return
        }
        let near = pack.models[nearIdx]
        let far = pack.models[farIdx]
        XCTAssertGreaterThan(near.triangleCount, 0)
        XCTAssertLessThanOrEqual(near.triangleCount, 260, "§3.5 gantry trolley near budget")
        XCTAssertGreaterThan(far.triangleCount, 0)
        XCTAssertLessThanOrEqual(far.triangleCount, 110, "§3.5 gantry trolley far budget")
        XCTAssertLessThan(far.triangleCount, near.triangleCount)
    }

    func testGantryOffsetRespectsStillAndSafeClearance() {
        XCTAssertEqual(Map3DTracksideMicroAnim.gantryOffset(at: 12.5, phase: 0.37, still: true),
                       Map3DTracksideMicroAnim.gantryRestOffset, accuracy: 1e-5)

        var minZ: Float = .infinity
        var maxZ: Float = -.infinity
        for step in 0..<240 {
            let t = Double(step) * 0.1
            let z = Map3DTracksideMicroAnim.gantryOffset(at: t, phase: 0, still: false)
            minZ = min(minZ, z)
            maxZ = max(maxZ, z)
        }
        // Must clear legs at -3.0 (spreader half-width 0.55) and cab at +1.85.
        XCTAssertGreaterThan(minZ - 0.55, -2.95)
        XCTAssertLessThan(maxZ + 0.55, 1.80)
        XCTAssertGreaterThan(maxZ - minZ, 2.5, "should sweep across the girder")
    }

    func testFreightCranesAnimateUnderFullAndFreezeUnderRailwayOnlyOrOff() {
        let pack = Self.makePack()
        let goodsYard = Map3DFreightYard.Place(
            station: StationID(rawValue: 1),
            product: .goods,
            centre: Map3DPoint(0, 0, 0),
            forward: Map3DPoint(1, 0, 0)
        )
        let materialsYard = Map3DFreightYard.Place(
            station: StationID(rawValue: 2),
            product: .materials,
            centre: Map3DPoint(60, 0, 0),
            forward: Map3DPoint(1, 0, 0)
        )
        let eye = Map3DPoint(0, 20, 40)

        let full = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher)
        var frameA = Map3DTrains.Frame()
        let usageA = Map3DTracksideMicroAnim.addFreightCranes([goodsYard, materialsYard], to: &frameA, pack: pack,
                                                              eye: eye, second: 3.0, lit: true, budget: full)
        XCTAssertEqual(usageA.activeParts, 1, "only goods yards have container gantry cranes")
        XCTAssertEqual(usageA.instancesAdded, 1)

        var frameB = Map3DTrains.Frame()
        _ = Map3DTracksideMicroAnim.addFreightCranes([goodsYard], to: &frameB, pack: pack,
                                                     eye: eye, second: 15.0, lit: true, budget: full)
        XCTAssertNotEqual(frameA.instances[0].transform[12], frameB.instances[0].transform[12],
                          "animated trolley should move along yard forward axis over time")

        // Under .railwayOnly (Saving / Low Power / .serious), scenery holds rest pose.
        let railwayOnly = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher)
        var frameStill1 = Map3DTrains.Frame()
        var frameStill2 = Map3DTrains.Frame()
        let usageStill = Map3DTracksideMicroAnim.addFreightCranes([goodsYard], to: &frameStill1, pack: pack,
                                                                  eye: eye, second: 3.0, lit: true, budget: railwayOnly)
        _ = Map3DTracksideMicroAnim.addFreightCranes([goodsYard], to: &frameStill2, pack: pack,
                                                     eye: eye, second: 15.0, lit: true, budget: railwayOnly)
        XCTAssertEqual(usageStill.activeParts, 0)
        XCTAssertEqual(usageStill.staticParts, 1)
        XCTAssertEqual(frameStill1.instances[0].transform, frameStill2.instances[0].transform,
                       "trolley must freeze cleanly at rest pose under .railwayOnly")
        XCTAssertTrue(frameStill1.lamps.isEmpty, "no flashing crane beacon when frozen")

        // Past scenery farReach (1,200 m), culled completely.
        var farFrame = Map3DTrains.Frame()
        let farUsage = Map3DTracksideMicroAnim.addFreightCranes([goodsYard], to: &farFrame, pack: pack,
                                                                eye: Map3DPoint(2_000, 20, 0), second: 3.0, lit: true, budget: full)
        XCTAssertEqual(farUsage.instancesAdded, 0)
        XCTAssertEqual(farUsage.culledParts, 1)
    }

    func testFreightCranesEnforceMaxActivePartsCap() {
        let pack = Self.makePack()
        let yards = (0..<5).map { idx in
            Map3DFreightYard.Place(
                station: StationID(rawValue: idx + 1),
                product: .goods,
                centre: Map3DPoint(Float(idx) * 50, 0, 0),
                forward: Map3DPoint(1, 0, 0)
            )
        }
        let tight = Map3DMicroAnim.Budget(mode: .full, maxActiveParts: 2, maxTriangles: 10_000, reachScale: 1.0)
        var frame = Map3DTrains.Frame()
        let usage = Map3DTracksideMicroAnim.addFreightCranes(yards, to: &frame, pack: pack,
                                                             eye: Map3DPoint(0, 20, 20), second: 4.0, lit: false, budget: tight)
        XCTAssertEqual(usage.activeParts, 2)
        XCTAssertEqual(usage.staticParts, 3)
        XCTAssertEqual(usage.instancesAdded, 5)
    }

    // MARK: - Level Crossing Dual Alternating Red Warning Lamps

    func testLevelCrossingAlternatingRedLampsAndBudgetGuardrails() {
        let pack = Self.makePack()
        var crossing = Map3DLevelCrossing(
            point: Map3DPoint(0, 0, 0),
            along: Map3DPoint(0, 0, 1),
            kind: .secondary,
            trackWay: Map3DPoint(1, 0, 0),
            spread: 4
        )
        crossing.gateFeet = [(-1, Map3DPoint(-4, 0, -5)), (1, Map3DPoint(4, 0, 5))]
        // Train approaching crossing at 10 m/s, 20 m short -> arrival = -1.15 s -> bells == true, booms lowering/closed.
        var approaching = Map3DTrains.Head(
            train: TrainID(rawValue: 1),
            point: Map3DPoint(-20, Map3DScene.railLift + 4, 0),
            forward: Map3DPoint(1, 0, 0)
        )
        approaching.middle = Map3DPoint(-20, Map3DScene.railLift, 0)
        approaching.length = 10
        approaching.speed = 10

        let railwayOnly = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher)
        var frameLeft = Map3DTrains.Frame()
        frameLeft.heads = [approaching]
        let usageLeft = Map3DCrossingBooms.add(to: &frameLeft, crossings: [crossing], pack: pack,
                                               eye: Map3DPoint(0, 15, 25), second: 0.1, lit: true, budget: railwayOnly)
        XCTAssertEqual(usageLeft.activeParts, 2, "railwayFunctional stays active in .railwayOnly")
        XCTAssertEqual(frameLeft.instances.count, 2)
        XCTAssertEqual(frameLeft.lamps.count, 2, "one flashing red lamp per gate post")

        var frameRight = Map3DTrains.Frame()
        frameRight.heads = [approaching]
        _ = Map3DCrossingBooms.add(to: &frameRight, crossings: [crossing], pack: pack,
                                   eye: Map3DPoint(0, 15, 25), second: 0.6, lit: true, budget: railwayOnly)
        XCTAssertEqual(frameRight.lamps.count, 2)
        // Left vs right lamp positions must alternate across the 0.5 s half-cycle.
        XCTAssertNotEqual(frameLeft.lamps[0].centre, frameRight.lamps[0].centre)
        XCTAssertGreaterThan(frameLeft.lamps[0].red, 0.9)

        // Under .off (Reduce Motion / critical heat): booms stay raised & lamps do not flash.
        var frameOff = Map3DTrains.Frame()
        frameOff.heads = [approaching]
        let usageOff = Map3DCrossingBooms.add(to: &frameOff, crossings: [crossing], pack: pack,
                                              eye: Map3DPoint(0, 15, 25), second: 0.1, lit: true, budget: .off)
        XCTAssertEqual(usageOff.activeParts, 0)
        XCTAssertEqual(usageOff.staticParts, 2)
        XCTAssertTrue(frameOff.lamps.isEmpty, "no flashing warning lamps when Reduce Motion / .off")
    }
}
