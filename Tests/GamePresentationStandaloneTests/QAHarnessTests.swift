import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1251 (`QA-COMMAND-HARNESS`): unit tests for the cross-platform
/// QA scenario DSL, built-in presets, parsers, telemetry math, threshold
/// evaluator, bottleneck ranking, subsystem timings, and A/B report diff.
final class QAHarnessTests: XCTestCase {
    // MARK: - Script & Action JSON Round-Trip

    func testAllActionVariantsRoundTripThroughJSON() throws {
        let allActions: [QAStepAction] = [
            .openSaveCopy(slot: "autosave", stagedFile: nil),
            .openSaveCopy(slot: nil, stagedFile: "fixtures/busy.json"),
            .openNewGame(region: "taiwan", realistic: true, buyLines: ["tra:YL", "mrt:BL"], buyAll: false),
            .openNewGame(region: "hongKong", realistic: false, buyLines: nil, buyAll: true),
            .openDemo(time: "07:30", paused: true),
            .setSpeed(speed: "6000x"),
            .wait(seconds: 2.5, simMinutes: 30),
            .camera2D(latitude: 22.286, longitude: 114.165, zoom: 12.5, panDeltaLat: 0.01, panDeltaLon: -0.02, panDurationSeconds: 1.5),
            .selectStation(query: "busiest"),
            .selectLine(query: "first"),
            .selectTrain(query: "running"),
            .clearSelection,
            .setMapLayer(layer: "population", enabled: true),
            .openPanel(panel: "finance"),
            .closePanel,
            .open3D(waitReadySeconds: 15.0),
            .close3D,
            .camera3D(mode: "orbit", durationSeconds: 3.0),
            .followTrain3D(cabView: true, durationSeconds: 4.0),
            .toggle3DLoop(iterations: 3, holdSeconds: 2.0, settleAfterCloseSeconds: 1.5),
            .inspect,
            .screenshot(name: "final-check"),
        ]

        let steps = allActions.enumerated().map { index, action in
            QAStep(
                name: "step-\(index)",
                action: action,
                expect: index == 0 ? QAStepExpectation(maxP99Ms: 33.3, maxPeakMemoryMB: 900, minStations: 1, require3D: false) : nil,
                captureScreenshot: index == 5 ? "mid-shot" : nil
            )
        }
        let script = QAScenarioScript(
            name: "all-actions-test",
            description: "Covers every QAStepAction variant",
            isolateSaves: true,
            sampleIntervalSeconds: 0.5,
            hangThresholdMs: 40.0,
            steps: steps
        )

        let encoded = try script.encoded(prettyPrinted: true)
        let decoded = try QAScenarioScript.decoded(encoded)
        XCTAssertEqual(decoded, script)
        for step in decoded.steps {
            XCTAssertFalse(step.action.summaryText.isEmpty)
        }
    }

    func testMinimalScriptJSONAppliesSafeDefaults() throws {
        let raw = """
        {
          "name": "minimal",
          "steps": [
            { "name": "boot", "action": { "type": "openDemo" } },
            { "name": "snap", "action": { "type": "inspect" } }
          ]
        }
        """
        let decoded = try QAScenarioScript.decoded(Data(raw.utf8))
        XCTAssertEqual(decoded.name, "minimal")
        XCTAssertEqual(decoded.description, "")
        XCTAssertTrue(decoded.isolateSaves, "isolateSaves must default to true")
        XCTAssertEqual(decoded.sampleIntervalSeconds, 1.0, accuracy: 1e-9)
        XCTAssertEqual(decoded.hangThresholdMs, 50.0, accuracy: 1e-9)
        XCTAssertEqual(decoded.steps.count, 2)
        XCTAssertEqual(decoded.steps[0].action, .openDemo(time: nil, paused: nil))
        XCTAssertEqual(decoded.steps[1].action, .inspect)
    }

    func testUnknownActionTypeThrowsDecodingError() {
        let raw = """
        {
          "name": "invalid",
          "steps": [
            { "name": "bad", "action": { "type": "launchRocket" } }
          ]
        }
        """
        XCTAssertThrowsError(try QAScenarioScript.decoded(Data(raw.utf8)))
    }

    // MARK: - Presets

    func testAllBuiltInPresetsExistAndRoundTrip() throws {
        let expectedPresets = [
            "smoke-taiwan",
            "stress-taiwan-2d-3d",
            "active-save-stress",
            "memory-3d-toggle",
            "hk-2d-audit",
            "panels-tour",
            "all-regions-smoke",
        ]
        XCTAssertEqual(QAScenarioPresets.allNames, expectedPresets)

        for name in expectedPresets {
            let script = try XCTUnwrap(QAScenarioPresets.named(name), "Missing preset \(name)")
            XCTAssertEqual(script.name, name)
            XCTAssertTrue(script.isolateSaves, "Preset \(name) must isolate saves")
            XCTAssertFalse(script.steps.isEmpty)
            XCTAssertEqual(try QAScenarioScript.decoded(try script.encoded()), script)
            // Case-insensitive and underscore-normalized lookup
            let normalizedAlias = name.uppercased().replacingOccurrences(of: "-", with: "_")
            XCTAssertEqual(QAScenarioPresets.named(normalizedAlias), script)
        }
        XCTAssertNil(QAScenarioPresets.named("does-not-exist"))
    }

    // MARK: - Parsers & Camera Math

    func testSpeedParserCoversAllGameSpeeds() {
        XCTAssertEqual(QAHarnessParsers.parseSpeed("paused"), .paused)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("0x"), .paused)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("1x"), .x1)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("x1"), .x1)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("10x"), .x10)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("60×"), .x60)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("600x"), .normal)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("normal"), .normal)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("1200x"), .double)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("double"), .double)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("6000x"), .fast)
        XCTAssertEqual(QAHarnessParsers.parseSpeed("fast"), .fast)
        XCTAssertNil(QAHarnessParsers.parseSpeed("warp9"))
    }

    func testRegionParserCoversTaiwanAndAllOverseasStarts() {
        XCTAssertEqual(QAHarnessParsers.parseRegion("taiwan"), .taiwan)
        XCTAssertEqual(QAHarnessParsers.parseRegion("hongKong"), .overseas(.hongKong, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("hong_kong"), .overseas(.hongKong, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("fukuoka"), .overseas(.fukuoka, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("saga"), .overseas(.fukuoka, start: 1))
        XCTAssertEqual(QAHarnessParsers.parseRegion("kumamoto"), .overseas(.fukuoka, start: 2))
        XCTAssertEqual(QAHarnessParsers.parseRegion("nagasaki"), .overseas(.fukuoka, start: 3))
        XCTAssertEqual(QAHarnessParsers.parseRegion("kagoshima"), .overseas(.fukuoka, start: 4))
        XCTAssertEqual(QAHarnessParsers.parseRegion("sanyo"), .overseas(.fukuoka, start: 5))
        XCTAssertEqual(QAHarnessParsers.parseRegion("oita"), .overseas(.fukuoka, start: 6))
        XCTAssertEqual(QAHarnessParsers.parseRegion("miyazaki"), .overseas(.fukuoka, start: 7))
        XCTAssertEqual(QAHarnessParsers.parseRegion("rovaniemi"), .overseas(.rovaniemi, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("blank"), .blank)
        XCTAssertNil(QAHarnessParsers.parseRegion("atlantis"))
    }

    func testCamera2DZoomInverseAndCamera3DPathsAreDeterministic() {
        let latitude = 22.286
        let targetZoom = 12.5
        let ppu = QAHarnessParsers.pointsPerUnit(forZoom: targetZoom, latitude: latitude)
        let recoveredZoom = StationLabels.zoom(pointsPerUnit: ppu, latitude: latitude)
        XCTAssertEqual(recoveredZoom, targetZoom, accuracy: 1e-6)

        let bounds = WorldBounds.standard
        let start2D = PlanCamera(bounds: bounds, viewport: ScreenSize(width: 844, height: 390))
        let pannedBlank = QAHarnessParsers.pannedCamera2D(from: start2D, in: nil, deltaLat: 0.01, deltaLon: 0.01, progress: 0.5)
        XCTAssertNotEqual(pannedBlank, start2D)

        let start3D = Map3DCamera(distance: 800, heading: 0.25)
        let orbitHalf = QAHarnessParsers.camera3D(from: start3D, mode: .orbit, progress: 0.5)
        XCTAssertEqual(orbitHalf.heading, start3D.heading + .pi, accuracy: 1e-5)
        let zoomedIn = QAHarnessParsers.camera3D(from: start3D, mode: .zoomIn, progress: 1.0)
        XCTAssertLessThan(zoomedIn.distance, start3D.distance)
        let zoomedOut = QAHarnessParsers.camera3D(from: start3D, mode: .zoomOut, progress: 1.0)
        XCTAssertGreaterThan(zoomedOut.distance, start3D.distance)
        let pitched = QAHarnessParsers.camera3D(from: start3D, mode: .pitch, progress: 0.5)
        XCTAssertGreaterThan(pitched.lean, 0)
        // Decision 1913: up to 80° and back, never past it.
        XCTAssertEqual(pitched.tilt, Map3DCamera.mostLean, accuracy: 1e-5)
        for step in 0...40 {
            let camera = QAHarnessParsers.camera3D(from: start3D, mode: .pitch, progress: Double(step) / 40)
            XCTAssertTrue((0...Map3DCamera.mostLean + 1e-6).contains(camera.tilt), "\(step)")
        }
        XCTAssertEqual(QAHarnessParsers.sanitizedFileStem("HK / Harbour #1!"), "HK---Harbour--1")
    }

    // MARK: - Frame Metrics, Memory Slope & Subsystem Timings

    func testFrameMetricsPercentilesAndHitchBuckets() throws {
        // 100 intervals: 1..95 at 16.0 ms, 96..98 at 25.0 ms, 99 at 40.0 ms, 100 at 65.0 ms
        let intervals = Array(repeating: 16.0, count: 95) + [25.0, 25.0, 25.0, 40.0, 65.0]
        let metrics = try XCTUnwrap(QAStepFrameMetrics.from(frameIntervalsMs: intervals, durationSeconds: 2.0))
        XCTAssertEqual(metrics.frameCount, 100)
        XCTAssertEqual(metrics.fps, 50.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.medMs, 16.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.p95Ms, 16.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.p99Ms, 40.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.maxMs, 65.0, accuracy: 1e-6)
        XCTAssertEqual(metrics.over16ms, 5)
        XCTAssertEqual(metrics.over33ms, 2)
        XCTAssertEqual(metrics.over50ms, 1)
    }

    func testMemoryLeakLinearSlope() throws {
        XCTAssertNil(QAStepMemoryMetrics.linearSlope(of: [200.0]))
        let rising = try XCTUnwrap(QAStepMemoryMetrics.linearSlope(of: [300.0, 312.5, 325.0, 337.5, 350.0]))
        XCTAssertEqual(rising, 12.5, accuracy: 1e-6)
        let flat = try XCTUnwrap(QAStepMemoryMetrics.linearSlope(of: [410.0, 410.0, 410.0]))
        XCTAssertEqual(flat, 0.0, accuracy: 1e-6)
    }

    func testSubsystemTimingsCapturesSegmentAnd3DBuilds() throws {
        let segment = FrameTimeSegment(
            context: FrameTimeContext(screen: .map3D, speed: "normal", stations: 12, lines: 3),
            began: 1_700_000_000,
            seconds: 5.0,
            intervals: FrameTimeStats(count: 300, median: 16.6, p95: 22.1, p99: 31.4, longest: 58.2),
            notPresented: 1,
            stalls: FrameTimeStalls(short: 1, long: 0, severe: 0),
            longest: FrameTimeStall(milliseconds: 58.2, at: 2.1, parts: [FrameTimeStall.Part(part: "viewUpdate", milliseconds: 14.3)]),
            cpu: FrameTimeStats(count: 300, median: 5.2, p95: 9.8, p99: 12.0, longest: 18.0),
            gpu: FrameTimeStats(count: 300, median: 6.1, p95: 10.4, p99: 13.5, longest: 20.0),
            triangles: 420_000,
            drawCalls: 180,
            chunks: 48,
            peak: FrameTimePeak(scene: 260_000, sunMap: 90_000, level: "high", camera: 220)
        )
        let build = Map3DSceneBuildTime(
            why: .first,
            realWorld: true,
            edges: 120,
            chunks: 48,
            triangles: 310_000,
            readSeconds: 0.25,
            buildSeconds: 1.45,
            wall: 1_700_000_001,
            slowest: [Map3DSceneBuildTime.Step(name: "buildings", seconds: 0.62, workingSeconds: 0.58)]
        )
        let timings = try XCTUnwrap(QASubsystemTimings.make(segment: segment, buildTimes: [build]))
        XCTAssertEqual(timings.frameTimeBuckets?.screen, "map3D")
        XCTAssertEqual(timings.frameTimeBuckets?.stallsShort50To100Ms, 1)
        XCTAssertEqual(timings.frameTimeBuckets?.longestStallParts.first?.part, "viewUpdate")
        XCTAssertEqual(timings.render3DStats?.peakTriangles, 420_000)
        XCTAssertEqual(timings.scene3DBuildEntries.count, 1)
        XCTAssertEqual(timings.scene3DBuildEntries.first?.slowestSteps.first?.name, "buildings")
        XCTAssertEqual(timings.scene3DBuildLogs.count, 1)
    }

    // MARK: - Threshold Evaluation & Bottleneck Summary

    func testThresholdEvaluationPassWarnAndFail() {
        let expect = QAStepExpectation(
            maxP99Ms: 40.0,
            maxPeakMemoryMB: 800.0,
            minAvailableMemoryMB: 200.0,
            maxLeakSlopeMBPerCycle: 20.0,
            maxCpuPercent: 100.0,
            maxHangCount: 2,
            maxHangMs: 100.0,
            minStations: 3,
            require3D: true,
            warnRatio: 0.85
        )
        let worldOK = QAWorldStats(stationCount: 5, lineCount: 2, trainCount: 4, simTimeText: "Day 1 08:00", in3D: true)

        // Comfortably passing
        let passEval = QAHarnessEvaluator.evaluate(
            expectation: expect,
            frameMetrics: QAStepFrameMetrics(frameCount: 60, fps: 60, medMs: 16.6, p95Ms: 20, p99Ms: 25, maxMs: 30, over16ms: 1, over33ms: 0, over50ms: 0),
            memory: QAStepMemoryMetrics(startMB: 400, endMB: 420, peakMB: 450, minAvailableMB: 600, leakSlopeMBPerCycle: 2.0),
            cpuPercent: 55.0,
            hangCount: 0,
            maxHangMs: 0,
            worldStats: worldOK
        )
        XCTAssertEqual(passEval.status, .pass)
        XCTAssertTrue(passEval.warnings.isEmpty)
        XCTAssertTrue(passEval.failures.isEmpty)

        // Near limits (p99=36 >= 40*0.85=34, peakMem=720 >= 800*0.85=680) -> warn
        let warnEval = QAHarnessEvaluator.evaluate(
            expectation: expect,
            frameMetrics: QAStepFrameMetrics(frameCount: 60, fps: 55, medMs: 16.7, p95Ms: 28, p99Ms: 36, maxMs: 42, over16ms: 3, over33ms: 1, over50ms: 0),
            memory: QAStepMemoryMetrics(startMB: 600, endMB: 700, peakMB: 720, minAvailableMB: 500, leakSlopeMBPerCycle: 5.0),
            cpuPercent: 60.0,
            hangCount: 0,
            maxHangMs: 0,
            worldStats: worldOK
        )
        XCTAssertEqual(warnEval.status, .warn)
        XCTAssertEqual(warnEval.warnings.count, 2)
        XCTAssertTrue(warnEval.failures.isEmpty)

        // Exceeds limits + wrong 3D state + low available memory -> fail
        let worldWrong = QAWorldStats(stationCount: 1, lineCount: 0, trainCount: 0, simTimeText: "Day 1 08:00", in3D: false)
        let failEval = QAHarnessEvaluator.evaluate(
            expectation: expect,
            frameMetrics: QAStepFrameMetrics(frameCount: 60, fps: 30, medMs: 33, p95Ms: 45, p99Ms: 55, maxMs: 120, over16ms: 20, over33ms: 10, over50ms: 3),
            memory: QAStepMemoryMetrics(startMB: 750, endMB: 860, peakMB: 910, minAvailableMB: 120, leakSlopeMBPerCycle: 32.0),
            cpuPercent: 145.0,
            hangCount: 4,
            maxHangMs: 210.0,
            worldStats: worldWrong
        )
        XCTAssertEqual(failEval.status, .fail)
        XCTAssertGreaterThanOrEqual(failEval.failures.count, 8)
    }

    func testBottleneckRankingAndRunReportRoundTrip() throws {
        let stepA = QAStepReport(
            index: 0,
            name: "step-a",
            actionSummary: "openDemo()",
            status: .pass,
            durationSeconds: 1.5,
            frameMetrics: QAStepFrameMetrics(frameCount: 90, fps: 60, medMs: 16.5, p95Ms: 19.0, p99Ms: 24.0, maxMs: 31.0, over16ms: 2, over33ms: 0, over50ms: 0),
            memory: QAStepMemoryMetrics(startMB: 210, endMB: 260, peakMB: 280, minAvailableMB: 1200),
            cpuPercent: 42.0,
            hangCount: 0,
            maxHangMs: 0
        )
        let stepB = QAStepReport(
            index: 1,
            name: "step-b-heavy",
            actionSummary: "camera3D(orbit, 3.0s)",
            status: .warn,
            durationSeconds: 3.1,
            frameMetrics: QAStepFrameMetrics(frameCount: 140, fps: 45, medMs: 21.0, p95Ms: 38.0, p99Ms: 52.0, maxMs: 95.0, over16ms: 90, over33ms: 18, over50ms: 4),
            memory: QAStepMemoryMetrics(startMB: 260, endMB: 620, peakMB: 740, minAvailableMB: 640),
            cpuPercent: 138.5,
            hangCount: 2,
            maxHangMs: 142.0,
            warnings: ["p99 near limit"]
        )
        let hangs = [
            QAHangEvent(elapsedSeconds: 2.0, stepIndex: 1, stepName: "step-b-heavy", durationMs: 78.0, timestampISO8601: "2026-12-09T00:00:02Z"),
            QAHangEvent(elapsedSeconds: 3.4, stepIndex: 1, stepName: "step-b-heavy", durationMs: 142.0, timestampISO8601: "2026-12-09T00:00:03Z", symbolicatedFrames: ["RailwayGame Map3DMetalView.draw"]),
        ]

        let (overall, summary) = QAHarnessEvaluator.summarize(steps: [stepA, stepB], memoryTimeline: [], hangs: hangs)
        XCTAssertEqual(overall, .warn)
        XCTAssertEqual(summary.passedSteps, 1)
        XCTAssertEqual(summary.warnedSteps, 1)
        XCTAssertEqual(summary.failedSteps, 0)
        XCTAssertEqual(summary.peakMemoryMB, 740.0, accuracy: 1e-6)
        XCTAssertEqual(summary.minAvailableMemoryMB ?? -1, 640.0, accuracy: 1e-6)
        XCTAssertEqual(summary.maxP99Ms, 52.0, accuracy: 1e-6)
        XCTAssertEqual(summary.maxCpuPercent, 138.5, accuracy: 1e-6)
        XCTAssertEqual(summary.totalHangCount, 2)
        XCTAssertEqual(summary.worstHangMs, 142.0, accuracy: 1e-6)
        XCTAssertEqual(summary.topMemorySteps.first?.stepName, "step-b-heavy")
        XCTAssertEqual(summary.topCpuSteps.first?.stepName, "step-b-heavy")
        XCTAssertEqual(summary.topP99Steps.first?.stepName, "step-b-heavy")
        XCTAssertEqual(summary.topHangs.first?.durationMs, 142.0)

        let report = QARunReport(
            scriptName: "unit-test",
            scriptDescription: "Synthetic report",
            startedAtISO8601: "2026-12-09T00:00:00Z",
            finishedAtISO8601: "2026-12-09T00:00:05Z",
            durationSeconds: 4.6,
            buildConfiguration: "Debug",
            deviceModel: "iPhone18,1",
            osVersion: "iOS 27.2.0",
            isSimulator: true,
            physicalMemoryMB: 8192,
            activeProcessorCount: 6,
            binaryImageUUID: "11111111-2222-3333-4444-555555555555",
            binarySlideHex: "0x100000",
            overallStatus: overall,
            summary: summary,
            steps: [stepA, stepB],
            hangs: hangs,
            screenshots: ["run/screenshots/end.png"]
        )
        let roundTripped = try QARunReport.decoded(try report.encoded())
        XCTAssertEqual(roundTripped, report)
        let md = report.markdownSummary()
        XCTAssertTrue(md.contains("# QA Run Report: `unit-test`"))
        XCTAssertTrue(md.contains("step-b-heavy"))
        XCTAssertTrue(md.contains("Top Bottlenecks"))
        XCTAssertTrue(md.contains("Worst Main-Thread Hangs"))
    }

    // MARK: - A/B Report Comparison

    func testReportComparisonComputesExactDeltasAndMarkdown() {
        let baseStep1 = QAStepReport(
            index: 0,
            name: "orbit-3d",
            actionSummary: "camera3D(orbit, 3.0s)",
            status: .warn,
            durationSeconds: 3.0,
            frameMetrics: QAStepFrameMetrics(frameCount: 120, fps: 40, medMs: 22, p95Ms: 36.0, p99Ms: 54.0, maxMs: 90, over16ms: 80, over33ms: 20, over50ms: 5),
            memory: QAStepMemoryMetrics(startMB: 400, endMB: 620, deltaMB: 220, peakMB: 720.0, minAvailableMB: 500.0),
            cpuPercent: 140.0,
            hangCount: 3,
            maxHangMs: 160.0
        )
        let baseOnly = QAStepReport(index: 1, name: "legacy-step", actionSummary: "wait(1.0s)", status: .pass, durationSeconds: 1.0)
        let (baseOverall, baseSummary) = QAHarnessEvaluator.summarize(steps: [baseStep1, baseOnly], memoryTimeline: [], hangs: [])
        let baseline = QARunReport(
            scriptName: "stress",
            startedAtISO8601: "2026-12-09T00:00:00Z",
            finishedAtISO8601: "2026-12-09T00:00:04Z",
            durationSeconds: 4.0,
            buildConfiguration: "Release+QA_HARNESS",
            deviceModel: "iPhone17,1",
            osVersion: "iOS 26.2.0",
            isSimulator: false,
            physicalMemoryMB: 8192,
            activeProcessorCount: 6,
            binaryImageUUID: "AAAA",
            binarySlideHex: "0x1000",
            overallStatus: baseOverall,
            summary: baseSummary,
            steps: [baseStep1, baseOnly]
        )

        let candStep1 = QAStepReport(
            index: 0,
            name: "orbit-3d",
            actionSummary: "camera3D(orbit, 3.0s)",
            status: .pass,
            durationSeconds: 3.0,
            frameMetrics: QAStepFrameMetrics(frameCount: 175, fps: 58, medMs: 16.7, p95Ms: 21.0, p99Ms: 29.0, maxMs: 44, over16ms: 15, over33ms: 2, over50ms: 0),
            memory: QAStepMemoryMetrics(startMB: 380, endMB: 500, deltaMB: 120, peakMB: 580.0, minAvailableMB: 680.0),
            cpuPercent: 92.0,
            hangCount: 1,
            maxHangMs: 65.0
        )
        let candOnly = QAStepReport(index: 1, name: "new-inspect", actionSummary: "inspect", status: .pass, durationSeconds: 0.1)
        let (candOverall, candSummary) = QAHarnessEvaluator.summarize(steps: [candStep1, candOnly], memoryTimeline: [], hangs: [])
        let candidate = QARunReport(
            scriptName: "stress",
            startedAtISO8601: "2026-12-09T01:00:00Z",
            finishedAtISO8601: "2026-12-09T01:00:04Z",
            durationSeconds: 3.1,
            buildConfiguration: "Release+QA_HARNESS",
            deviceModel: "iPhone17,1",
            osVersion: "iOS 26.2.0",
            isSimulator: false,
            physicalMemoryMB: 8192,
            activeProcessorCount: 6,
            binaryImageUUID: "BBBB",
            binarySlideHex: "0x2000",
            overallStatus: candOverall,
            summary: candSummary,
            steps: [candStep1, candOnly]
        )

        let diff = QAReportComparison(baseline: baseline, candidate: candidate)
        XCTAssertEqual(diff.matchedSteps.count, 1)
        XCTAssertEqual(diff.onlyInBaseline, ["legacy-step"])
        XCTAssertEqual(diff.onlyInCandidate, ["new-inspect"])

        let orbitDiff = diff.matchedSteps[0]
        XCTAssertEqual(orbitDiff.p95MsDelta ?? 0, -15.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.p99MsDelta ?? 0, -25.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.peakMemoryMBDelta ?? 0, -140.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.deltaMBDelta ?? 0, -100.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.minAvailableMemoryMBDelta ?? 0, +180.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.cpuPercentDelta ?? 0, -48.0, accuracy: 1e-6)
        XCTAssertEqual(orbitDiff.hangCountDelta, -2)
        XCTAssertEqual(orbitDiff.worstHangMsDelta, -95.0, accuracy: 1e-6)

        XCTAssertEqual(diff.peakMemoryMBDelta, -140.0, accuracy: 1e-6)
        XCTAssertEqual(diff.minAvailableMemoryMBDelta ?? 0, +180.0, accuracy: 1e-6)
        XCTAssertEqual(diff.maxP99MsDelta, -25.0, accuracy: 1e-6)
        XCTAssertEqual(diff.maxCpuPercentDelta, -48.0, accuracy: 1e-6)
        XCTAssertEqual(diff.totalHangCountDelta, -2)
        XCTAssertEqual(diff.worstHangMsDelta, -95.0, accuracy: 1e-6)

        let md = diff.markdownSummary()
        XCTAssertTrue(md.contains("# QA A/B Comparison"))
        XCTAssertTrue(md.contains("orbit-3d"))
        XCTAssertTrue(md.contains("-25.0"))
        XCTAssertTrue(md.contains("-140.0"))
        XCTAssertTrue(md.contains("legacy-step"))
        XCTAssertTrue(md.contains("new-inspect"))
    }

    // MARK: - Multi-Sample Hang Events (Decision 1254)

    func testHangEventMultiSampleRoundTripAndMarkdownSummary() throws {
        let multiSample = QAHangEvent(
            elapsedSeconds: 4.25,
            stepIndex: 2,
            stepName: "high-speed-2d",
            durationMs: 285.4,
            timestampISO8601: "2026-12-09T02:00:00Z",
            callStackAddresses: ["0x100001000", "0x100002000"],
            symbolicatedFrames: ["RailwayGame Foo", "RailwayGame Bar"],
            sampleCount: 3,
            stackSamples: [
                ["0x100001000", "0x100002000"],
                ["0x100001040", "0x100002000"],
                ["0x100001080", "0x100002020"],
            ],
            symbolicatedSamples: [
                ["RailwayGame Foo", "RailwayGame Bar"],
                ["RailwayGame Foo", "RailwayGame Bar"],
                ["RailwayGame Baz", "RailwayGame Bar"],
            ]
        )
        let singleSample = QAHangEvent(
            elapsedSeconds: 5.0,
            stepIndex: 2,
            stepName: "high-speed-2d",
            durationMs: 62.0,
            timestampISO8601: "2026-12-09T02:00:01Z",
            callStackAddresses: ["0x100003000"],
            symbolicatedFrames: ["RailwayGame Qux"],
            sampleCount: 1,
            stackSamples: [["0x100003000"]],
            symbolicatedSamples: [["RailwayGame Qux"]]
        )

        let encoder = JSONEncoder()
        let decoded = try JSONDecoder().decode([QAHangEvent].self, from: encoder.encode([multiSample, singleSample]))
        XCTAssertEqual(decoded, [multiSample, singleSample])
        XCTAssertEqual(decoded[0].sampleCount, 3)
        XCTAssertEqual(decoded[0].stackSamples?.count, 3)
        XCTAssertEqual(decoded[0].symbolicatedSamples?.count, 3)
        XCTAssertEqual(decoded[0].callStackAddresses, decoded[0].stackSamples?.first)
        XCTAssertEqual(decoded[0].symbolicatedFrames, decoded[0].symbolicatedSamples?.first)

        let step = QAStepReport(
            index: 2,
            name: "high-speed-2d",
            actionSummary: "wait(5.0s)",
            status: .warn,
            durationSeconds: 5.0,
            hangCount: 2,
            maxHangMs: 285.4
        )
        let (overall, summary) = QAHarnessEvaluator.summarize(steps: [step], memoryTimeline: [], hangs: [multiSample, singleSample])
        let report = QARunReport(
            scriptName: "hang-profile",
            startedAtISO8601: "2026-12-09T02:00:00Z",
            finishedAtISO8601: "2026-12-09T02:00:05Z",
            durationSeconds: 5.0,
            buildConfiguration: "Debug",
            deviceModel: "iPad16,3",
            osVersion: "iPadOS 26.0",
            isSimulator: false,
            physicalMemoryMB: 8192,
            activeProcessorCount: 10,
            binaryImageUUID: "AAAA",
            binarySlideHex: "0x1000",
            overallStatus: overall,
            summary: summary,
            steps: [step],
            hangs: [multiSample, singleSample]
        )
        let md = report.markdownSummary()
        XCTAssertTrue(md.contains("**285.4 ms** (3 samples)"), "Multi-sample hangs should report sample count in markdown")
        XCTAssertTrue(md.contains("**62.0 ms** at "), "Single-sample hangs should keep concise markdown format")
    }

    func testHangEventBackwardCompatibleDecodingWhenMultiSampleFieldsOmitted() throws {
        let legacyJSON = """
        {
          "elapsedSeconds": 1.75,
          "stepIndex": 0,
          "stepName": "open-save",
          "durationMs": 1950.2,
          "timestampISO8601": "2026-12-09T01:00:00Z",
          "callStackAddresses": ["0x100004000", "0x100005000"],
          "symbolicatedFrames": ["RailwayGame refreshMapMarks", "RailwayGame GameSession.init"]
        }
        """
        let decoded = try JSONDecoder().decode(QAHangEvent.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.elapsedSeconds, 1.75, accuracy: 1e-6)
        XCTAssertEqual(decoded.stepIndex, 0)
        XCTAssertEqual(decoded.stepName, "open-save")
        XCTAssertEqual(decoded.durationMs, 1950.2, accuracy: 1e-6)
        XCTAssertEqual(decoded.callStackAddresses, ["0x100004000", "0x100005000"])
        XCTAssertEqual(decoded.symbolicatedFrames, ["RailwayGame refreshMapMarks", "RailwayGame GameSession.init"])
        XCTAssertNil(decoded.sampleCount)
        XCTAssertNil(decoded.stackSamples)
        XCTAssertNil(decoded.symbolicatedSamples)
    }

    // MARK: - Decision 1699 (Kansai starts, 3D pan, simulated memory warning, hitch ms/s)

    func testKansaiRegionAliasesAnd3DPanAndSimulateMemoryWarningRoundTrip() throws {
        XCTAssertEqual(QAHarnessParsers.parseRegion("kansai"), .overseas(.kansai, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("Osaka"), .overseas(.kansai, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("keihanshin"), .overseas(.kansai, start: 0))
        XCTAssertEqual(QAHarnessParsers.parseRegion("kyoto"), .overseas(.kansai, start: 1))
        XCTAssertEqual(QAHarnessParsers.parseRegion("kobe"), .overseas(.kansai, start: 2))
        XCTAssertEqual(QAHarnessParsers.parseRegion("hyogo"), .overseas(.kansai, start: 2))
        XCTAssertEqual(QAHarnessParsers.parseRegion("nara"), .overseas(.kansai, start: 3))
        XCTAssertEqual(QAHarnessParsers.parseRegion("otsu"), .overseas(.kansai, start: 4))
        XCTAssertEqual(QAHarnessParsers.parseRegion("shiga"), .overseas(.kansai, start: 4))
        XCTAssertEqual(QAHarnessParsers.parseRegion("wakayama"), .overseas(.kansai, start: 5))

        XCTAssertEqual(QAHarnessParsers.parseCamera3DMode("pan"), .pan)
        XCTAssertEqual(QAHarnessParsers.parseCamera3DMode("drag"), .pan)

        let baseCamera = Map3DCamera(
            target: Map3DPoint(100, 200, 0),
            distance: 800,
            heading: 0,
            viewport: (width: 1200, height: 800)
        )
        let atStart = QAHarnessParsers.camera3D(from: baseCamera, mode: .pan, progress: 0)
        let atEnd = QAHarnessParsers.camera3D(from: baseCamera, mode: .pan, progress: 1)
        XCTAssertEqual(atStart.target, baseCamera.target)
        let moved = hypot(atEnd.target.x - baseCamera.target.x, atEnd.target.y - baseCamera.target.y)
        XCTAssertGreaterThanOrEqual(moved, 900, "3D pan must sweep across streaming chunks")
        XCTAssertEqual(atEnd.target.z, baseCamera.target.z)

        let script = QAScenarioScript(
            name: "qa136-kansai-stress",
            steps: [
                QAStep(name: "open-kansai", action: .openNewGame(region: "kansai", realistic: true)),
                QAStep(name: "pan-3d", action: .camera3D(mode: "pan", durationSeconds: 5), expect: QAStepExpectation(maxHitchMsPerSecond: 10.0)),
                QAStep(name: "mem-warn", action: .simulateMemoryWarning),
            ]
        )
        let decoded = try QAScenarioScript.decoded(try script.encoded())
        XCTAssertEqual(decoded, script)
        XCTAssertEqual(decoded.steps[2].action.summaryText, "simulateMemoryWarning")
    }

    func testHitchMsPerSecondCalculationAndExpectationThresholdEvaluation() throws {
        // 60 frames over 1.0 s: 58 smooth (16.0 ms) + 2 hitches (26.67 ms and 36.67 ms)
        // => excess over 16.6667 ms is ~10.0 + 20.0 = 30.0 ms over 1.0 s => ~30.0 ms/s.
        let intervals = Array(repeating: 16.0, count: 58) + [1_000.0 / 60.0 + 10.0, 1_000.0 / 60.0 + 20.0]
        let metrics = try XCTUnwrap(QAStepFrameMetrics.from(frameIntervalsMs: intervals, durationSeconds: 1.0))
        XCTAssertEqual(metrics.hitchMsPerSecond ?? -1, 30.0, accuracy: 0.05)

        let failed = QAHarnessEvaluator.evaluate(
            expectation: QAStepExpectation(maxHitchMsPerSecond: 10.0),
            frameMetrics: metrics,
            memory: nil,
            cpuPercent: nil,
            hangCount: 0,
            maxHangMs: 0,
            worldStats: nil
        )
        XCTAssertEqual(failed.status, .fail)
        XCTAssertTrue(failed.failures.contains { $0.contains("hitch") })

        let passed = QAHarnessEvaluator.evaluate(
            expectation: QAStepExpectation(maxHitchMsPerSecond: 40.0),
            frameMetrics: metrics,
            memory: nil,
            cpuPercent: nil,
            hangCount: 0,
            maxHangMs: 0,
            worldStats: nil
        )
        XCTAssertEqual(passed.status, .pass)
    }
}
