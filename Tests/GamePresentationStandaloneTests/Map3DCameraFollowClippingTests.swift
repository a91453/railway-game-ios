import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1514: ``Map3DCameraFollowClippingRegistry`` and
/// ``Map3DCameraFollowClippingEngine``: the registry, the clearance
/// envelope over terrain, water and viaducts, the tunnel-portal phases,
/// the boom pullback, the damping with its yaw rate limit, and the sixteen
/// worked cases against the registry and the decision, word for word.
final class Map3DCameraFollowClippingTests: XCTestCase {
    private typealias Spec = Map3DCameraFollowClippingRegistry
    private typealias Engine = Map3DCameraFollowClippingEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func ground(_ desired: Int, terrain: Int = 0, water: Int? = nil, viaduct: Int? = nil,
                        bottom: Int? = nil, top: Int? = nil) -> Map3DCameraGroundResult {
        Engine.resolveGround(.init(mode: .trainFollow, desiredAltitudeMm: desired, terrainHeightMm: terrain,
                                   waterSurfaceMm: water, viaductDeckMm: viaduct,
                                   overheadDeckBottomMm: bottom, overheadDeckTopMm: top))
    }

    private func tunnel(_ distance: Int, inside: Bool = false, ahead: Bool = true, track: Int = 40_000,
                        ridge: Int? = 160_000, pitch: Int = 300) -> Map3DCameraTunnelResult {
        Engine.resolveTunnel(.init(distanceToPortalMm: distance, isInsideTunnel: inside, portalAhead: ahead,
                                   trackHeightMm: track, ridgeHeightMm: ridge, basePitchDecideg: pitch))
    }

    private func boom(_ desired: Int, obstacle: Int?, pitch: Int = 300) -> Map3DCameraBoomResult {
        Engine.resolveBoom(.init(desiredBoomMm: desired, nearestObstacleMm: obstacle, basePitchDecideg: pitch))
    }

    private func damp(mode: Map3DCameraFollowMode = .trainFollow, dt: Int = 16, focus: (Int, Int, Int) = (0, 0, 0),
                      yaw: Int = 0, target: (Int, Int, Int) = (0, 0, 0), targetYaw: Int = 0) -> Map3DCameraDampingResult {
        Engine.step(.init(mode: mode, dtMs: dt, focusXMm: focus.0, focusYMm: focus.1, focusZMm: focus.2, yawDecideg: yaw,
                          targetXMm: target.0, targetYMm: target.1, targetZMm: target.2, targetYawDecideg: targetYaw))
    }

    // MARK: - The registry

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.scenarios.count, 12)
        XCTAssertEqual(Spec.cases.count, 16)
        XCTAssertEqual(Spec.cases.map(\.id), (1 ... 16).map { String(format: "V%02d", $0) })
        XCTAssertEqual(Spec.scenarios.map(\.id), (1 ... 12).map { String(format: "S%02d", $0) })
        XCTAssertEqual(Set(Spec.scenarios.map(\.region)), Set(Map3DCameraClipRegion.allCases))
        XCTAssertEqual(Set(Spec.scenarios.map(\.focus)), Set(Map3DCameraClipFocus.allCases))
        XCTAssertEqual(Set(Spec.scenarios.flatMap(\.caseIDs)), Set(Spec.cases.map(\.id)))
    }

    func testExactMathConstantsAreTheirSums() {
        XCTAssertEqual(Spec.surfaceFloorOffsetMm, Spec.minGroundClearanceMm + Spec.nearClipGuardRadiusMm)
        XCTAssertEqual(Spec.surfaceFloorOffsetMm, 3_300)
        XCTAssertEqual(Spec.minSandwichGapMm, Spec.surfaceFloorOffsetMm + Spec.overheadClearanceMm)
        XCTAssertEqual(Spec.minSandwichGapMm, 5_100)
        XCTAssertEqual(Spec.halfCircleDecideg * 2, Spec.fullCircleDecideg)
    }

    func testConstantTableListsEveryValueWithItsProvenance() {
        let names = Spec.constants.map(\.name)
        XCTAssertEqual(names.count, Set(names).count)
        XCTAssertEqual(names.count, 31)
        let exact = Set(Spec.constants.filter { $0.provenance == .exactMath }.map(\.name))
        XCTAssertEqual(exact, ["surfaceFloorOffsetMm", "minSandwichGapMm", "minDtMs", "permilleScale", "msPerSecond",
                               "fullCircleDecideg", "halfCircleDecideg", "straightDownPitchDecideg"])
        XCTAssertEqual(Spec.pendingConstants.count, 23)
        XCTAssertTrue(Spec.pendingConstants.allSatisfy { $0.provenance == .gameDefault })
        let byName = Dictionary(uniqueKeysWithValues: Spec.constants.map { ($0.name, $0.value) })
        XCTAssertEqual(byName["minGroundClearanceMm"], 2_500)
        XCTAssertEqual(byName["snapTeleportThresholdMm"], 500_000)
        XCTAssertEqual(byName["maxYawRateDecidegPerSec"], 900)
    }

    func testEveryCaseRunsItsScenariosRule() {
        XCTAssertTrue(Spec.cases.allSatisfy { item in
            Spec.scenarios.first { $0.id == item.scenarioID }?.focus == item.input.focus
        })
    }

    // MARK: - Rule 1, the clearance envelope

    func testHighestSurfaceAndFloor() {
        let r = ground(1_000, terrain: -5_000, water: 0, viaduct: nil)
        XCTAssertEqual(r.surfaceMm, 0)
        XCTAssertEqual(r.floorMm, 3_300)
        XCTAssertEqual(r.outcome, .clampedAboveSurface)
        XCTAssertEqual(r.liftDeltaMm, 2_300)
        let onDeck = ground(20_000, terrain: 1_000, water: 2_000, viaduct: 13_000)
        XCTAssertEqual(onDeck.surfaceMm, 13_000)
        XCTAssertEqual(onDeck.outcome, .clear)
        XCTAssertEqual(onDeck.liftDeltaMm, 0)
        XCTAssertEqual(ground(3_300).outcome, .clear)
        XCTAssertEqual(ground(3_299).outcome, .clampedAboveSurface)
        XCTAssertEqual(ground(3_299).liftDeltaMm, 1)
    }

    func testSandwichGapBoundary() {
        // A 5_100 mm gap holds the eye at exactly 3_300 mm, from below and from above.
        let fits = ground(3_000, bottom: 5_100, top: 7_000)
        XCTAssertEqual(fits.gapMm, 5_100)
        XCTAssertEqual(fits.outcome, .clampedAboveSurface)
        XCTAssertEqual(fits.altitudeMm, 3_300)
        let pressed = ground(4_000, bottom: 5_100, top: 7_000)
        XCTAssertEqual(pressed.outcome, .clampedBelowDeck)
        XCTAssertEqual(pressed.altitudeMm, 3_300)
        XCTAssertEqual(pressed.liftDeltaMm, -700)
        XCTAssertEqual(ground(3_300, bottom: 5_100, top: 7_000).outcome, .clear)
        let escapes = ground(4_000, bottom: 5_099, top: 7_000)
        XCTAssertEqual(escapes.gapMm, 5_099)
        XCTAssertEqual(escapes.outcome, .escapeAboveViaduct)
        XCTAssertEqual(escapes.altitudeMm, 10_300)
        XCTAssertEqual(escapes.liftDeltaMm, 6_300)
    }

    func testBelowDeckAndInsideOrOverDeck() {
        let below = ground(11_000, bottom: 12_000, top: 14_000)
        XCTAssertEqual(below.outcome, .clampedBelowDeck)
        XCTAssertEqual(below.altitudeMm, 10_200)
        XCTAssertEqual(below.liftDeltaMm, -800)
        XCTAssertEqual(ground(10_200, bottom: 12_000, top: 14_000).outcome, .clear)
        let inSlab = ground(13_000, bottom: 12_000, top: 14_000)
        XCTAssertEqual(inSlab.outcome, .escapeAboveViaduct)
        XCTAssertEqual(inSlab.altitudeMm, 17_300)
        XCTAssertEqual(ground(17_300, bottom: 12_000, top: 14_000).outcome, .clear)
        // A deck given by its underside only is taken as thin.
        XCTAssertEqual(ground(4_000, bottom: 5_000, top: nil).altitudeMm, 8_300)
        // A deck not over the surface is no deck.
        let buried = ground(1_000, terrain: 6_000, bottom: 5_000, top: 5_500)
        XCTAssertNil(buried.gapMm)
        XCTAssertEqual(buried.altitudeMm, 9_300)
    }

    // MARK: - Rule 2, the tunnel portal

    func testTunnelPhaseBoundaries() {
        XCTAssertEqual(tunnel(45_000).phase, .outsideOpenAir)
        XCTAssertEqual(tunnel(44_999).phase, .approachingPortal)
        XCTAssertEqual(tunnel(44_999).progressPermille, 0)
        XCTAssertEqual(tunnel(0).phase, .approachingPortal)
        XCTAssertEqual(tunnel(0).progressPermille, 1_000)
        XCTAssertEqual(tunnel(0).boomPermille, 450)
        XCTAssertEqual(tunnel(0).pitchDecideg, 500)
        XCTAssertEqual(tunnel(-1).phase, .insideTunnelOverlook)
        XCTAssertEqual(tunnel(10, inside: true).phase, .insideTunnelOverlook)
        XCTAssertEqual(tunnel(35_000, ahead: false).phase, .outsideOpenAir)
        XCTAssertEqual(tunnel(34_999, ahead: false).phase, .exitingPortal)
        XCTAssertEqual(tunnel(0, ahead: false).boomPermille, 450)
        XCTAssertEqual(tunnel(40_000, ahead: false).phase, .outsideOpenAir)
        XCTAssertEqual(tunnel(40_000, ahead: true).phase, .approachingPortal)
        let open = tunnel(100_000)
        XCTAssertEqual(open.boomPermille, 1_000)
        XCTAssertEqual(open.pitchDecideg, 300)
        XCTAssertNil(open.minAltitudeMm)
    }

    func testInsideTunnelOverlookBase() {
        let ridge = tunnel(-500, inside: true, track: 120_000, ridge: 310_000, pitch: 300)
        XCTAssertEqual(ridge.overlookBase, .ridge)
        XCTAssertEqual(ridge.minAltitudeMm, 322_000)
        XCTAssertEqual(ridge.pitchDecideg, 750)
        let none = tunnel(-500, inside: true, track: 85_000, ridge: nil)
        XCTAssertEqual(none.overlookBase, .track)
        XCTAssertEqual(none.minAltitudeMm, 97_000)
        let lower = tunnel(-500, inside: true, track: 85_000, ridge: 80_000)
        XCTAssertEqual(lower.overlookBase, .track)
        XCTAssertEqual(lower.minAltitudeMm, 97_000)
        let level = tunnel(-500, inside: true, track: 85_000, ridge: 85_000)
        XCTAssertEqual(level.overlookBase, .ridge)
        XCTAssertEqual(level.minAltitudeMm, 97_000)
        XCTAssertEqual(tunnel(-500, inside: true, pitch: 820).pitchDecideg, 820)
    }

    // MARK: - Rule 3, the boom pullback

    func testBoomPullbackBoundaries() {
        let free = boom(60_000, obstacle: nil)
        XCTAssertFalse(free.pullbackTriggered)
        XCTAssertEqual(free.boomMm, 60_000)
        XCTAssertFalse(boom(60_000, obstacle: 61_500).pullbackTriggered)
        let just = boom(60_000, obstacle: 61_499)
        XCTAssertTrue(just.pullbackTriggered)
        XCTAssertEqual(just.pullbackDeltaMm, 1)
        let ordinary = boom(60_000, obstacle: 30_000, pitch: 350)
        XCTAssertEqual(ordinary.boomMm, 28_500)
        XCTAssertFalse(ordinary.elevatePitchOverride)
        XCTAssertEqual(ordinary.pitchDecideg, 350)
    }

    func testCanyonPitchOverrideBoundary() {
        let edge = boom(40_000, obstacle: 7_500)
        XCTAssertEqual(edge.boomMm, 6_000)
        XCTAssertFalse(edge.elevatePitchOverride)
        let canyon = boom(40_000, obstacle: 7_499)
        XCTAssertEqual(canyon.boomMm, 6_000)
        XCTAssertTrue(canyon.elevatePitchOverride)
        XCTAssertEqual(canyon.pitchDecideg, 420)
        XCTAssertEqual(canyon.pullbackDeltaMm, 34_000)
        XCTAssertEqual(boom(40_000, obstacle: 0, pitch: 600).pitchDecideg, 600)
        XCTAssertTrue(boom(40_000, obstacle: -2_000).elevatePitchOverride)
    }

    // MARK: - Rule 4, damping and the yaw rate limit

    func testShortestYawDeltaAcrossNorth() {
        XCTAssertEqual(Engine.shortestYawDelta(from: 3_550, to: 50), 100)
        XCTAssertEqual(Engine.shortestYawDelta(from: 50, to: 3_550), -100)
        XCTAssertEqual(Engine.shortestYawDelta(from: 0, to: 1_800), 1_800)
        XCTAssertEqual(Engine.shortestYawDelta(from: 1_800, to: 0), 1_800)
        XCTAssertEqual(Engine.shortestYawDelta(from: 0, to: 1_801), -1_799)
        XCTAssertEqual(Engine.shortestYawDelta(from: 0, to: 3_600), 0)
        XCTAssertEqual(Engine.normalizeYaw(-1), 3_599)
        XCTAssertEqual(Engine.normalizeYaw(7_210), 10)
        let crossing = damp(yaw: 3_595, targetYaw: 20)
        XCTAssertEqual(crossing.yawDeltaDecideg, 25)
        XCTAssertEqual(crossing.yawStepDecideg, 1)
        XCTAssertEqual(crossing.yawDecideg, 3_596)
        let back = damp(yaw: 5, targetYaw: 3_400)
        XCTAssertEqual(back.yawDeltaDecideg, -205)
        XCTAssertEqual(back.yawStepDecideg, -13)
        XCTAssertEqual(back.yawDecideg, 3_592)
    }

    func testYawRateLimitPerStep() {
        XCTAssertEqual(Engine.maxYawStep(dtMs: 16), 14)
        XCTAssertEqual(Engine.maxYawStep(dtMs: 8), 7)
        XCTAssertEqual(Engine.maxYawStep(dtMs: 33), 29)
        XCTAssertEqual(Engine.maxYawStep(dtMs: 1), 0)
        XCTAssertEqual(Engine.maxYawStep(dtMs: 500), 90)
        XCTAssertEqual(Engine.clampDt(0), 1)
        XCTAssertEqual(Engine.clampDt(250), 100)
        XCTAssertEqual(Engine.alphaPermille(dtMs: 16, gainPermille: 4_000), 64)
        XCTAssertEqual(Engine.alphaPermille(dtMs: 100, gainPermille: 20_000), 1_000)
        XCTAssertEqual(damp(dt: 1, yaw: 0, targetYaw: 900).yawDecideg, 0)
    }

    func testHalfTurnReversalNeverPassesTheRate() {
        var yaw = 0
        var elapsed = 0
        var frames = 0
        while yaw != 1_800, frames < 10_000 {
            let r = damp(mode: .cabOverlook, dt: 16, yaw: yaw, targetYaw: 1_800)
            XCTAssertLessThanOrEqual(abs(r.yawStepDecideg) * Spec.msPerSecond, Spec.maxYawRateDecidegPerSec * 16)
            XCTAssertGreaterThanOrEqual(r.yawStepDecideg, 0, "a half turn goes the positive way")
            yaw = r.yawDecideg
            elapsed += 16
            frames += 1
        }
        XCTAssertEqual(yaw, 1_800)
        XCTAssertGreaterThanOrEqual(elapsed * Spec.maxYawRateDecidegPerSec, 1_800 * Spec.msPerSecond,
                                    "180° at 90°/s takes at least 2 s")
    }

    func testTargetJumpBoundaries() {
        XCTAssertEqual(Engine.classifyJump(dxMm: 500_000, dyMm: 0, dzMm: 0), .continuousDamp)
        XCTAssertEqual(Engine.classifyJump(dxMm: 500_001, dyMm: 0, dzMm: 0), .glideTransition)
        XCTAssertEqual(Engine.classifyJump(dxMm: 300_000, dyMm: 400_000, dzMm: 0), .continuousDamp)
        XCTAssertEqual(Engine.classifyJump(dxMm: 300_000, dyMm: 400_001, dzMm: 0), .glideTransition)
        XCTAssertEqual(Engine.classifyJump(dxMm: -5_000_000, dyMm: 0, dzMm: 0), .glideTransition)
        XCTAssertEqual(Engine.classifyJump(dxMm: 0, dyMm: -5_000_001, dzMm: 0), .cutWithFade)
        XCTAssertEqual(Engine.classifyJump(dxMm: 4_000_000, dyMm: 4_000_000, dzMm: 0), .cutWithFade)
        XCTAssertEqual(Engine.classifyJump(dxMm: Int.max / 2, dyMm: Int.max / 2, dzMm: Int.max / 2), .cutWithFade)
        let cut = damp(focus: (0, 0, 0), yaw: 900, target: (30_000_000, 12_000_000, 25_000), targetYaw: 2_250)
        XCTAssertEqual(cut.transition, .cutWithFade)
        XCTAssertEqual(cut.fadeMs, 400)
        XCTAssertEqual(cut.yawDecideg, 2_250)
        XCTAssertEqual([cut.focusXMm, cut.focusYMm, cut.focusZMm], [30_000_000, 12_000_000, 25_000])
        let glide = damp(dt: 16, target: (600_000, 0, 0))
        XCTAssertEqual(glide.transition, .glideTransition)
        XCTAssertEqual(glide.alphaPermille, 40)
        XCTAssertEqual(glide.fadeMs, 0)
    }

    func testDampingReachesItsTargetExactly() {
        XCTAssertEqual(Engine.dampedStep(3, alphaPermille: 64), 1)
        XCTAssertEqual(Engine.dampedStep(-3, alphaPermille: 64), -1)
        XCTAssertEqual(Engine.dampedStep(0, alphaPermille: 64), 0)
        XCTAssertEqual(Engine.dampedStep(-1_000, alphaPermille: 64), -64)
        var focus = (0, 0, 0)
        let target = (12_345, -6_789, 250)
        var frames = 0
        while focus != target, frames < 10_000 {
            let r = damp(focus: focus, target: target)
            XCTAssertEqual(r.transition, .continuousDamp)
            focus = (r.focusXMm, r.focusYMm, r.focusZMm)
            frames += 1
        }
        XCTAssertTrue(focus == target)
        XCTAssertLessThan(frames, 400)
        let still = damp(focus: (5, 5, 5), yaw: 100, target: (5, 5, 5), targetYaw: 100)
        XCTAssertEqual([still.focusXMm, still.focusYMm, still.focusZMm, still.yawDecideg], [5, 5, 5, 100])
        XCTAssertFalse(still.yawClamped)
    }

    func testModesHaveTheirGains() {
        XCTAssertEqual(damp(mode: .freeOrbit, target: (1_000, 0, 0)).alphaPermille, 96)
        XCTAssertEqual(damp(mode: .trainFollow, target: (1_000, 0, 0)).alphaPermille, 64)
        XCTAssertEqual(damp(mode: .cabOverlook, target: (1_000, 0, 0)).alphaPermille, 128)
        XCTAssertEqual(damp(mode: .trainFollow, dt: 8, target: (1_000, 0, 0)).alphaPermille, 32)
    }

    // MARK: - The sixteen worked cases

    func testWorkedCasesMatchTheRegistryWordForWord() {
        XCTAssertEqual(Engine.mismatches(), [])
        XCTAssertEqual(Engine.allLines(), Spec.cases.map(\.expectedLine))
        for item in Spec.cases {
            XCTAssertTrue(item.expectedLine.hasPrefix(item.id + " "), item.id)
        }
    }

    func testWorkedCasesMatchTheDecisionWordForWord() throws {
        let url = Self.root.appendingPathComponent("docs/decisions/1514.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("### 1514. "))
        var inside = false
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                inside.toggle()
                continue
            }
            if inside, line.count > 4, line.hasPrefix("V"), line.dropFirst(3).hasPrefix(" ") {
                lines.append(line)
            }
        }
        XCTAssertEqual(lines, Engine.allLines())
        for constant in Spec.pendingConstants {
            XCTAssertTrue(text.contains("`\(constant.name)`"), "the decision does not list \(constant.name)")
        }
    }

    func testAuditScriptSitsBesideTheDecision() throws {
        let url = Self.root.appendingPathComponent("tools/map3d-preview/camera_follow_clipping_audit.py")
        let text = try String(contentsOf: url, encoding: .utf8)
        for constant in Spec.constants {
            XCTAssertTrue(text.contains("\"\(constant.name)\": "), "the audit does not know \(constant.name)")
        }
    }

    // MARK: - Determinism and Codable

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(Engine.allLines(), Engine.allLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Spec.cases)
        XCTAssertEqual(try JSONDecoder().decode([Map3DCameraClipCase].self, from: data), Spec.cases)
        XCTAssertEqual(try encoder.encode(Spec.cases), data)
        let scenarios = try JSONDecoder().decode([Map3DCameraClipScenario].self, from: encoder.encode(Spec.scenarios))
        XCTAssertEqual(scenarios, Spec.scenarios)
        let constants = try JSONDecoder().decode([Map3DCameraClipConstant].self, from: encoder.encode(Spec.constants))
        XCTAssertEqual(constants, Spec.constants)
        let result = Engine.step(.init(mode: .trainFollow, dtMs: 16, focusXMm: 0, focusYMm: 0, focusZMm: 0, yawDecideg: 0,
                                       targetXMm: 10, targetYMm: 0, targetZMm: 0, targetYawDecideg: 10))
        XCTAssertEqual(try JSONDecoder().decode(Map3DCameraDampingResult.self, from: encoder.encode(result)), result)
    }
}
