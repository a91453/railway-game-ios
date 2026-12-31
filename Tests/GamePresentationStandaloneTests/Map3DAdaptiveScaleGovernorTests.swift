import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2311: the pixels a point held to what the GPU keeps up with,
/// the warm-up before the first scene, and what is let go of once uploaded.
final class Map3DAdaptiveScaleGovernorTests: XCTestCase {
    private typealias Governor = Map3DAdaptiveScaleGovernor

    /// A device drawing frames one after another.
    private struct Device {
        var governor = Governor()
        var time = 100.0
        /// Every change: when, and to what.
        var changes: [(time: Double, scale: Double)] = []

        /// An iPhone's 3× screen, two by two as decision 1893 has it.
        init(ceiling: Double = 3, cap: Double = 2, heat: Map3DQuality.Heat = .nominal) {
            governor.bound(ceiling: ceiling, cap: cap, heat: heat)
        }

        /// Frames at `rate` for `seconds`, the GPU's time asked of the scale drawn.
        mutating func draw(_ seconds: Double, rate: Double = 60, aim: Double? = 60, gpu: (Double) -> Double) {
            let end = time + seconds
            while time < end - 1e-9 {
                time += 1 / rate
                if governor.note(frameMilliseconds: 1_000 / rate, gpuMilliseconds: gpu(governor.scale), aim: aim, at: time) {
                    changes.append((time, governor.scale))
                }
            }
        }

        mutating func draw(_ seconds: Double, rate: Double = 60, aim: Double? = 60, gpu: Double) {
            draw(seconds, rate: rate, aim: aim) { _ in gpu }
        }

        /// Past the rest at the start, right up to the first window.
        mutating func settle(rate: Double = 60, aim: Double = 60) { draw(Governor.cooldownSeconds, rate: rate, aim: aim, gpu: 8) }
    }

    /// `fixed` milliseconds and the rest with the pixels, `atTwo` in all at 2×.
    private func load(fixed: Double, atTwo: Double) -> (Double) -> Double {
        { fixed + (atTwo - fixed) * $0 * $0 / 4 }
    }

    // MARK: - The bounds

    func testItStartsAtWhatTheOtherRulesAllow() {
        var governor = Governor()
        governor.bound(ceiling: 3, cap: 2, heat: .nominal)
        XCTAssertEqual(governor.scale, 2)
        governor.bound(ceiling: 3, cap: 3, heat: .nominal)
        XCTAssertEqual(governor.scale, 3)
        // A hot phone's cap, and an iPad's by its area (decision 460).
        governor.bound(ceiling: 3, cap: Map3DThermalPacer.hotScale, heat: .serious)
        XCTAssertEqual(governor.scale, 1.5)
        let pad = Map3DDrawScale.scale(display: 2, lowered: true, points: 1_366 * 1_024)
        governor.bound(ceiling: 2, cap: pad, heat: .nominal)
        XCTAssertEqual(governor.scale, pad)
        // Nonsense changes nothing.
        governor.bound(ceiling: .nan, cap: 2, heat: .nominal)
        governor.bound(ceiling: 3, cap: 0, heat: .nominal)
        XCTAssertEqual(governor.scale, pad)
    }

    func testTheFloorIsHalfTheScreensOwnAndNeverUnderOne() {
        for (ceiling, cap, floor) in [(3.0, 3.0, 1.5), (3, 2, 1.5), (2, 2, 1), (1.5, 1.5, 1), (1, 1, 1), (3, 1.5, 1.5), (3, 1.2, 1.2)] {
            var device = Device(ceiling: ceiling, cap: cap)
            XCTAssertEqual(device.governor.floor, floor, "\(ceiling), \(cap)")
            // However slow, however long.
            device.draw(30, rate: 20, gpu: 45)
            XCTAssertEqual(device.governor.scale, floor, "\(ceiling), \(cap)")
        }
    }

    // MARK: - The window

    func testNothingIsJudgedBeforeTheRestAndOneWholeWindow() {
        var device = Device()
        device.draw(Governor.cooldownSeconds + Governor.windowSeconds - 0.05, gpu: 14)
        XCTAssertTrue(device.changes.isEmpty)
        device.draw(0.15, gpu: 14)
        XCTAssertEqual(device.changes.count, 1)
        XCTAssertEqual(device.changes[0].time - 100, Governor.cooldownSeconds + Governor.windowSeconds, accuracy: 0.05)
    }

    func testAFewSlowFramesInAWindowAreNotACut() {
        var device = Device()
        device.settle()
        // A tenth of a second of 14 ms in a window of 8 ms.
        device.draw(0.5, gpu: 8)
        device.draw(0.1, gpu: 14)
        device.draw(1.2, gpu: 8)
        XCTAssertTrue(device.changes.isEmpty)
    }

    func testAPauseIsNotAFrame() {
        var device = Device()
        device.settle()
        for _ in 0..<20 {
            device.time += 5
            XCTAssertFalse(device.governor.note(frameMilliseconds: 5_000, gpuMilliseconds: 14, aim: 60, at: device.time))
            XCTAssertFalse(device.governor.note(frameMilliseconds: 0, gpuMilliseconds: 14, aim: 60, at: device.time))
        }
        XCTAssertEqual(device.governor.scale, 2)
    }

    func testFramesHeldBackOnPurposeAreNotLookedAt() {
        var device = Device()
        device.settle()
        // A resting camera, a sheet over the map, or a picture being taken.
        device.draw(20, rate: 15, aim: nil, gpu: 14)
        XCTAssertTrue(device.changes.isEmpty)
        // Two rates are never judged as one.
        device.draw(1, rate: 30, aim: 30, gpu: 8)
        device.draw(1, rate: 60, aim: 60, gpu: 8)
        device.draw(1, rate: 30, aim: 30, gpu: 8)
        XCTAssertTrue(device.changes.isEmpty)
    }

    // MARK: - A cut

    /// 57 of 60 is the line, with the GPU's time under its budget but over
    /// what a cut aims for.
    func testACutUnder57OfSixty() {
        for (rate, cuts) in [(60.0, false), (57.5, false), (56.5, true), (40, true)] {
            var device = Device()
            device.settle()
            device.draw(1.3, rate: rate, gpu: 9.5)
            XCTAssertEqual(device.changes.count, cuts ? 1 : 0, "\(rate)")
        }
    }

    func testACutWhenTheGPUIsOverItsBudgetThoughTheFramesKeepUp() {
        for (gpu, cuts) in [(9.9, false), (10.1, true)] {
            var device = Device()
            device.settle()
            device.draw(1.3, gpu: gpu)
            XCTAssertEqual(device.changes.count, cuts ? 1 : 0, "\(gpu)")
            XCTAssertEqual(Map3DDrawScale.isOver(gpuMilliseconds: gpu, aim: 60), cuts)
        }
    }

    /// The scale is worked out once from what follows the pixels:
    /// 2 × √((8.5 − 3.3) ÷ (11 − 3.3)).
    func testACutGoesStraightToWhatFits() {
        XCTAssertEqual(Governor.fitting(scale: 2, load: 11, safe: 8.5, fixedShare: 0.3), 2 * (5.2 / 7.7).squareRoot(), accuracy: 1e-9)
        XCTAssertEqual(Governor.fitting(scale: 2, load: 40, safe: 8.5, fixedShare: 0.3), 0, "the fixed part alone is over")
        var device = Device()
        device.settle()
        device.draw(1.3, gpu: 11)
        XCTAssertEqual(device.governor.scale, 2 * (5.2 / 7.7).squareRoot(), accuracy: 1e-6)
    }

    /// Where the fixed share is as supposed, one cut is all it takes and
    /// the GPU lands on 85 % of its budget.
    func testOneCutIsEnough() {
        var device = Device()
        let gpu = load(fixed: 3.3, atTwo: 11)
        device.draw(30, gpu: gpu)
        XCTAssertEqual(device.changes.count, 1)
        XCTAssertEqual(gpu(device.governor.scale), 8.5, accuracy: 0.01)
    }

    /// More of it fixed than supposed: the first cut is short, tells so,
    /// and the next is measured by it.
    func testAChangeTellsHowMuchFollowsThePixels() {
        var device = Device()
        XCTAssertEqual(device.governor.fixedShare, Governor.firstFixedShare)
        let gpu = load(fixed: 7, atTwo: 14)
        device.draw(3.3, gpu: gpu)
        XCTAssertEqual(device.changes.count, 1)
        device.draw(3.3, gpu: gpu)
        XCTAssertGreaterThan(device.governor.fixedShare, Governor.firstFixedShare)
        XCTAssertLessThanOrEqual(device.governor.fixedShare, Governor.fixedShares.upperBound)
        // The scene grew heavier meanwhile: nothing to learn from that.
        var heavier = Device()
        heavier.draw(3.3, gpu: 11)
        heavier.draw(3.3, gpu: 13)
        XCTAssertEqual(heavier.governor.fixedShare, Governor.firstFixedShare)
    }

    /// Frames that wait for the CPU are not helped by fewer pixels.
    func testSlowFramesWithAQuickGPUKeepTheirPixels() {
        var device = Device()
        device.draw(20, rate: 40, gpu: 5)
        XCTAssertTrue(device.changes.isEmpty)
        XCTAssertEqual(device.governor.scale, 2)
    }

    func testTheFramesOwnTimeStandsInForAnUnknownGPU() {
        var device = Device()
        device.settle()
        device.draw(1.3, rate: 50, gpu: 0)
        // 20 ms a frame, 6 of them fixed, into 16.7.
        XCTAssertEqual(device.governor.scale, 2 * ((1_000.0 / 60 - 6) / 14).squareRoot(), accuracy: 1e-6)
    }

    // MARK: - A step up

    private func lowered(ceiling: Double = 3, cap: Double = 2, rate: Double = 60, aim: Double = 60) -> Device {
        var device = Device(ceiling: ceiling, cap: cap)
        device.draw(3.3, rate: rate, aim: aim, gpu: 100 / aim * 12)
        XCTAssertEqual(device.changes.count, 1)
        device.changes = []
        return device
    }

    func testTwoSteadyWindowsGiveBackOneSmallStep() {
        var device = lowered()
        let low = device.governor.scale
        // The rest, then one window: not yet.
        device.draw(Governor.cooldownSeconds + Governor.windowSeconds, gpu: 5)
        XCTAssertTrue(device.changes.isEmpty)
        device.draw(Governor.windowSeconds, gpu: 5)
        XCTAssertEqual(device.changes.count, 1)
        XCTAssertEqual(device.governor.scale, low + Governor.raiseStep, accuracy: 1e-9)
        // And so on up to what the other rules allow, never past it.
        device.draw(60, gpu: 5)
        XCTAssertEqual(device.governor.scale, 2)
        for (a, b) in zip(device.changes, device.changes.dropFirst()) {
            XCTAssertGreaterThan(b.scale, a.scale)
            XCTAssertLessThanOrEqual(b.scale - a.scale, Governor.raiseStep + 1e-9)
            XCTAssertGreaterThanOrEqual(b.time - a.time, Governor.cooldownSeconds + 2 * Governor.windowSeconds - 0.05)
        }
    }

    func testAMiddlingWindowBreaksTheRow() {
        var device = lowered()
        device.draw(Governor.cooldownSeconds, gpu: 5)
        for _ in 0..<8 {
            device.draw(Governor.windowSeconds, gpu: 5)
            // Within its budget, but with no room to spare.
            device.draw(Governor.windowSeconds, gpu: 8)
        }
        XCTAssertTrue(device.changes.isEmpty)
    }

    func testAHitchInTheWindowIsNotSteady() {
        var device = lowered()
        let low = device.governor.scale
        for _ in 0..<30 {
            device.draw(0.95, gpu: 5)
            // One frame in some sixty misses its beat: 59 of 60 are kept.
            device.time += 0.03
            device.governor.note(frameMilliseconds: 30, gpuMilliseconds: 5, aim: 60, at: device.time)
        }
        XCTAssertEqual(device.governor.scale, low)
    }

    func testNoStepUpWithoutKnowingTheGPU() {
        var device = lowered()
        let low = device.governor.scale
        device.draw(30, gpu: 0)
        XCTAssertEqual(device.governor.scale, low)
    }

    // MARK: - The rest between two changes

    func testTwoChangesAreNeverCloserThanTheRest() {
        var device = Device(ceiling: 3, cap: 3)
        // Light and heavy by turns, as badly timed as may be.
        for turn in 0..<200 { device.draw(0.7 + Double(turn % 5) * 0.6, gpu: turn % 2 == 0 ? 16 : 4) }
        XCTAssertGreaterThan(device.changes.count, 1)
        for (a, b) in zip(device.changes, device.changes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.time - a.time, Governor.cooldownSeconds + Governor.windowSeconds - 0.05)
        }
    }

    func testAnotherBoundStartsTheMeasuringAnew() {
        var device = Device(ceiling: 3, cap: 3)
        device.draw(3, gpu: 14)
        // The ride's tier changed the pixels a moment before the window filled.
        device.governor.bound(ceiling: 3, cap: 2, heat: .nominal)
        device.draw(Governor.cooldownSeconds + 1, gpu: 14)
        XCTAssertTrue(device.changes.isEmpty)
        device.draw(0.4, gpu: 14)
        XCTAssertEqual(device.changes.count, 1)
        // The same bounds told again (every layout does) change nothing.
        var same = Device()
        same.draw(3, gpu: 14)
        same.governor.bound(ceiling: 3, cap: 2, heat: .nominal)
        same.draw(0.3, gpu: 14)
        XCTAssertEqual(same.changes.count, 1)
    }

    // MARK: - A step up that did not last

    /// The GPU has room at `low` and is over at anything above it.
    private func relapsed() -> (device: Device, low: Double) {
        var device = lowered()
        let low = device.governor.scale
        device.draw(12) { $0 > low + 0.01 ? 10.5 : 7 }
        return (device, low)
    }

    func testAStepUpTakenBackIsRemembered() {
        var (device, low) = relapsed()
        XCTAssertEqual(device.changes.count, 2, "one up, one back")
        XCTAssertEqual(try XCTUnwrap(device.governor.softCap), low, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(device.governor.scale, low + 1e-9)
        // Ten minutes of the same: it settles rather than swing.
        device.changes = []
        device.draw(600) { $0 > low + 0.01 ? 10.5 : 7 }
        XCTAssertLessThanOrEqual(device.changes.count, 1, "at most back up to the remembered scale")
        XCTAssertLessThanOrEqual(device.governor.scale, low + 1e-9)
    }

    func testPlainRoomAndTimeForgetIt() {
        var (device, low) = relapsed()
        device.changes = []
        // Plain room at once: not before the time is up.
        device.draw(Governor.firstHold - 12, gpu: 4)
        XCTAssertLessThanOrEqual(device.governor.scale, low + 1e-9)
        device.draw(60, gpu: 4)
        XCTAssertEqual(device.governor.scale, 2)
        XCTAssertNil(device.governor.softCap)
    }

    func testEachRelapseIsRememberedTwiceAsLong() {
        var (device, low) = relapsed()
        XCTAssertEqual(device.governor.hold, Governor.firstHold)
        for expected in [60.0, 120, 240, 240] {
            device.draw(400) { $0 > low + 0.01 ? 10.5 : 4 }
            XCTAssertGreaterThanOrEqual(device.governor.hold, min(expected, Governor.mostHold))
        }
        XCTAssertEqual(device.governor.hold, Governor.mostHold)
    }

    func testAPhoneThatCooledDownForgetsIt() {
        var (device, low) = relapsed()
        device.governor.bound(ceiling: 3, cap: 2, heat: .fair)
        XCTAssertNotNil(device.governor.softCap, "hotter")
        device.governor.bound(ceiling: 3, cap: 2, heat: .nominal)
        XCTAssertNil(device.governor.softCap)
        device.draw(12, gpu: 5)
        XCTAssertGreaterThan(device.governor.scale, low)
    }

    func testALateCutIsNotARelapse() {
        var device = lowered()
        device.draw(40, gpu: 5)
        XCTAssertEqual(device.governor.scale, 2)
        device.draw(Governor.relapseSeconds, gpu: 5)
        device.draw(2, gpu: 11)
        XCTAssertLessThan(device.governor.scale, 2)
        XCTAssertNil(device.governor.softCap, "another place, not the step up")
    }

    // MARK: - Other rates, other looks

    func testA120HertzScreenIsJudgedByItsOwnRate() {
        // 114 of 120; the GPU's budget 5 ms.
        for (rate, gpu, cuts) in [(120.0, 4.9, false), (115, 4.9, false), (113, 4.9, true), (120, 5.1, true), (60, 4.9, true)] {
            var device = Device(ceiling: 3, cap: 3)
            device.settle(rate: 120, aim: 120)
            device.draw(1.3, rate: rate, aim: 120, gpu: gpu)
            XCTAssertEqual(device.changes.count, cuts ? 1 : 0, "\(rate) at \(gpu)")
        }
        var device = lowered(cap: 3, rate: 120, aim: 120)
        device.draw(60, rate: 120, aim: 120, gpu: 2)
        XCTAssertEqual(device.governor.scale, 3)
    }

    /// High Quality never draws fewer pixels for the GPU (decision 417).
    func testOffItKeepsWhatTheOtherRulesAllow() {
        var device = Device(cap: Map3DThermalPacer.sharpestScale)
        device.governor.isOn = Map3DQuality.high.plan(lowPower: false, heat: .nominal).lowersWhenOver
        XCTAssertFalse(device.governor.isOn)
        device.draw(20, rate: 30, gpu: 25)
        XCTAssertEqual(device.governor.scale, Map3DThermalPacer.sharpestScale)
        XCTAssertTrue(Map3DQuality.automatic.plan(lowPower: false, heat: .nominal).lowersWhenOver)
        var other = lowered()
        other.governor.isOn = false
        XCTAssertEqual(other.governor.scale, 2)
        other.governor.isOn = true
        XCTAssertEqual(other.governor.scale, 2, "from the start again")
    }

    func testTheSameFramesGiveTheSameScales() {
        func run() -> Governor {
            var device = Device(ceiling: 3, cap: 3)
            for turn in 0..<60 { device.draw(1.7, rate: Double(40 + (turn * 7) % 21), gpu: Double(4 + (turn * 5) % 9)) }
            return device.governor
        }
        XCTAssertEqual(run(), run())
    }

    // MARK: - The warm-up

    func testItWarmsUpOnceBeforeTheScene() {
        var warmUp = Map3DWarmUp()
        XCTAssertFalse(warmUp.begins(onScreen: false, hasScene: false, isCapturing: false))
        XCTAssertFalse(warmUp.begins(onScreen: true, hasScene: false, isCapturing: true), "a picture asked for comes first")
        XCTAssertTrue(warmUp.begins(onScreen: true, hasScene: false, isCapturing: false))
        XCTAssertFalse(warmUp.begins(onScreen: true, hasScene: false, isCapturing: false))
        var late = Map3DWarmUp()
        XCTAssertFalse(late.begins(onScreen: true, hasScene: true, isCapturing: false), "the scene's own frame does it")
        XCTAssertTrue(late.isDone)
        XCTAssertEqual(Map3DWarmUp.step, 1.0 / 60)
    }

    /// Made on another thread, the tables are the ones every frame reads.
    func testTheTablesAreReadyOffTheMainThread() async {
        await Task.detached { Map3DWarmUp.readyTables() }.value
        XCTAssertFalse(Map3DFoliage.models.isEmpty)
    }

    /// What it draws covers the middle of the picture, so that the
    /// fragment stages run and not only the vertices'.
    func testTheWarmUpsSquareIsInThePicture() {
        var camera = Map3DCamera()
        camera.target = Map3DPoint(1_200, 30, -800)
        camera.viewport = (400, 800)
        let mesh = Map3DWarmUp.mesh(before: camera)
        XCTAssertEqual(mesh.triangleCount, 2)
        let matrix = camera.viewProjection.columns
        let shown = mesh.vertices.map { corner -> (x: Float, y: Float) in
            func row(_ i: Int) -> Float { matrix[i] * corner.x + matrix[4 + i] * corner.y + matrix[8 + i] * corner.z + matrix[12 + i] }
            XCTAssertGreaterThan(row(3), 0, "before the eye")
            return (row(0) / row(3), row(1) / row(3))
        }
        XCTAssertLessThan(shown.map(\.x).min()!, 0)
        XCTAssertGreaterThan(shown.map(\.x).max()!, 0)
        XCTAssertLessThan(shown.map(\.y).min()!, 0)
        XCTAssertGreaterThan(shown.map(\.y).max()!, 0)
    }

    // MARK: - Let go once uploaded

    func testACabReadForTheGPUIsTheOneKept() throws {
        let read = try XCTUnwrap(Map3DCabModels.modelToUpload(for: .slim)), kept = try XCTUnwrap(Map3DCabModels.model(for: .slim))
        XCTAssertEqual(read.vertices, kept.vertices)
    }

    // MARK: - The view

    /// The Metal view is not built on Linux: what it must keep doing.
    func testTheViewTakesTheScaleAndSparesPictures() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let view = try String(contentsOf: views.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        for line in [
            "adaptiveScale.bound(ceiling: displayScale, cap: min(own, paced), heat: pacing.heat)",
            "let most = adaptiveScale.scale",
            // A picture keeps its own pixels, and tells the governor nothing.
            "CGFloat(captures.isEmpty ? min(own, most) : own)",
            "aim: isCapturing ? nil : governorAim.map(Double.init)",
            "adaptiveScale.isOn = plan.lowersWhenOver",
            "warmUp.begins(onScreen: window != nil, hasScene: !chunks.isEmpty, isCapturing: !captures.isEmpty)",
            "Task.detached(priority: .userInitiated) { guard !Task.isCancelled else { return }; Map3DWarmUp.readyTables() }",
            // Let go once uploaded.
            "xray = Map3DXRay()",
            "Map3DCabModels.modelToUpload(for: variant)",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
        let streaming = try String(contentsOf: views.appendingPathComponent("Map3DSceneStreaming.swift"), encoding: .utf8)
        XCTAssertFalse(streaming.contains("maker.make(scene.chunks)"), "a whole scene is handed over chunk by chunk")
    }
}
