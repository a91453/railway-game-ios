import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1508: ``Map3DNightTunnelFacadeRegistry`` and
/// ``Map3DNightTunnelFacadeEngine``: the three lighting tiers and their 25‰
/// hysteresis, the portal curve car by car, the stable-hash facade and its
/// box proxy, the sixteen standard cases, and the decision's table, which
/// `tools/map3d-preview/night_tunnel_facade_audit.py` recomputes in Python.
final class Map3DNightTunnelFacadeTests: XCTestCase {
    private typealias Registry = Map3DNightTunnelFacadeRegistry
    private typealias Engine = Map3DNightTunnelFacadeEngine
    private typealias Failure = Map3DNightTunnelFacadeError

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    private func expectError(_ expected: Failure, file: StaticString = #filePath, line: UInt = #line,
                             _ body: () throws -> Void) {
        do {
            try body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? Failure, expected, file: file, line: line)
        }
    }

    private func path(_ length: Int, _ start: Int, _ end: Int) throws -> Map3DNightTunnelFacadeTrackPath {
        try Map3DNightTunnelFacadeTrackPath(
            lengthMillimetres: length,
            tunnels: [Map3DNightTunnelFacadeTunnelInterval(startMillimetres: start, endMillimetres: end)])
    }

    // MARK: Registry

    func testRegistryIsComplete() throws {
        XCTAssertEqual(Registry.decision, 1508)
        XCTAssertEqual(Registry.tierProfiles.map(\.tier), Map3DNightTunnelFacadeTier.allCases)
        XCTAssertEqual(Registry.tierProfiles.map(\.lowerPermille), [0, 200, 700])
        XCTAssertEqual(Registry.tierProfiles.map(\.upperExclusivePermille), [200, 700, 1001])
        XCTAssertEqual(Registry.slotSpecs.map(\.slot), Map3DNightTunnelFacadeSlot.allCases)
        XCTAssertEqual(Registry.regionSpecs.map(\.region), Map3DNightTunnelFacadeRegion.allCases)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Set(Registry.scenarios.map(\.id)).count, 12)
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
        let scenarioIDs = Set(Registry.scenarios.map(\.id))
        XCTAssertEqual(Set(Registry.standardCases.map(\.scenarioID)), scenarioIDs, "every scenario has a case, every case a scenario")
        XCTAssertEqual(Set(Registry.standardCases.map(\.kind)), Set(Map3DNightTunnelFacadeCaseKind.allCases))
        XCTAssertEqual(Set(Registry.scenarios.map(\.focus)), Set(Map3DNightTunnelFacadeFocus.allCases))
        XCTAssertEqual(Registry.carBackWeightPermille + Registry.carMidWeightPermille + Registry.carFrontWeightPermille, 1000)
        XCTAssertEqual(Registry.portalRampSpanMillimetres, 2 * Registry.portalRampHalfSpanMillimetres)
        XCTAssertGreaterThanOrEqual(Registry.portalSearchRadiusMillimetres, Registry.portalRampHalfSpanMillimetres)

        let keys = Registry.basisEntries.map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertEqual(Registry.pendingKeys.count, 17)
        for key in ["tunnel.hermite", "facade.fnv1a64", "tier.hysteresisRule", "tunnel.composition"] {
            XCTAssertEqual(Registry.basisEntries.first { $0.key == key }?.basis, .exactMath, key)
        }
        for key in ["tier.thresholds", "tier.hysteresis", "tier.night.litShares", "facade.regionWeights", "budget.degradeFloors"] {
            XCTAssertTrue(Registry.pendingKeys.contains(key), key)
        }

        let data = try JSONEncoder().encode(Registry.standardCases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DNightTunnelFacadeCase].self, from: data), Registry.standardCases)
        let profiles = try JSONEncoder().encode(Registry.tierProfiles)
        XCTAssertEqual(try JSONDecoder().decode([Map3DNightTunnelFacadeTierProfile].self, from: profiles), Registry.tierProfiles)
    }

    func testTierProfilesFollowDecision721AndOrder() {
        let night = Registry.profile(.night)
        XCTAssertEqual(night.cityAmbientDimPermille, 420, "decision 721's dim 0.42")
        XCTAssertEqual(night.ballastLitPermille, 300, "decision 721's trackLit 0.30")
        XCTAssertEqual(night.platformPoolPermille, 600, "decision 721's platform pool 0.6")
        let p = Map3DNightTunnelFacadeTier.allCases.map(Registry.profile)
        for keyPath in [\Map3DNightTunnelFacadeTierProfile.residentialLitSharePermille, \.trainSaloonLightPermille,
                        \.headlampPermille, \.taillampPermille, \.platformPoolPermille, \.ballastLitPermille] {
            let values = p.map { $0[keyPath: keyPath] }
            XCTAssertEqual(values, values.sorted(), "never darker towards night")
        }
        XCTAssertEqual(p.map(\.cityAmbientDimPermille), p.map(\.cityAmbientDimPermille).sorted(by: >))
        XCTAssertFalse(Registry.profile(.day).headlampOn)
        XCTAssertTrue(Registry.profile(.dusk).headlampOn)
        XCTAssertTrue(Registry.profile(.night).taillampOn)
        for profile in p {
            for value in [profile.cityAmbientDimPermille, profile.residentialLitSharePermille, profile.commercialLitSharePermille,
                          profile.trainSaloonLightPermille, profile.headlampPermille, profile.taillampPermille,
                          profile.platformPoolPermille, profile.ballastLitPermille] {
                XCTAssertTrue((0...1000).contains(value))
            }
        }
    }

    // MARK: Tiers

    func testTierBoundaries() throws {
        let expected: [(Int, Map3DNightTunnelFacadeTier)] = [(0, .day), (199, .day), (200, .dusk), (699, .dusk), (700, .night), (1000, .night)]
        for (ambient, tier) in expected {
            XCTAssertEqual(try Engine.tier(ambientLightsPermille: ambient, previous: nil), tier, "\(ambient)")
            XCTAssertEqual(Engine.rawTier(ambient), tier)
        }
        expectError(.ambientOutOfRange) { _ = try Engine.tier(ambientLightsPermille: -1, previous: nil) }
        expectError(.ambientOutOfRange) { _ = try Engine.tier(ambientLightsPermille: 1001, previous: .night) }
    }

    func testHysteresisStopsFlickerAtDusk() throws {
        XCTAssertEqual(Registry.hysteresisPermille, 25)
        // Wandering round 200 once dusk has come: no flicker back to day.
        let wander = [190, 200] + Array(repeating: [199, 201, 198, 200, 176], count: 20).flatMap { $0 }
        let tiers = try Engine.tiers(wander)
        XCTAssertEqual(tiers.first, .day)
        XCTAssertEqual(Set(tiers.dropFirst()), [.dusk])
        // Down at 175 it holds, at 174 it falls.
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 175, previous: .dusk), .dusk)
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 174, previous: .dusk), .day)
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 675, previous: .night), .night)
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 674, previous: .night), .dusk)
        // Rising is immediate, even two tiers.
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 700, previous: .day), .night)
        XCTAssertEqual(try Engine.tier(ambientLightsPermille: 150, previous: .night), .day)
        // Every tier changes at most once per crossing: count switches over a slow sweep up and down.
        let sweep = Array(0...1000) + Array((0...1000).reversed())
        let swept = try Engine.tiers(sweep)
        let switches = zip(swept, swept.dropFirst()).filter { $0 != $1 }.count
        XCTAssertEqual(switches, 4)
    }

    // MARK: Tunnel curve

    func testHermitePortalIsExactAndSymmetric() {
        XCTAssertEqual(Engine.hermitePermille(signedDepthMillimetres: -6_000), 0)
        XCTAssertEqual(Engine.hermitePermille(signedDepthMillimetres: 0), 500)
        XCTAssertEqual(Engine.hermitePermille(signedDepthMillimetres: 6_000), 1000)
        XCTAssertEqual(Engine.hermitePermille(signedDepthMillimetres: -1_000_000), 0)
        XCTAssertEqual(Engine.hermitePermille(signedDepthMillimetres: 1_000_000), 1000)
        var previous = -1
        for depth in -6_000...6_000 {
            let value = Engine.hermitePermille(signedDepthMillimetres: depth)
            XCTAssertEqual(value + Engine.hermitePermille(signedDepthMillimetres: -depth), 1000, "\(depth)")
            XCTAssertGreaterThanOrEqual(value, previous)
            previous = value
            // Within 1‰ of decision 1096's floating-point smoothstep.
            let t = Double(depth + 6_000) / 12_000
            XCTAssertLessThanOrEqual(abs(Double(value) - 1000 * t * t * (3 - 2 * t)), 0.5 + 1e-9)
        }
    }

    func testPointImmersionMirrorsEntryAndExit() throws {
        let p = try path(100_000, 40_000, 90_000)
        for offset in stride(from: 0, through: 8_000, by: 250) {
            let entryOutside = try Engine.pointImmersion(at: 40_000 - offset, path: p)
            let exitOutside = try Engine.pointImmersion(at: 90_000 + offset, path: p)
            XCTAssertEqual(entryOutside, exitOutside, "\(offset)")
            XCTAssertEqual(entryOutside + (try Engine.pointImmersion(at: 40_000 + offset, path: p)), 1000)
        }
        XCTAssertEqual(try Engine.pointImmersion(at: 65_000, path: p), 1000)
        XCTAssertEqual(try Engine.pointImmersion(at: 10_000, path: p), 0)
        // A tunnel from the path's start has no portal there.
        let fromStart = try path(50_000, 0, 30_000)
        XCTAssertEqual(try Engine.pointImmersion(at: 0, path: fromStart), 1000)
        XCTAssertEqual(try Engine.pointImmersion(at: 30_000, path: fromStart), 500)
        expectError(.positionOutOfRange) { _ = try Engine.pointImmersion(at: -1, path: p) }
        expectError(.positionOutOfRange) { _ = try Engine.pointImmersion(at: 100_001, path: p) }
    }

    func testCarsLightOneAfterAnotherWithoutJumps() throws {
        let p = try path(2_500_000, 1_000_000, 1_900_000)
        for cars in 3...12 {
            let pitch = 20_000 + 500
            let length = cars * pitch
            var previous: [Int]?
            for head in stride(from: 1_000_000 - 10_000, through: 1_000_000 + length + 10_000, by: 100) {
                let light = try Engine.trainLight(ambientLightsPermille: 0, previous: nil, path: p, headMillimetres: head,
                                                  cars: cars, carLengthMillimetres: 20_000, gapMillimetres: 500)
                let immersion = light.carImmersionPermille
                for (front, behind) in zip(immersion, immersion.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(front, behind, "entering: a car is never darker than the one behind")
                }
                if let previous {
                    for (now, before) in zip(immersion, previous) {
                        XCTAssertGreaterThanOrEqual(now, before)
                        XCTAssertLessThanOrEqual(now - before, 13, "no single-step jump")
                    }
                }
                previous = immersion
            }
            XCTAssertEqual(previous, Array(repeating: 1000, count: cars))
            previous = nil
            for head in stride(from: 1_900_000 - 10_000, through: 1_900_000 + length + 10_000, by: 100) {
                let immersion = try Engine.trainLight(ambientLightsPermille: 0, previous: nil, path: p, headMillimetres: head,
                                                      cars: cars, carLengthMillimetres: 20_000, gapMillimetres: 500).carImmersionPermille
                for (front, behind) in zip(immersion, immersion.dropFirst()) {
                    XCTAssertLessThanOrEqual(front, behind, "leaving: the leading cars dim first")
                }
                if let previous {
                    for (now, before) in zip(immersion, previous) {
                        XCTAssertLessThanOrEqual(now, before)
                        XCTAssertLessThanOrEqual(before - now, 13)
                    }
                }
                previous = immersion
            }
            XCTAssertEqual(previous, Array(repeating: 0, count: cars))
        }
    }

    func testWindowAndLampComposition() throws {
        XCTAssertEqual(Engine.effectiveTrainWindowPermille(ambientFloorPermille: 0, tunnelImmersionPermille: 1000), 940)
        XCTAssertEqual(Engine.effectiveTrainWindowPermille(ambientFloorPermille: 620, tunnelImmersionPermille: 500), 620)
        XCTAssertEqual(Engine.effectiveTrainWindowPermille(ambientFloorPermille: 620, tunnelImmersionPermille: 700), 658)
        XCTAssertEqual(Engine.lampPermille(tierLampPermille: 0, tunnelImmersionPermille: 53), 0, "49‰ of tunnel light is under the threshold")
        XCTAssertEqual(Engine.lampPermille(tierLampPermille: 0, tunnelImmersionPermille: 54), 50)
        XCTAssertEqual(Engine.lampPermille(tierLampPermille: 800, tunnelImmersionPermille: 1000), 940)
        let p = try path(600_000, 100_000, 500_000)
        let inside = try Engine.trainLight(ambientLightsPermille: 50, previous: nil, path: p, headMillimetres: 300_000, cars: 4,
                                           carLengthMillimetres: 20_000, gapMillimetres: 500)
        XCTAssertEqual(inside.windowPermille, [940, 940, 940, 940])
        XCTAssertEqual(inside.headlampPermille, 940)
        XCTAssertEqual(inside.taillampPermille, 940)
        let outside = try Engine.trainLight(ambientLightsPermille: 50, previous: nil, path: p, headMillimetres: 80_000, cars: 2,
                                            carLengthMillimetres: 20_000, gapMillimetres: 500)
        XCTAssertEqual(outside.windowPermille, [0, 0])
        XCTAssertEqual(outside.headlampPermille, 0)
    }

    // MARK: Facade

    func testFNV1aKnownVectors() {
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Engine.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
    }

    private static func footprints(_ count: Int, region: Map3DNightTunnelFacadeRegion? = nil) -> [Map3DNightTunnelFacadeFootprint] {
        var state: UInt64 = 1508
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        return (0..<count).map { _ in
            let r = region ?? Map3DNightTunnelFacadeRegion(index: next(4))!
            return Map3DNightTunnelFacadeFootprint(
                region: r, centreXMillimetres: next(4_000_000) - 2_000_000, centreZMillimetres: next(4_000_000) - 2_000_000,
                floors: 1 + next(60), widthMillimetres: 6_000 + next(40_000), depthMillimetres: 6_000 + next(40_000))
        }
    }

    func testFacadeIsStableWhateverTheBuildOrder() throws {
        let buildings = Self.footprints(300)
        let forward = try buildings.map(Engine.selectFacade)
        let backward = try buildings.reversed().map(Engine.selectFacade).reversed()
        XCTAssertEqual(forward, Array(backward))
        let order = buildings.indices.sorted { Engine.fnv1a64("order|\($0)") < Engine.fnv1a64("order|\($1)") }
        var shuffled = [Int: Map3DNightTunnelFacadeSelection]()
        for i in order { shuffled[i] = try Engine.selectFacade(buildings[i]) }
        XCTAssertEqual(buildings.indices.map { shuffled[$0]! }, forward)
        // A centre moved within the snapping grid keeps its facade.
        for building in buildings.prefix(50) {
            var moved = building
            let snapped = Engine.quantize(building.centreXMillimetres)
            moved.centreXMillimetres = snapped + (building.centreXMillimetres >= snapped ? 249 : -250)
            XCTAssertEqual(try Engine.selectFacade(moved), try Engine.selectFacade(building))
        }
        // Different places, different hashes.
        XCTAssertGreaterThan(Set(forward.map(\.hash)).count, 295)
        XCTAssertGreaterThan(Set(forward.map(\.slot)).count, 4)
    }

    func testQuantizeRoundsHalfUpOnBothSides() {
        XCTAssertEqual(Engine.quantize(249), 0)
        XCTAssertEqual(Engine.quantize(250), 500)
        XCTAssertEqual(Engine.quantize(-250), 0)
        XCTAssertEqual(Engine.quantize(-251), -500)
        XCTAssertEqual(Engine.quantize(-78_901), -79_000)
        XCTAssertEqual(Engine.floorDivide(-1, 500), -1)
        XCTAssertEqual(Engine.floorDivide(-500, 500), -1)
    }

    func testFourRegionsPickOnlyLegalFacades() throws {
        for spec in Registry.regionSpecs {
            XCTAssertEqual(spec.weightsPermille.count, Map3DNightTunnelFacadeSlot.allCases.count)
            XCTAssertEqual(spec.weightsPermille.reduce(0, +), 1000, "\(spec.region)")
            XCTAssertTrue(spec.weightsPermille.allSatisfy { $0 >= 0 })
            for floors in Registry.floorsRange {
                XCTAssertTrue(Registry.slotSpecs.contains { spec.weight($0.slot) > 0 && ($0.minFloors...$0.maxFloors).contains(floors) },
                              "\(spec.region) at \(floors) floors")
            }
            var seen = Set<Map3DNightTunnelFacadeSlot>()
            for building in Self.footprints(400, region: spec.region) {
                let s = try Engine.selectFacade(building)
                let slot = Registry.slotSpec(s.slot)
                seen.insert(s.slot)
                XCTAssertGreaterThan(spec.weight(s.slot), 0)
                XCTAssertTrue((slot.minFloors...slot.maxFloors).contains(building.floors))
                XCTAssertTrue((2_700...4_200).contains(s.storeyMillimetres))
                XCTAssertEqual(s.heightMillimetres, s.storeyMillimetres * building.floors)
                XCTAssertTrue((slot.minBayPitchMillimetres...slot.maxBayPitchMillimetres).contains(s.bayPitchMillimetres))
                XCTAssertEqual((s.bayPitchMillimetres - slot.minBayPitchMillimetres) % Registry.bayPitchStepMillimetres, 0)
                XCTAssertTrue(Registry.sideBayMultipliersPermille.contains(s.sideBayMultiplierPermille))
                if s.aspectPermille >= Registry.narrowSharePermille { XCTAssertEqual(s.sideBayMultiplierPermille, 1000) }
                XCTAssertTrue((0..<Registry.paletteCount).contains(s.baseColorIndex))
            }
            XCTAssertEqual(seen.contains(.hongKong), spec.region == .hongKong)
            XCTAssertGreaterThanOrEqual(seen.count, 4, "\(spec.region)")
        }
    }

    func testLitWindowsGrowAsASuperset() {
        let seed: UInt32 = 2_845_077_154
        XCTAssertEqual(Engine.litWindowCount(seed: seed, windows: 500, sharePermille: 0), 0)
        XCTAssertEqual(Engine.litWindowCount(seed: seed, windows: 500, sharePermille: 1000), 500)
        var previous = 0
        for share in stride(from: 0, through: 1000, by: 20) {
            let count = Engine.litWindowCount(seed: seed, windows: 500, sharePermille: share)
            XCTAssertGreaterThanOrEqual(count, previous)
            previous = count
        }
        let night = Engine.litWindowCount(seed: seed, windows: 1000, sharePermille: Registry.profile(.night).residentialLitSharePermille)
        XCTAssertTrue((560...720).contains(night), "about the night share: \(night)")
    }

    func testTightBudgetDegradesToABoxProxy() throws {
        let building = Map3DNightTunnelFacadeFootprint(region: .taiwan, centreXMillimetres: 5_000, centreZMillimetres: 5_000,
                                                       floors: 14, widthMillimetres: 20_000, depthMillimetres: 18_000)
        let s = try Engine.selectFacade(building)
        let cost = Registry.slotSpec(s.slot)
        let roomy = try Engine.budgetDecision(s, remainingVertices: 100_000, remainingDraws: 100)
        XCTAssertFalse(roomy.degradeToBoxProxy)
        XCTAssertEqual(roomy.vertices, cost.vertexCost)
        let edge = try Engine.budgetDecision(s, remainingVertices: Registry.degradeVertexFloor + cost.vertexCost,
                                             remainingDraws: Registry.degradeDrawFloor + cost.drawCost)
        XCTAssertFalse(edge.degradeToBoxProxy)
        for (vertices, draws) in [(Registry.degradeVertexFloor + cost.vertexCost - 1, 100), (100_000, Registry.degradeDrawFloor)] {
            let tight = try Engine.budgetDecision(s, remainingVertices: vertices, remainingDraws: draws)
            XCTAssertTrue(tight.degradeToBoxProxy)
            XCTAssertEqual(tight.vertices, Registry.proxyVertexCost)
            XCTAssertEqual(tight.draws, Registry.proxyDrawCost)
            XCTAssertEqual(tight.baseColorIndex, s.baseColorIndex)
            XCTAssertEqual(tight.topWindowBandPermille, s.topWindowBandPermille)
            XCTAssertEqual(tight.selection, s, "the proxy does not hash again")
        }
        for slot in Registry.slotSpecs { XCTAssertGreaterThan(slot.vertexCost, Registry.proxyVertexCost) }
        expectError(.budgetNegative) { _ = try Engine.budgetDecision(s, remainingVertices: -1, remainingDraws: 10) }
    }

    // MARK: Rejection

    func testOutOfRangeInputIsRefused() throws {
        func footprint(x: Int = 0, floors: Int = 10, width: Int = 12_000) -> Map3DNightTunnelFacadeFootprint {
            Map3DNightTunnelFacadeFootprint(region: .taiwan, centreXMillimetres: x, centreZMillimetres: 0, floors: floors,
                                            widthMillimetres: width, depthMillimetres: 12_000)
        }
        expectError(.floorsOutOfRange) { _ = try Engine.selectFacade(footprint(floors: -3)) }
        expectError(.floorsOutOfRange) { _ = try Engine.selectFacade(footprint(floors: 0)) }
        expectError(.floorsOutOfRange) { _ = try Engine.selectFacade(footprint(floors: 121)) }
        expectError(.coordinateOutOfRange) { _ = try Engine.selectFacade(footprint(x: -1_000_000_001)) }
        expectError(.coordinateOutOfRange) { _ = try Engine.selectFacade(footprint(x: Int.min)) }
        expectError(.footprintOutOfRange) { _ = try Engine.selectFacade(footprint(width: 1_999)) }
        expectError(.footprintOutOfRange) { _ = try Engine.selectFacade(footprint(width: -12_000)) }
        expectError(.pathLengthOutOfRange) { _ = try Map3DNightTunnelFacadeTrackPath(lengthMillimetres: 0, tunnels: []) }
        expectError(.tunnelIntervalInvalid) { _ = try Map3DNightTunnelFacadeTrackPath(lengthMillimetres: 10_000, tunnels: [
            Map3DNightTunnelFacadeTunnelInterval(startMillimetres: -5, endMillimetres: 100)]) }
        expectError(.tunnelIntervalInvalid) { _ = try Map3DNightTunnelFacadeTrackPath(lengthMillimetres: 10_000, tunnels: [
            Map3DNightTunnelFacadeTunnelInterval(startMillimetres: 100, endMillimetres: 5_000),
            Map3DNightTunnelFacadeTunnelInterval(startMillimetres: 4_000, endMillimetres: 6_000)]) }
        expectError(.tunnelIntervalInvalid) { _ = try Map3DNightTunnelFacadeTrackPath(lengthMillimetres: 10_000, tunnels: [
            Map3DNightTunnelFacadeTunnelInterval(startMillimetres: 100, endMillimetres: 10_001)]) }
        let p = try path(100_000, 40_000, 90_000)
        expectError(.positionOutOfRange) {
            _ = try Engine.trainLight(ambientLightsPermille: 0, previous: nil, path: p, headMillimetres: 30_000, cars: 2,
                                      carLengthMillimetres: 20_000, gapMillimetres: 0)
        }
        expectError(.consistInvalid) {
            _ = try Engine.trainLight(ambientLightsPermille: 0, previous: nil, path: p, headMillimetres: 90_000, cars: 0,
                                      carLengthMillimetres: 20_000, gapMillimetres: 0)
        }
        expectError(.consistInvalid) {
            _ = try Engine.trainLight(ambientLightsPermille: 0, previous: nil, path: p, headMillimetres: 90_000, cars: 2,
                                      carLengthMillimetres: 20_000, gapMillimetres: -1)
        }
        let malformed = Map3DNightTunnelFacadeCase(id: "X", scenarioID: "X", kind: .train, inputs: [1, 2], expected: "")
        XCTAssertEqual(Engine.evaluate(malformed), "error=caseInputMalformed")
        let region = Map3DNightTunnelFacadeCase(id: "X", scenarioID: "X", kind: .facade, inputs: [4, 0, 0, 5, 9_000, 9_000], expected: "")
        XCTAssertEqual(Engine.evaluate(region), "error=regionUnknown")
        let previous = Map3DNightTunnelFacadeCase(id: "X", scenarioID: "X", kind: .tier, inputs: [500, 3], expected: "")
        XCTAssertEqual(Engine.evaluate(previous), "error=previousTierOutOfRange")
    }

    // MARK: Standard cases

    func testSixteenStandardCases() {
        for standardCase in Registry.standardCases {
            XCTAssertEqual(Engine.evaluate(standardCase), standardCase.expected, standardCase.id)
        }
    }

    /// The decision's table is what the Python audit recomputes; it and the
    /// registry agree character for character.
    func testDecisionTableMatchesRegistryVerbatim() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1508.md"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 1508. Map3D 城市與列車夜景 3 級分級光照"))
        let rows = text.split(separator: "\n").filter { $0.hasPrefix("| C") }.map { line in
            line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
        }
        XCTAssertEqual(rows.count, 16)
        for (row, standardCase) in zip(rows, Registry.standardCases) {
            XCTAssertEqual(row, [standardCase.id, standardCase.scenarioID, standardCase.kind.rawValue, standardCase.expected])
        }
        for key in Registry.pendingKeys {
            XCTAssertTrue(text.contains("| `\(key)` | gameDefault |"), key)
        }
    }
}
