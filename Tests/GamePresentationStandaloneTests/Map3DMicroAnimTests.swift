@testable import GamePresentation
import XCTest

/// Phase 4a (docs/research/MAP3D_TRAIN_FIRST_TIERING_PERF_ANIM_SPEC_2026-12-03.md §3):
/// deterministic tests for rigid-body micro-animation modes (.spin, .swing, .bob, .slide),
/// carrier composition, deterministic phase staggering, and Map3DMicroAnim guardrails.
final class Map3DMicroAnimTests: XCTestCase {
    private func assertClose(_ a: Map3DPoint, _ b: Map3DPoint, accuracy: Float = 1e-3, _ message: String = "", line: UInt = #line) {
        XCTAssertLessThan((a - b).length, accuracy, "\(message) \(a) vs \(b)", line: line)
    }

    private func makeModel(_ name: String, triangles: Int) -> Map3DModelPack.Model {
        let vertex = Map3DVertex(Map3DPoint(0, 0, 0), normal: Map3DPoint(0, 1, 0), color: 0xFFFF_FFFF)
        return Map3DModelPack.Model(
            name: name,
            vertices: Array(repeating: vertex, count: max(triangles, 1) * 3),
            minimum: Map3DPoint(-1, 0, -1),
            maximum: Map3DPoint(1, 2, 1)
        )
    }

    private func makePack(_ specs: [(name: String, nearTris: Int, farTris: Int)]) -> Map3DModelPack {
        Map3DModelPack(models: specs.flatMap { [makeModel($0.name, triangles: $0.nearTris), makeModel($0.name + "-far", triangles: $0.farTris)] })
    }

    private func makePart(
        _ name: String,
        pivot: (east: Float, north: Float, up: Float) = (0, 0, 0),
        motion: Map3DTurningPart.Motion,
        carrier: Int? = nil,
        category: Map3DTurningPart.Category = .scenery,
        staggerPhase: Bool = false,
        phaseOffset: Float? = nil
    ) -> Map3DTurningPart {
        Map3DTurningPart(
            name: name, palette: [], encoded: [:], pivot: pivot, motion: motion,
            carrier: carrier, category: category, staggerPhase: staggerPhase, phaseOffset: phaseOffset
        )
    }

    private func makeLandmark(_ id: String, parts: [Map3DTurningPart]) -> Map3DLandmarkRegistration {
        Map3DLandmarkRegistration(
            id: id, map: "taiwan", latitude: 0, longitude: 0, palette: [], encoded: [:],
            size: (10, 10, 10), turning: parts
        )
    }

    // MARK: - Rigid motion modes

    func testSwingSineAndSmoothDwellAndStillPose() {
        let sine = makePart(
            "pendulum",
            motion: .swing(axis: .vertical, amplitudeRadians: .pi / 4, centerRadians: .pi / 6, periodSeconds: 8, easing: .sine)
        )
        XCTAssertEqual(sine.angle(at: 0, still: false), .pi / 6, accuracy: 1e-5)
        XCTAssertEqual(sine.angle(at: 2, still: false), .pi / 6 + .pi / 4, accuracy: 1e-5)
        XCTAssertEqual(sine.angle(at: 6, still: false), .pi / 6 - .pi / 4, accuracy: 1e-5)
        XCTAssertEqual(sine.angle(at: 2, still: true), .pi / 6, accuracy: 1e-5, "still holds centerRadians")

        // SmoothDwell with d = 0.25: move = 0.25 -> u in [0, 0.25) ramps -1..+1, [0.25, 0.5) holds +1, [0.5, 0.75) ramps +1..-1, [0.75, 1) holds -1.
        let crane = makePart(
            "crane-jib",
            motion: .swing(axis: .vertical, amplitudeRadians: 0.5, centerRadians: 0, periodSeconds: 10, easing: .smoothDwell(dwellFraction: 0.25))
        )
        XCTAssertEqual(crane.angle(at: 0, still: false), -0.5, accuracy: 1e-5)
        XCTAssertEqual(crane.angle(at: 2.5, still: false), 0.5, accuracy: 1e-5)
        XCTAssertEqual(crane.angle(at: 4.0, still: false), 0.5, accuracy: 1e-5, "dwells at upper extreme")
        XCTAssertEqual(crane.angle(at: 7.5, still: false), -0.5, accuracy: 1e-5)
        XCTAssertEqual(crane.angle(at: 9.0, still: false), -0.5, accuracy: 1e-5, "dwells at lower extreme")
        let still = crane.localTransform(at: 4.0, still: true)
        XCTAssertEqual(still.turn, .none)
        XCTAssertEqual(still.offset.0, 0)
        XCTAssertEqual(still.offset.1, 0)
        XCTAssertEqual(still.offset.2, 0)
    }

    func testBobHeaveAndQuadratureTilt() {
        let boat = makePart(
            "harbor-boat",
            motion: .bob(amplitudeMetres: 0.2, periodSeconds: 4, tiltAxis: .horizontal(facing: 0), tiltRadians: 0.1)
        )
        // t = 0: sin(0) = 0 heave, cos(0) = 1 max tilt
        let t0 = boat.localTransform(at: 0, still: false)
        XCTAssertEqual(t0.offset.2, 0, accuracy: 1e-5)
        XCTAssertEqual(boat.angle(at: 0, still: false), 0.1, accuracy: 1e-5)
        // t = 1 (quarter period): sin(pi/2) = +1 heave, cos(pi/2) = 0 tilt
        let t1 = boat.localTransform(at: 1, still: false)
        XCTAssertEqual(t1.offset.2, 0.2, accuracy: 1e-5)
        XCTAssertEqual(boat.angle(at: 1, still: false), 0, accuracy: 1e-5)
        // t = 3 (three-quarter period): -amplitude heave
        let t3 = boat.localTransform(at: 3, still: false)
        XCTAssertEqual(t3.offset.2, -0.2, accuracy: 1e-5)
        // Reduce Motion: exact zero heave and identity rotation
        let still = boat.localTransform(at: 1, still: true)
        XCTAssertEqual(still.turn, .none)
        XCTAssertEqual(still.offset.2, 0)
    }

    func testSlideDirectionDwellAndZeroLengthFallback() {
        let lift = makePart(
            "obs-cabin",
            motion: .slide(direction: .up, travelMetres: 40, periodSeconds: 20, dwellFraction: 0.2)
        )
        // d = 0.2 -> move = 0.3 (6 s up, 4 s dwell at top, 6 s down, 4 s dwell at bottom)
        let start = lift.localTransform(at: 0, still: false)
        XCTAssertEqual(start.offset.2, 0, accuracy: 1e-4)
        XCTAssertEqual(start.turn, .none)
        let midUp = lift.localTransform(at: 3, still: false)
        XCTAssertEqual(midUp.offset.2, 20, accuracy: 1e-3, "smoothstep(0.5) == 0.5")
        let topDwell1 = lift.localTransform(at: 6, still: false)
        let topDwell2 = lift.localTransform(at: 9.5, still: false)
        XCTAssertEqual(topDwell1.offset.2, 40, accuracy: 1e-4)
        XCTAssertEqual(topDwell2.offset.2, 40, accuracy: 1e-4)
        let bottomDwell = lift.localTransform(at: 18, still: false)
        XCTAssertEqual(bottomDwell.offset.2, 0, accuracy: 1e-4)
        XCTAssertEqual(lift.localTransform(at: 8, still: true).offset.2, 0)

        // Diagonal direction is normalized; zero vector falls back to +up.
        let diag = Map3DTurningPart.Direction(east: 3, north: 4, up: 0).normalized
        XCTAssertEqual(diag.0, 0.6, accuracy: 1e-5)
        XCTAssertEqual(diag.1, 0.8, accuracy: 1e-5)
        XCTAssertEqual(diag.2, 0, accuracy: 1e-5)
        let fallback = Map3DTurningPart.Direction(east: 0, north: 0, up: 0).normalized
        XCTAssertEqual(fallback.2, 1, accuracy: 1e-5)
    }

    func testCarrierCompositionWithSlideAndSwing() {
        // Carrier 0: crane jib swings +90° (east -> north) at t = 2 s (quarter period of 8 s).
        // Child 1: trolley starts 6 m east of jib pivot and slides another +4 m east along the jib (total 10 m along jib).
        // After carrier swings +90° about vertical, the trolley stands 10 m north of the jib pivot (scene z = foot.z - 10).
        let gantry = makeLandmark("gantry", parts: [
            makePart("jib", pivot: (0, 0, 12), motion: .swing(axis: .vertical, amplitudeRadians: .pi / 2, periodSeconds: 8, easing: .sine)),
            makePart("trolley", pivot: (6, 0, 11), motion: .slide(direction: .east, travelMetres: 4, periodSeconds: 8, dwellFraction: 0.25), carrier: 0),
        ])
        let foot = Map3DPoint(50, 2, 100)
        // At t = 2 (u = 0.25): jib angle = +pi/2; trolley move = 0.25 so reciprocate(0.25) = 1 -> +4 m east -> 10 m east before swing -> 10 m north after swing.
        let pose = Map3DTurningRides.pose(of: 1, in: gantry, foot: foot, second: 2, still: false)
        assertClose(pose.point, Map3DPoint(50, 13, 90), "north maps to scene -z")
        let forward = pose.turn.applied(to: (1, 0, 0))
        assertClose(Map3DPoint(forward.0, forward.1, forward.2), Map3DPoint(0, 1, 0))

        // Still pose puts trolley at its canonical pivot (6 m east, 11 m up).
        let still = Map3DTurningRides.pose(of: 1, in: gantry, foot: foot, second: 2, still: true)
        assertClose(still.point, Map3DPoint(56, 13, 100))
        XCTAssertEqual(still.turn, .none)
    }

    func testSlidingCarrierMovesCarriedChild() {
        // Carrier 0 slides +10 m east; child 1 bobs +1 m up on top of it.
        let bridge = makeLandmark("freight-gantry", parts: [
            makePart("bridge", pivot: (0, 0, 10), motion: .slide(direction: .east, travelMetres: 10, periodSeconds: 4, dwellFraction: 0.25)),
            makePart("hook", pivot: (0, 0, 6), motion: .bob(amplitudeMetres: 1, periodSeconds: 4), carrier: 0),
        ])
        let foot = Map3DPoint(0, 0, 0)
        // At t = 1 (u = 0.25): bridge is at +10 m east, hook is at +1 m up.
        let pose = Map3DTurningRides.pose(of: 1, in: bridge, foot: foot, second: 1, still: false)
        assertClose(pose.point, Map3DPoint(10, 7, 0))
    }

    // MARK: - Deterministic phase staggering

    func testPhaseOffsetIsDeterministicAndStaggersPlacements() {
        let a = Map3DPoint(120.4, 0, -85.2)
        let b = Map3DPoint(180.4, 0, -85.2)
        let pA1 = Map3DMicroAnim.phaseOffset(foot: a, partIndex: 0)
        let pA2 = Map3DMicroAnim.phaseOffset(foot: a, partIndex: 0)
        let pB = Map3DMicroAnim.phaseOffset(foot: b, partIndex: 0)
        let pPart1 = Map3DMicroAnim.phaseOffset(foot: a, partIndex: 1)

        XCTAssertEqual(pA1, pA2, "same coordinates & index must always hash identically")
        XCTAssertGreaterThanOrEqual(pA1, 0)
        XCTAssertLessThan(pA1, 1)
        XCTAssertNotEqual(pA1, pB, "different map placements stagger their phase")
        XCTAssertNotEqual(pA1, pPart1, "different part indices stagger their phase")

        // Negative coordinates stay in [0, 1) without trapping.
        let neg = Map3DMicroAnim.phaseOffset(foot: Map3DPoint(-42_500, 10, -99_100), partIndex: 3)
        XCTAssertGreaterThanOrEqual(neg, 0)
        XCTAssertLessThan(neg, 1)
    }

    func testLegacyInitializerKeepsExactDecision1110Defaults() {
        let legacy = Map3DTurningPart(name: "carousel", palette: [], encoded: [:], pivot: (0, 0, 1), axis: .vertical, secondsPerTurn: 18)
        XCTAssertEqual(legacy.category, .landmark)
        XCTAssertFalse(legacy.staggerPhase)
        XCTAssertNil(legacy.phaseOffset)
        XCTAssertEqual(legacy.motion, .spin(axis: .vertical, secondsPerTurn: 18))
        XCTAssertEqual(legacy.secondsPerTurn, 18)
    }

    // MARK: - Quality / thermal / Low Power / Reduce Motion guardrails

    func testBudgetGuardrailMatrix() {
        // Reduce Motion, quality.off, tier nil, and critical heat always freeze everything.
        XCTAssertEqual(Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .higher, reduceMotion: true), .off)
        XCTAssertEqual(Map3DMicroAnim.budget(quality: .off, lowPower: false, heat: .nominal, tier: .higher), .off)
        XCTAssertEqual(Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: nil), .off)
        XCTAssertEqual(Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .critical, tier: .higher), .off)

        // Saving, Low Power, serious heat, and lower+overBudget drop to railwayOnly.
        for b in [
            Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher),
            Map3DMicroAnim.budget(quality: .automatic, lowPower: true, heat: .nominal, tier: .higher),
            Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .serious, tier: .higher),
            Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .lower, overBudget: true),
        ] {
            XCTAssertEqual(b.mode, .railwayOnly)
            XCTAssertEqual(b.maxActiveParts, 16)
            XCTAssertEqual(b.maxTriangles, 4_000)
            XCTAssertTrue(b.allowsMotion(of: .railwayFunctional))
            XCTAssertFalse(b.allowsMotion(of: .landmark))
            XCTAssertFalse(b.allowsMotion(of: .scenery))
        }

        // Tier budgets under nominal / fair / overBudget.
        let lower = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .lower)
        XCTAssertEqual(lower, Map3DMicroAnim.Budget(mode: .reduced, maxActiveParts: 24, maxTriangles: 8_000, reachScale: 0.70))

        let stdFull = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .standard)
        XCTAssertEqual(stdFull, Map3DMicroAnim.Budget(mode: .full, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 1.0))

        let stdFair = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .fair, tier: .standard)
        XCTAssertEqual(stdFair, Map3DMicroAnim.Budget(mode: .reduced, maxActiveParts: 32, maxTriangles: 12_000, reachScale: 0.75))

        let highFull = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .fair, tier: .higher)
        XCTAssertEqual(highFull, Map3DMicroAnim.Budget(mode: .full, maxActiveParts: 120, maxTriangles: 48_000, reachScale: 1.0))

        let highOver = Map3DMicroAnim.budget(quality: .automatic, lowPower: false, heat: .nominal, tier: .higher, overBudget: true)
        XCTAssertEqual(highOver, Map3DMicroAnim.Budget(mode: .reduced, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 0.85))
    }

    // MARK: - Priority culling, atomic budget caps & shared instancing

    func testBudgetPrioritizesRailwayFunctionalAndNearestAndEnforcesAtomicAssemblyCap() {
        let pack = makePack([
            ("crossing-boom", nearTris: 60, farTris: 30),
            ("wind-rotor", nearTris: 120, farTris: 48),
            ("big-wheel-ring", nearTris: 300, farTris: 120),
            ("big-wheel-cab", nearTris: 80, farTris: 40),
        ])
        let crossing = makeLandmark("crossing", parts: [
            makePart("crossing-boom", motion: .swing(axis: .horizontal(facing: 0), amplitudeRadians: 0.7, periodSeconds: 4), category: .railwayFunctional),
        ])
        let turbine = makeLandmark("turbine", parts: [
            makePart("wind-rotor", motion: .spin(axis: .horizontal(facing: 90), secondsPerTurn: 6), category: .scenery, staggerPhase: true),
        ])
        // 3-part assembly (1 ring + 2 cabs = 460 near tris)
        let wheel = makeLandmark("wheel", parts: [
            makePart("big-wheel-ring", pivot: (0, 0, 20), motion: .spin(axis: .horizontal(facing: 0), secondsPerTurn: 60), category: .landmark),
            makePart("big-wheel-cab", pivot: (0, 0, 35), motion: .spin(axis: .horizontal(facing: 0), secondsPerTurn: -60), carrier: 0, category: .landmark),
            makePart("big-wheel-cab", pivot: (0, 0, 5), motion: .spin(axis: .horizontal(facing: 0), secondsPerTurn: -60), carrier: 0, category: .landmark),
        ])
        let registry = [crossing.id: crossing, turbine.id: turbine, wheel.id: wheel]

        let rides = Map3DTurningRides(placements: [
            // Far scenery (> 1,200 m): culled completely
            .init(landmark: "turbine", foot: Map3DPoint(1_500, 0, 0)),
            // Mid scenery (800 m, between 600 m animReach and 1,200 m farReach): drawn static (far model)
            .init(landmark: "turbine", foot: Map3DPoint(800, 0, 0)),
            // Near scenery (100 m)
            .init(landmark: "turbine", foot: Map3DPoint(100, 0, 0)),
            // Near scenery (250 m) — same model, staggered phase
            .init(landmark: "turbine", foot: Map3DPoint(250, 0, 0)),
            // Landmark wheel (200 m, 3 parts = 460 tris)
            .init(landmark: "wheel", foot: Map3DPoint(200, 0, 0)),
            // Railway functional crossing (300 m, farther than wheel/turbines but higher category priority!)
            .init(landmark: "crossing", foot: Map3DPoint(300, 0, 0)),
        ])

        // Case 1: Tight budget allowing only 3 parts / 400 tris -> crossing (1 part, 60 tris) animates;
        // wheel (3 parts, 460 tris) would exceed BOTH part cap and triangle cap so the whole assembly stays static atomically;
        // then the two near turbines (120 tris each = 240 tris, 2 parts) fit in the remaining budget and animate!
        let tight = Map3DMicroAnim.Budget(mode: .reduced, maxActiveParts: 3, maxTriangles: 400, reachScale: 1.0)
        var frame = Map3DTrains.Frame()
        let usage = rides.add(to: &frame, pack: pack, eye: .zero, second: 1.5, budget: tight, registry: registry)

        XCTAssertEqual(usage.culledParts, 1, "turbine at 1,500 m culled")
        XCTAssertEqual(usage.activeParts, 3, "crossing + 2 near turbines")
        XCTAssertEqual(usage.activeTriangles, 60 + 120 + 120)
        XCTAssertEqual(usage.staticParts, 4, "3-part wheel frozen atomically + 1 mid-range turbine")
        XCTAssertEqual(usage.instancesAdded, 7)
        XCTAssertEqual(frame.instances.count, 7)

        // All near wind turbines share one model index (1 Draw Call once sorted by Map3DMetalView) yet differ in transform due to staggerPhase.
        let rotorNearIndex = pack.index(of: "wind-rotor")
        let nearRotors = frame.instances.filter { $0.model == rotorNearIndex }
        XCTAssertEqual(nearRotors.count, 2)
        XCTAssertNotEqual(Array(nearRotors[0].transform.prefix(12)), Array(nearRotors[1].transform.prefix(12)),
                          "staggered wind turbines have distinct rotation matrices")

        // Case 2: railwayOnly mode animates ONLY the crossing; wheel & all turbines stay static.
        let saving = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher)
        var savingFrame = Map3DTrains.Frame()
        let savingUsage = rides.add(to: &savingFrame, pack: pack, eye: .zero, second: 1.5, budget: saving, registry: registry)
        XCTAssertEqual(savingUsage.activeParts, 1)
        XCTAssertEqual(savingUsage.activeTriangles, 60)
        XCTAssertEqual(savingUsage.staticParts, 6)

        // Case 3: Reduce Motion (.off) freezes everything (0 activeParts) while still emitting rest-pose instances within farReach.
        var stillFrame = Map3DTrains.Frame()
        let stillUsage = rides.add(to: &stillFrame, pack: pack, eye: .zero, second: 1.5, budget: .off, registry: registry)
        XCTAssertEqual(stillUsage.activeParts, 0)
        XCTAssertEqual(stillUsage.activeTriangles, 0)
        XCTAssertEqual(stillUsage.staticParts, 7)
        XCTAssertEqual(stillUsage.culledParts, 1)
    }

    func testMotionBudgetAccountingDeductsActiveMicroAnimTriangles() {
        let base = Map3DMotionBudget(tier: .standard, trainTriangles: 420_000)
        let usage = Map3DMicroAnim.FrameUsage(activeParts: 64, activeTriangles: 24_000)
        let accounted = Map3DMicroAnim.account(usage, in: base)
        XCTAssertEqual(accounted.signalTriangles, base.signalTriangles + 24_000)
        XCTAssertLessThanOrEqual(accounted.limits().vehicles, base.limits().vehicles)
    }

    func testNonFiniteInputsAndInvalidCarrierDoNotTrap() {
        XCTAssertEqual(Map3DMicroAnim.phaseOffset(foot: Map3DPoint(.nan, 0, .infinity), partIndex: 0), 0)
        XCTAssertEqual(Map3DTurningPart.unitPhase(at: .nan, period: 4, phase: 0), 0)
        XCTAssertEqual(Map3DTurningPart.unitPhase(at: 2, period: .infinity, phase: 0), 0)
        let badDir = Map3DTurningPart.Direction(east: .nan, north: 0, up: 0).normalized
        XCTAssertEqual(badDir.2, 1, accuracy: 1e-5)

        // Forward/self carrier reference (carrier >= index) is safely ignored.
        let safe = makeLandmark("safe", parts: [
            makePart("p0", pivot: (1, 2, 3), motion: .spin(axis: .vertical, secondsPerTurn: 10), carrier: 0),
        ])
        let pose = Map3DTurningRides.pose(of: 0, in: safe, foot: .zero, second: 2.5, still: false)
        assertClose(pose.point, Map3DPoint(1, 3, -2))
    }
}
