#if DEBUG || QA_HARNESS
import Foundation
import GameCore
import GamePresentation
import os
import QuartzCore
import UIKit

// Decision 1251 (QA-COMMAND-HARNESS): in-app scripted QA command & telemetry
// runner. Compiled exclusively inside `#if DEBUG || QA_HARNESS` and verified
// absent from standard Release archives by CI.

@MainActor
final class QACommandRunner {
    static let shared = QACommandRunner()

    /// Long searchable compile-time marker verified present in Debug builds
    /// (`ios-build.yml`) and absent from standard Release archives
    /// (`release-archive.yml`). Keep the text synchronized with both workflows.
    nonisolated static let marker = "RailwayGame QA-harness command runner"

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "io.github.a91453.RailwayGame",
        category: "qa-harness"
    )

    // MARK: - Launch Arguments

    private nonisolated static let cachedScriptArgument: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-qa-script"), arguments.indices.contains(index + 1) else {
            return nil
        }
        let value = arguments[index + 1]
        print("\(marker): -qa-script \(value)")
        return value
    }()

    private nonisolated static let cachedOutputFolderArgument: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-qa-out"), arguments.indices.contains(index + 1) else {
            return nil
        }
        let value = arguments[index + 1]
        print("\(marker): -qa-out \(value)")
        return value
    }()

    /// Returns the script identifier passed via `-qa-script <preset-or-path>`,
    /// or `nil` when the harness is inactive.
    nonisolated static func launchScriptArgument() -> String? {
        cachedScriptArgument
    }

    /// Optional relative output directory passed via `-qa-out <relative-folder>`.
    nonisolated static func launchOutputFolderArgument() -> String? {
        cachedOutputFolderArgument
    }

    nonisolated static var isRequested: Bool {
        launchScriptArgument() != nil
    }

    /// Determines at app startup whether the requested QA script isolates saves
    /// (defaults to `true` so player saves are never touched).
    nonisolated static func shouldIsolateSaves() -> Bool {
        guard let arg = launchScriptArgument() else { return false }
        switch resolveScript(arg) {
        case .success(let script):
            return script.isolateSaves
        case .failure:
            return true
        }
    }

    /// Creates a disposable temporary ``SaveLibrary`` isolated from the player's
    /// standard `Application Support/Saves/` folder.
    nonisolated static func makeIsolatedSaveLibrary() -> SaveLibrary {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("QAHarnessSaves-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return SaveLibrary(directory: directory)
    }

    // MARK: - View Hooks (wired by ContentView & Map3DView)

    var camera2D: (@MainActor () -> PlanCamera?)?
    var move2D: (@MainActor (PlanCamera) -> Void)?
    var open3D: (@MainActor () -> Void)?
    var close3D: (@MainActor () -> Void)?
    var isShowing3D: (@MainActor () -> Bool)?
    var activePanelName: (@MainActor () -> String?)?
    var openPanel: (@MainActor (String) -> Bool)?
    var closePanel: (@MainActor () -> Void)?
    weak var view3D: Map3DMetalView?

    private(set) var isRunning = false
    private var hasStarted = false
    private var runTask: Task<Void, Never>?

    private var frameLink: CADisplayLink?
    private var lastFrameTimestamp: CFTimeInterval = 0
    private var stepFrameIntervalsMs: [Double] = []
    private var animLink: CADisplayLink?
    private var activeMemoryTimeline: [QAMemorySample] = []
    private var activeStepIndex = 0
    private var activeStepName = "init"
    private var activeStepPeakMemoryMB = 0.0
    private var activeStepMinAvailableMB: Double?
    private var activeWatchdog: QAStallWatchdog?

    private init() {}

    // MARK: - Entry Point

    /// Starts the scripted QA run once if `-qa-script` was passed at launch.
    /// Does nothing during normal app launches.
    func startIfRequested(launcher: GameLauncher) {
        guard !hasStarted, let scriptArg = Self.launchScriptArgument() else { return }
        hasStarted = true
        isRunning = true
        runTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.execute(scriptArg: scriptArg, outputArg: Self.launchOutputFolderArgument(), launcher: launcher)
            self.isRunning = false
        }
    }

    // MARK: - Script Resolution

    nonisolated static func qaRootDirectory() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("QA", isDirectory: true)
    }

    nonisolated private static func documentsQADirectory() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("QA", isDirectory: true)
    }

    nonisolated private static func safeRelativePath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else { return nil }
        let components = trimmed.split(separator: "/").map(String.init)
        guard !components.isEmpty, !components.contains(".."), !components.contains(".") else { return nil }
        return components.joined(separator: "/")
    }

    nonisolated static func resolveScript(_ arg: String) -> Result<QAScenarioScript, QAHarnessError> {
        if let preset = QAScenarioPresets.named(arg) {
            return .success(preset)
        }
        guard let rel = safeRelativePath(arg) else {
            return .failure(.scriptNotFound(arg))
        }
        let candidates = rel.hasSuffix(".json") ? [rel] : [rel, rel + ".json"]
        let roots = [qaRootDirectory(), documentsQADirectory()].compactMap { $0 }
        for root in roots {
            for candidate in candidates {
                let url = root.appendingPathComponent(candidate)
                if FileManager.default.fileExists(atPath: url.path) {
                    do {
                        let data = try Data(contentsOf: url)
                        return .success(try QAScenarioScript.decoded(data))
                    } catch {
                        return .failure(.scriptDecodeFailed(url.lastPathComponent, error.localizedDescription))
                    }
                }
            }
        }
        return .failure(.scriptNotFound(arg))
    }

    // MARK: - Orchestration

    private func execute(scriptArg: String, outputArg: String?, launcher: GameLauncher) async {
        // Give the initial window & SwiftUI scene a moment to mount cleanly.
        try? await Task.sleep(for: .milliseconds(350))

        let script: QAScenarioScript
        switch Self.resolveScript(scriptArg) {
        case .success(let resolved):
            script = resolved
        case .failure(let error):
            log("[QA-HARNESS] START script=\(scriptArg) steps=0")
            log("[QA-HARNESS] ERROR \(error.message)")
            let nowISO = QAProcessTelemetry.iso8601Now()
            let binary = QAProcessTelemetry.binaryImageInfo
            let failedStep = QAStepReport(
                index: 0,
                name: "load-script",
                actionSummary: "resolveScript(\(scriptArg))",
                status: .fail,
                note: error.message,
                durationSeconds: 0,
                failures: [error.message]
            )
            let (overall, summary) = QAHarnessEvaluator.summarize(steps: [failedStep], memoryTimeline: [], hangs: [])
            let report = QARunReport(
                scriptName: scriptArg,
                startedAtISO8601: nowISO,
                finishedAtISO8601: nowISO,
                durationSeconds: 0,
                buildConfiguration: QAProcessTelemetry.buildConfiguration,
                deviceModel: QAProcessTelemetry.deviceModel,
                osVersion: QAProcessTelemetry.osVersion,
                isSimulator: QAProcessTelemetry.isSimulator,
                physicalMemoryMB: QAProcessTelemetry.physicalMemoryMB,
                activeProcessorCount: QAProcessTelemetry.activeProcessorCount,
                binaryImageUUID: binary.uuid,
                binarySlideHex: binary.slideHex,
                overallStatus: overall,
                summary: summary,
                steps: [failedStep]
            )
            let relPath = writeReport(report, outputArg: outputArg)
            log("[QA-HARNESS] DONE status=\(overall.rawValue) report=\(relPath)")
            return
        }

        let savedDefaults = script.isolateSaves ? snapshotIsolatedUserDefaults() : nil
        defer {
            if let savedDefaults {
                restoreIsolatedUserDefaults(savedDefaults)
            }
        }

        let runFolderName = resolveRunFolderName(scriptName: script.name, outputArg: outputArg)
        let runDirectory = Self.qaRootDirectory().appendingPathComponent(runFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: runDirectory, withIntermediateDirectories: true)

        let startedISO = QAProcessTelemetry.iso8601Now()
        let runStartWall = CACurrentMediaTime()
        let binary = QAProcessTelemetry.binaryImageInfo
        let watchdog = QAStallWatchdog()
        activeWatchdog = watchdog
        defer { activeWatchdog = nil }
        watchdog.start(thresholdMs: script.hangThresholdMs, runStart: runStartWall)

        log("[QA-HARNESS] START script=\(script.name) steps=\(script.steps.count)")

        var stepReports: [QAStepReport] = []
        var screenshots: [String] = []
        activeMemoryTimeline = []
        activeStepIndex = 0
        activeStepName = "init"
        activeStepPeakMemoryMB = 0.0
        activeStepMinAvailableMB = nil

        // Periodic background sampler tracking memory/CPU timeline & per-step peaks.
        let sampleInterval = script.sampleIntervalSeconds
        let samplerTask = Task { @MainActor [weak self] in
            var prevCPU = QAProcessTelemetry.cpuSnapshot()
            while !Task.isCancelled {
                guard let self else { break }
                let mem = QAProcessTelemetry.memorySnapshot()
                let nowCPU = QAProcessTelemetry.cpuSnapshot()
                let cpuPct = QAProcessTelemetry.cpuPercent(from: prevCPU, to: nowCPU)
                prevCPU = nowCPU
                let elapsed = max(0, CACurrentMediaTime() - runStartWall)
                self.activeMemoryTimeline.append(QAMemorySample(
                    elapsedSeconds: elapsed,
                    stepIndex: self.activeStepIndex,
                    stepName: self.activeStepName,
                    physFootprintMB: mem.physFootprintMB,
                    availableMemoryMB: mem.availableMB,
                    compressedMB: mem.compressedMB,
                    cpuPercent: cpuPct,
                    thermalState: QAProcessTelemetry.thermalStateName()
                ))
                self.activeStepPeakMemoryMB = max(self.activeStepPeakMemoryMB, mem.physFootprintMB)
                if let avail = mem.availableMB {
                    self.activeStepMinAvailableMB = self.activeStepMinAvailableMB.map { min($0, avail) } ?? avail
                }
                try? await Task.sleep(for: .milliseconds(Int((sampleInterval * 1_000).rounded())))
            }
        }

        startFrameSampling()

        for (index, step) in script.steps.enumerated() {
            activeStepIndex = index
            activeStepName = step.name
            watchdog.setStep(index: index, name: step.name)

            let startMem = QAProcessTelemetry.memorySnapshot()
            let startCPU = QAProcessTelemetry.cpuSnapshot()
            let startWall = CACurrentMediaTime()
            let buildsBefore = Map3DSceneBuildLog.shared.times.count

            activeStepPeakMemoryMB = startMem.physFootprintMB
            activeStepMinAvailableMB = startMem.availableMB
            resetStepFrameIntervals()
            if case .inspect = step.action {
                // Preserve the active FrameTimeRecorder segment so `inspect`
                // snapshots accumulated subsystem timings instead of an empty window.
            } else {
                FrameTimeRecorder.shared.restart()
            }

            let outcome = await runAction(
                step.action,
                launcher: launcher,
                runDirectory: runDirectory,
                runFolderName: runFolderName
            )

            // Capture optional per-step screenshot if requested on the step itself.
            var screenshotPath = outcome.screenshotPath
            if let extraShot = step.captureScreenshot, !extraShot.isEmpty {
                if let captured = await captureScreenshot(named: extraShot, runDirectory: runDirectory, runFolderName: runFolderName) {
                    screenshotPath = captured
                }
            }
            if let screenshotPath, !screenshots.contains(screenshotPath) {
                screenshots.append(screenshotPath)
            }

            let endWall = CACurrentMediaTime()
            let duration = max(0, endWall - startWall)
            let endMem = QAProcessTelemetry.memorySnapshot()
            let endCPU = QAProcessTelemetry.cpuSnapshot()
            let cpuPercent = QAProcessTelemetry.cpuPercent(from: startCPU, to: endCPU)

            activeStepPeakMemoryMB = max(activeStepPeakMemoryMB, endMem.physFootprintMB)
            if let avail = endMem.availableMB {
                activeStepMinAvailableMB = activeStepMinAvailableMB.map { min($0, avail) } ?? avail
            }

            let segment = FrameTimeRecorder.shared.snapshot()
            let allBuilds = Map3DSceneBuildLog.shared.times
            let newBuilds = allBuilds.count > buildsBefore ? Array(allBuilds.suffix(allBuilds.count - buildsBefore)) : []
            let subsystemTimings = outcome.inspection?.subsystemTimings
                ?? QASubsystemTimings.make(segment: segment, buildTimes: newBuilds)

            let frameMetrics = QAStepFrameMetrics.from(
                frameIntervalsMs: stepFrameIntervalsMs,
                durationSeconds: duration,
                cpuStats: segment?.cpu,
                gpuStats: segment?.gpu
            )

            let leakSlope = outcome.cycleEndFootprintsMB.flatMap(QAStepMemoryMetrics.linearSlope(of:))
            let memoryMetrics = QAStepMemoryMetrics(
                startMB: startMem.physFootprintMB,
                endMB: endMem.physFootprintMB,
                deltaMB: endMem.physFootprintMB - startMem.physFootprintMB,
                peakMB: activeStepPeakMemoryMB,
                minAvailableMB: activeStepMinAvailableMB,
                internalMB: endMem.internalMB,
                compressedMB: endMem.compressedMB,
                residentMB: endMem.residentMB,
                leakSlopeMBPerCycle: leakSlope,
                cycleEndFootprintsMB: outcome.cycleEndFootprintsMB
            )

            let worldStats = outcome.inspection?.worldStats ?? captureWorldStats(launcher: launcher)
            let stepHangs = watchdog.eventsForStep(index: index)
            let maxHangMs = stepHangs.map(\.durationMs).max() ?? 0

            let finalStatus: QAStepStatus
            var failures: [String] = []
            var warnings: [String] = []
            var note = outcome.note

            switch outcome.kind {
            case .skipped(let reason):
                finalStatus = .skipped
                note = reason
            case .failed(let reason):
                finalStatus = .fail
                failures = [reason]
                note = reason
            case .succeeded:
                let eval = QAHarnessEvaluator.evaluate(
                    expectation: step.expect,
                    frameMetrics: frameMetrics,
                    memory: memoryMetrics,
                    cpuPercent: cpuPercent,
                    hangCount: stepHangs.count,
                    maxHangMs: maxHangMs,
                    worldStats: worldStats
                )
                finalStatus = eval.status
                warnings = eval.warnings
                failures = eval.failures
            }

            let report = QAStepReport(
                index: index,
                name: step.name,
                actionSummary: step.action.summaryText,
                status: finalStatus,
                note: note,
                durationSeconds: duration,
                worldStats: worldStats,
                frameMetrics: frameMetrics,
                memory: memoryMetrics,
                cpuPercent: cpuPercent,
                thermalState: QAProcessTelemetry.thermalStateName(),
                scene3DBuildLogs: subsystemTimings?.scene3DBuildLogs ?? [],
                subsystemTimings: subsystemTimings,
                inspection: outcome.inspection,
                hangCount: stepHangs.count,
                maxHangMs: maxHangMs,
                failures: failures,
                warnings: warnings,
                screenshotPath: screenshotPath
            )
            stepReports.append(report)

            let p99Text = frameMetrics.map { String(format: "%.1f", $0.p99Ms) } ?? "-"
            let peakText = String(format: "%.1f", memoryMetrics.peakMB)
            let cpuText = String(format: "%.1f", cpuPercent)
            log(
                "[QA-HARNESS] STEP \(index + 1)/\(script.steps.count) \(step.name) status=\(finalStatus.rawValue) p99=\(p99Text)ms peakMB=\(peakText) cpu=\(cpuText)% hangs=\(stepHangs.count)"
            )
        }

        stopFrameSampling()
        samplerTask.cancel()
        let allHangs = watchdog.stop()
        let finishedISO = QAProcessTelemetry.iso8601Now()
        let totalDuration = max(0, CACurrentMediaTime() - runStartWall)

        let memoryTimeline = activeMemoryTimeline
        let (overallStatus, summary) = QAHarnessEvaluator.summarize(
            steps: stepReports,
            memoryTimeline: memoryTimeline,
            hangs: allHangs
        )
        let runReport = QARunReport(
            scriptName: script.name,
            scriptDescription: script.description,
            startedAtISO8601: startedISO,
            finishedAtISO8601: finishedISO,
            durationSeconds: totalDuration,
            buildConfiguration: QAProcessTelemetry.buildConfiguration,
            deviceModel: QAProcessTelemetry.deviceModel,
            osVersion: QAProcessTelemetry.osVersion,
            isSimulator: QAProcessTelemetry.isSimulator,
            physicalMemoryMB: QAProcessTelemetry.physicalMemoryMB,
            activeProcessorCount: QAProcessTelemetry.activeProcessorCount,
            binaryImageUUID: binary.uuid,
            binarySlideHex: binary.slideHex,
            overallStatus: overallStatus,
            summary: summary,
            steps: stepReports,
            memoryTimeline: memoryTimeline,
            hangs: allHangs,
            screenshots: screenshots
        )

        let relReportPath = writeReport(runReport, outputArg: runFolderName)
        log("[QA-HARNESS] DONE status=\(overallStatus.rawValue) report=\(relReportPath)")
    }

    // MARK: - Step Action Execution

    private struct ActionOutcome {
        enum Kind {
            case succeeded
            case skipped(String)
            case failed(String)
        }

        let kind: Kind
        var note: String?
        var screenshotPath: String?
        var cycleEndFootprintsMB: [Double]?
        var inspection: QAStepInspection?

        static func ok(
            note: String? = nil,
            screenshotPath: String? = nil,
            cycleEndFootprintsMB: [Double]? = nil,
            inspection: QAStepInspection? = nil
        ) -> ActionOutcome {
            ActionOutcome(
                kind: .succeeded,
                note: note,
                screenshotPath: screenshotPath,
                cycleEndFootprintsMB: cycleEndFootprintsMB,
                inspection: inspection
            )
        }

        static func skipped(_ reason: String) -> ActionOutcome {
            ActionOutcome(kind: .skipped(reason), note: reason)
        }

        static func failed(_ reason: String) -> ActionOutcome {
            ActionOutcome(kind: .failed(reason), note: reason)
        }
    }

    private func runAction(
        _ action: QAStepAction,
        launcher: GameLauncher,
        runDirectory: URL,
        runFolderName: String
    ) async -> ActionOutcome {
        switch action {
        case .openSaveCopy(let slot, let stagedFile):
            return await executeOpenSaveCopy(slot: slot, stagedFile: stagedFile, launcher: launcher)

        case .openNewGame(let region, let realistic, let buyLines, let buyAll):
            return await executeOpenNewGame(
                region: region,
                realistic: realistic,
                buyLines: buyLines,
                buyAll: buyAll,
                launcher: launcher
            )

        case .openDemo(let time, let paused):
            return await executeOpenDemo(time: time, paused: paused, launcher: launcher)

        case .setSpeed(let speed):
            guard let session = launcher.session else { return .failed("No active session") }
            guard let parsed = QAHarnessParsers.parseSpeed(speed) else {
                return .failed("Unknown speed '\(speed)'")
            }
            session.setSpeed(parsed)
            return .ok(note: "speed=\(parsed.rawValue)")

        case .wait(let seconds, let simMinutes):
            return await executeWait(seconds: seconds, simMinutes: simMinutes, launcher: launcher)

        case .camera2D(let lat, let lon, let zoom, let panDeltaLat, let panDeltaLon, let panDuration):
            return await executeCamera2D(
                latitude: lat,
                longitude: lon,
                zoom: zoom,
                panDeltaLat: panDeltaLat,
                panDeltaLon: panDeltaLon,
                panDurationSeconds: panDuration,
                launcher: launcher
            )

        case .selectStation(let query):
            return executeSelectStation(query: query, launcher: launcher)

        case .selectLine(let query):
            return executeSelectLine(query: query, launcher: launcher)

        case .selectTrain(let query):
            return executeSelectTrain(query: query, launcher: launcher)

        case .clearSelection:
            guard let session = launcher.session else { return .failed("No active session") }
            session.clearSelection()
            return .ok()

        case .setMapLayer(let layer, let enabled):
            return executeSetMapLayer(layer: layer, enabled: enabled)

        case .openPanel(let panel):
            guard let session = launcher.session else { return .failed("No active session") }
            let normalized = panel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if (normalized == "station" || normalized == "stations"), session.selectedStationID == nil,
               let firstStation = session.world.stations.first(where: { !$0.isDepot }) ?? session.world.stations.first {
                session.selectStation(firstStation.id)
            }
            guard let opener = openPanel else { return .failed("Panel hook not ready") }
            guard opener(panel) else { return .failed("Unknown panel '\(panel)'") }
            try? await Task.sleep(for: .milliseconds(350))
            return .ok(note: "panel=\(panel)")

        case .closePanel:
            closePanel?()
            try? await Task.sleep(for: .milliseconds(300))
            return .ok()

        case .open3D(let waitReadySeconds):
            return await executeOpen3D(waitReadySeconds: waitReadySeconds ?? 20.0, launcher: launcher)

        case .close3D:
            close3D?()
            try? await Task.sleep(for: .milliseconds(450))
            return .ok()

        case .camera3D(let mode, let durationSeconds):
            return await executeCamera3D(mode: mode, durationSeconds: durationSeconds)

        case .followTrain3D(let cabView, let durationSeconds):
            return await executeFollowTrain3D(cabView: cabView ?? false, durationSeconds: durationSeconds, launcher: launcher)

        case .toggle3DLoop(let iterations, let holdSeconds, let settleAfterCloseSeconds):
            return await executeToggle3DLoop(
                iterations: iterations,
                holdSeconds: holdSeconds,
                settleAfterCloseSeconds: settleAfterCloseSeconds,
                launcher: launcher
            )

        case .inspect:
            let inspection = captureInspection(launcher: launcher)
            return .ok(note: "inspected", inspection: inspection)

        case .screenshot(let name):
            guard let path = await captureScreenshot(named: name, runDirectory: runDirectory, runFolderName: runFolderName) else {
                return .failed("Failed to capture screenshot '\(name)'")
            }
            return .ok(note: path, screenshotPath: path)

        case .simulateMemoryWarning:
            // Decision 1699: exercises app-side low-memory observers inside
            // DEBUG / QA_HARNESS builds without relying on private APIs.
            NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
            try? await Task.sleep(for: .milliseconds(300))
            return .ok(note: "posted didReceiveMemoryWarningNotification")
        }
    }

    // MARK: - Action Implementations

    private func executeOpenSaveCopy(slot: String?, stagedFile: String?, launcher: GameLauncher) async -> ActionOutcome {
        await waitForRealWorldData(launcher: launcher, timeoutSeconds: 30)
        close3D?()
        closePanel?()
        // Decision 1699: match StartView.onAppear so region switches inside QA
        // scripts do not retain the previous region's built 3D scene in cache.
        Map3DSceneCache.shared.clear()

        let saveData: Data
        let sourceLabel: String

        if let stagedFile {
            guard let rel = Self.safeRelativePath(stagedFile) else {
                return .failed("Invalid stagedFile path '\(stagedFile)'")
            }
            let roots = [Self.qaRootDirectory(), Self.documentsQADirectory()].compactMap { $0 }
            guard let url = roots.map({ $0.appendingPathComponent(rel) }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
                return .failed("Staged save file not found: '\(stagedFile)'")
            }
            do {
                saveData = try Data(contentsOf: url)
                sourceLabel = "staged:\(rel)"
            } catch {
                return .failed("Could not read staged save '\(stagedFile)': \(error.localizedDescription)")
            }
        } else {
            guard let standard = try? SaveLibrary.standard() else {
                return .skipped("Standard player save library is unavailable")
            }
            let entries = standard.entries()
            let chosen: SaveLibrary.Entry?
            let slotNormalized = slot?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if slotNormalized == nil || slotNormalized == "" || slotNormalized == "latest" || slotNormalized == "autosave" {
                chosen = standard.newestAutosave() ?? entries.first(where: { $0.problem == nil })
            } else if let query = slotNormalized {
                chosen = entries.first { $0.problem == nil && $0.id.lowercased() == query }
                    ?? entries.first { $0.problem == nil && ($0.name?.lowercased() == query) }
                    ?? entries.first { $0.problem == nil && (($0.name?.lowercased().contains(query) ?? false) || $0.id.lowercased().contains(query)) }
            } else {
                chosen = nil
            }
            guard let entry = chosen else {
                return .skipped("No matching player save found for slot '\(slot ?? "latest")'")
            }
            let sourceURL = standard.directory.appendingPathComponent(entry.id)
            do {
                // Read-only copy of bytes into memory; standard player save folder is never modified.
                saveData = try Data(contentsOf: sourceURL)
                sourceLabel = "copy:\(entry.name ?? entry.id)"
            } catch {
                return .failed("Could not read player save '\(entry.id)': \(error.localizedDescription)")
            }
        }

        if let task = launcher.importSave(saveData) {
            await task.value
        }
        await waitForSessionAndHooks(launcher: launcher, timeoutSeconds: 15)
        guard launcher.session != nil else {
            return .failed("Save '\(sourceLabel)' failed to open: \(launcher.message?.text ?? "unknown error")")
        }
        return .ok(note: sourceLabel)
    }

    private func executeOpenNewGame(
        region: String,
        realistic: Bool,
        buyLines: [String]?,
        buyAll: Bool?,
        launcher: GameLauncher
    ) async -> ActionOutcome {
        guard let target = QAHarnessParsers.parseRegion(region) else {
            return .failed("Unknown region '\(region)'")
        }
        await waitForRealWorldData(launcher: launcher, timeoutSeconds: 30)
        close3D?()
        closePanel?()
        // Decision 1699: match StartView.onAppear so region switches inside QA
        // scripts do not retain the previous region's built 3D scene in cache.
        Map3DSceneCache.shared.clear()

        let previousRules = launcher.newGameOptions.rules
        let previousDemoMode = launcher.isDemoMode
        launcher.newGameOptions.rules = realistic ? .realistic : .simple
        let needsDemoUnlock = (buyLines != nil) || (buyAll == true)
        if needsDemoUnlock || target != .blank {
            launcher.isDemoMode = true
        }
        defer {
            launcher.newGameOptions.rules = previousRules
            if !needsDemoUnlock {
                launcher.isDemoMode = previousDemoMode
            }
        }

        switch target {
        case .blank:
            launcher.startNewGame()
        case .taiwan:
            launcher.startWholeTaiwan()
        case .overseas(let city, let start):
            guard launcher.overseasGrounds.contains(where: { $0.city == city }) else {
                return .skipped("Map pack for '\(region)' (\(city.rawValue)) is not available on this device")
            }
            let started = launcher.startOverseasMap(city, wholeMap: true, start: start)
            if !started {
                return .failed("Could not open overseas map '\(region)': \(launcher.message?.text ?? "unknown")")
            }
        }

        await waitForSessionAndHooks(launcher: launcher, timeoutSeconds: 15)
        guard let session = launcher.session else {
            return .failed("New game '\(region)' did not produce an active session")
        }

        var boughtCount = 0
        if buyAll == true {
            for line in session.buyableRealLines {
                if session.acquireRealLine(session.realLineOffer(for: line)) {
                    boughtCount += 1
                }
            }
        } else if let buyLines, !buyLines.isEmpty {
            for query in buyLines {
                let lowered = query.lowercased()
                if let match = session.buyableRealLines.first(where: { $0.id.lowercased() == lowered })
                    ?? session.buyableRealLines.first(where: {
                        $0.id.lowercased().contains(lowered)
                            || $0.english.lowercased().contains(lowered)
                            || $0.chinese.lowercased().contains(lowered)
                            || $0.network.lowercased() == lowered
                    }) {
                    if session.acquireRealLine(session.realLineOffer(for: match)) {
                        boughtCount += 1
                    }
                }
            }
        }

        try? await Task.sleep(for: .milliseconds(300))
        let note = boughtCount > 0 ? "region=\(region), bought=\(boughtCount)" : "region=\(region)"
        return .ok(note: note)
    }

    private func executeOpenDemo(time: String?, paused: Bool?, launcher: GameLauncher) async -> ActionOutcome {
        close3D?()
        closePanel?()
        if let time {
            if let task = launcher.openDemo(at: time, paused: paused ?? false) {
                await task.value
            } else {
                return .failed("Invalid demo time '\(time)' (expected HH:MM)")
            }
        } else {
            launcher.openDemo()
            if paused == true {
                launcher.session?.setSpeed(.paused)
            }
        }
        await waitForSessionAndHooks(launcher: launcher, timeoutSeconds: 10)
        guard launcher.session != nil else {
            return .failed("Demo did not open")
        }
        return .ok(note: "demo opened")
    }

    private func executeWait(seconds: Double?, simMinutes: Int?, launcher: GameLauncher) async -> ActionOutcome {
        if let simMinutes, simMinutes > 0, let session = launcher.session {
            let startSim = session.world.clock.now.seconds
            let targetSim = startSim + Int64(simMinutes) * 60
            let maxWall = max(seconds ?? 30.0, 5.0)
            let deadline = CACurrentMediaTime() + maxWall
            while CACurrentMediaTime() < deadline {
                if session.world.clock.now.seconds >= targetSim {
                    break
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return .ok(note: "simAdvanced=\((session.world.clock.now.seconds - startSim) / 60)m")
        }
        let duration = max(0, seconds ?? 1.0)
        if duration > 0 {
            try? await Task.sleep(for: .milliseconds(Int((duration * 1_000).rounded())))
        }
        return .ok()
    }

    private func executeCamera2D(
        latitude: Double?,
        longitude: Double?,
        zoom: Double?,
        panDeltaLat: Double?,
        panDeltaLon: Double?,
        panDurationSeconds: Double?,
        launcher: GameLauncher
    ) async -> ActionOutcome {
        guard let session = launcher.session else { return .failed("No active session") }
        // Wait briefly for MapView to initialize its PlanCamera.
        for _ in 0..<40 where camera2D?() == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard var current = camera2D?(), let move2D else {
            return .failed("2D camera hook is unavailable")
        }
        let frame = RealWorldFrame(world: session.world)

        if latitude != nil || longitude != nil || zoom != nil {
            current = QAHarnessParsers.planCamera2D(
                from: current,
                in: frame,
                latitude: latitude,
                longitude: longitude,
                zoom: zoom
            )
            move2D(current)
            try? await Task.sleep(for: .milliseconds(150))
        }

        let dLat = panDeltaLat ?? 0
        let dLon = panDeltaLon ?? 0
        if dLat != 0 || dLon != 0 || (panDurationSeconds ?? 0) > 0 {
            let duration = max(0.2, panDurationSeconds ?? 2.0)
            let effectiveLat = (dLat == 0 && dLon == 0) ? 0.01 : dLat
            let effectiveLon = (dLat == 0 && dLon == 0) ? 0.015 : dLon
            let startCamera = current
            await animateDisplayLink(durationSeconds: duration) { progress in
                let next = QAHarnessParsers.pannedCamera2D(
                    from: startCamera,
                    in: frame,
                    deltaLat: effectiveLat,
                    deltaLon: effectiveLon,
                    progress: progress
                )
                move2D(next)
            }
        }
        return .ok()
    }

    private func executeSelectStation(query: String, launcher: GameLauncher) -> ActionOutcome {
        guard let session = launcher.session else { return .failed("No active session") }
        let stations = session.world.stations
        guard !stations.isEmpty else { return .skipped("World has no stations") }
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let chosen: Station?
        if key == "busiest" {
            let waitingByStation = Dictionary(
                uniqueKeysWithValues: session.world.passengers.map { ($0.station, $0.waitingCount) }
            )
            chosen = stations
                .filter { !$0.isDepot }
                .max { lhs, rhs in
                    let lw = waitingByStation[lhs.id] ?? 0
                    let rw = waitingByStation[rhs.id] ?? 0
                    if lw != rw { return lw < rw }
                    return lhs.id > rhs.id
                } ?? stations.first
        } else if key == "first" {
            chosen = stations.first(where: { !$0.isDepot }) ?? stations.first
        } else {
            chosen = stations.first { $0.name.lowercased().contains(key) }
        }
        guard let station = chosen else {
            return .failed("Station matching '\(query)' not found")
        }
        session.selectStation(station.id)
        return .ok(note: "station=\(station.name)")
    }

    private func executeSelectLine(query: String, launcher: GameLauncher) -> ActionOutcome {
        guard let session = launcher.session else { return .failed("No active session") }
        let lines = session.world.lines
        guard !lines.isEmpty else { return .skipped("World has no lines") }
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let chosen: ServiceLine?
        if key == "busiest" {
            let waitingByStation = Dictionary(
                uniqueKeysWithValues: session.world.passengers.map { ($0.station, $0.waitingCount) }
            )
            chosen = lines.max { lhs, rhs in
                if lhs.assignedTrains.count != rhs.assignedTrains.count {
                    return lhs.assignedTrains.count < rhs.assignedTrains.count
                }
                let lw = lhs.stops.reduce(Int64(0)) { $0 + (waitingByStation[$1] ?? 0) }
                let rw = rhs.stops.reduce(Int64(0)) { $0 + (waitingByStation[$1] ?? 0) }
                if lw != rw { return lw < rw }
                return lhs.id > rhs.id
            }
        } else if key == "first" {
            chosen = lines.first
        } else {
            chosen = lines.first { $0.name.lowercased().contains(key) }
        }
        guard let line = chosen else {
            return .failed("Line matching '\(query)' not found")
        }
        session.selectLine(line.id)
        return .ok(note: "line=\(line.name)")
    }

    private func executeSelectTrain(query: String, launcher: GameLauncher) -> ActionOutcome {
        guard let session = launcher.session else { return .failed("No active session") }
        let trains = session.world.trains
        guard !trains.isEmpty else { return .skipped("World has no trains") }
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let chosen: Train?
        if key == "running" {
            chosen = trains.first(where: { $0.position != nil }) ?? trains.first
        } else if key == "first" {
            chosen = trains.first
        } else if let idx = Int(key), trains.indices.contains(idx) {
            chosen = trains[idx]
        } else {
            chosen = trains.first { $0.name.lowercased().contains(key) }
        }
        guard let train = chosen else {
            return .failed("Train matching '\(query)' not found")
        }
        session.selectTrain(train.id)
        return .ok(note: "train=\(train.name)")
    }

    private func executeSetMapLayer(layer: String, enabled: Bool) -> ActionOutcome {
        let key = layer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        let defaults = UserDefaults.standard
        switch key {
        case "stationnames", "names":
            defaults.set(enabled, forKey: "mapShowsStationNames")
        case "waitingcounts", "waiting":
            defaults.set(enabled, forKey: "mapShowsWaitingCounts")
        case "catchmentrings", "catchments", "catchment":
            defaults.set(enabled, forKey: "mapShowsCatchmentRings")
        case "faresandstamps", "fares":
            defaults.set(enabled, forKey: "mapShowsFaresAndStamps")
        case "tracknumbers", "tracks":
            defaults.set(enabled, forKey: "mapShowsTrackNumbers")
        default:
            let mode: PopTravelMode? = switch key {
            case "population", "people": .population
            case "travel", "traveldemand": .travel
            case "movement", "demandchange": .movement
            case "landuse": .landUse
            case "landvalue": .landValue
            case "coverage": .coverage
            case "zoning": .zoning
            case "terrain", "height": .terrain
            case "sectionflow", "passengerload", "load": .sectionFlow
            default: PopTravelMode(rawValue: layer)
            }
            guard let mode else {
                return .failed("Unknown map layer '\(layer)'")
            }
            if enabled {
                defaults.set(mode.rawValue, forKey: "mapPopTravelMode")
            } else if defaults.string(forKey: "mapPopTravelMode") == mode.rawValue {
                defaults.set("", forKey: "mapPopTravelMode")
            }
        }
        return .ok(note: "\(layer)=\(enabled)")
    }

    private func executeOpen3D(waitReadySeconds: Double, launcher: GameLauncher) async -> ActionOutcome {
        guard launcher.session != nil else { return .failed("No active session") }
        guard let open3D else { return .failed("3D open hook is unavailable") }
        open3D()
        let deadline = CACurrentMediaTime() + max(2.0, waitReadySeconds)
        while CACurrentMediaTime() < deadline {
            if let view = view3D, view.ground != nil {
                try? await Task.sleep(for: .milliseconds(450))
                return .ok(note: "3D scene ready")
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if view3D != nil {
            return .ok(note: "3D view mounted (scene still streaming)")
        }
        return .failed("Timed out waiting for 3D view after \(String(format: "%.1fs", waitReadySeconds))")
    }

    private func executeCamera3D(mode: String, durationSeconds: Double) async -> ActionOutcome {
        guard let parsedMode = QAHarnessParsers.parseCamera3DMode(mode) else {
            return .failed("Unknown camera3D mode '\(mode)'")
        }
        guard let view = view3D else {
            return .failed("3D view is not open")
        }
        let startCamera = view.camera
        let duration = max(0.2, durationSeconds)
        await animateDisplayLink(durationSeconds: duration) { [weak view] progress in
            guard let view else { return }
            view.camera = QAHarnessParsers.camera3D(from: startCamera, mode: parsedMode, progress: progress)
        }
        return .ok(note: "mode=\(parsedMode.rawValue)")
    }

    private func executeFollowTrain3D(cabView: Bool, durationSeconds: Double, launcher: GameLauncher) async -> ActionOutcome {
        guard let session = launcher.session else { return .failed("No active session") }
        guard let train = session.followedTrain ?? session.world.trains.first(where: { $0.position != nil }) else {
            return .skipped("No running train available to follow in 3D")
        }
        UserDefaults.standard.set(
            (cabView ? Map3DFollow.View.cab : Map3DFollow.View.back).rawValue,
            forKey: "map3DFollowView"
        )
        session.followTrain(train.id)
        if isShowing3D?() != true {
            let openResult = await executeOpen3D(waitReadySeconds: 20.0, launcher: launcher)
            if case .failed = openResult.kind { return openResult }
        }
        try? await Task.sleep(for: .milliseconds(Int((max(0.5, durationSeconds) * 1_000).rounded())))
        return .ok(note: "followed=\(train.name), cab=\(cabView)")
    }

    private func executeToggle3DLoop(
        iterations: Int,
        holdSeconds: Double,
        settleAfterCloseSeconds: Double,
        launcher: GameLauncher
    ) async -> ActionOutcome {
        guard launcher.session != nil else { return .failed("No active session") }
        let count = max(1, iterations)
        var cycleFootprints: [Double] = []
        for cycle in 0..<count {
            let opened = await executeOpen3D(waitReadySeconds: 25.0, launcher: launcher)
            if case .failed(let reason) = opened.kind {
                return .failed("Cycle \(cycle + 1)/\(count) open3D failed: \(reason)")
            }
            if holdSeconds > 0 {
                _ = await executeCamera3D(mode: "orbit", durationSeconds: holdSeconds)
            }
            close3D?()
            try? await Task.sleep(for: .milliseconds(Int((max(0.5, settleAfterCloseSeconds) * 1_000).rounded())))
            let mem = QAProcessTelemetry.memorySnapshot()
            cycleFootprints.append(mem.physFootprintMB)
        }
        let slope = QAStepMemoryMetrics.linearSlope(of: cycleFootprints)
        let slopeText = slope.map { String(format: "%.2f MB/cycle", $0) } ?? "n/a"
        return .ok(note: "cycles=\(count), slope=\(slopeText)", cycleEndFootprintsMB: cycleFootprints)
    }

    // MARK: - Inspection & World Snapshots

    private func captureWorldStats(launcher: GameLauncher) -> QAWorldStats? {
        guard let session = launcher.session else { return nil }
        return QAWorldStats.capture(from: session.world, in3D: isShowing3D?() ?? false)
    }

    private func captureInspection(launcher: GameLauncher) -> QAStepInspection {
        let mem = QAProcessTelemetry.memorySnapshot()
        let in3D = isShowing3D?() ?? false
        let session = launcher.session
        let worldStats = session.map { QAWorldStats.capture(from: $0.world, in3D: in3D) }

        var selection = QASelectionState()
        if let session {
            if let stationID = session.selectedStationID {
                selection.stationID = stationID.rawValue
                selection.stationName = session.world.station(id: stationID)?.name
            }
            if let lineID = session.selectedLineID {
                selection.lineID = lineID.rawValue
                selection.lineName = session.world.line(id: lineID)?.name
            }
            if let trainID = session.selectedTrainID {
                selection.trainID = trainID.rawValue
                selection.trainName = session.world.train(id: trainID)?.name
            }
            if let followed = session.followedTrain {
                selection.followedTrainID = followed.id.rawValue
            }
        }

        let frame = session.flatMap { RealWorldFrame(world: $0.world) }
        let cam2D = camera2D?().map { QACamera2DState.capture(from: $0, in: frame) }
        let cam3D: QACamera3DState? = in3D ? view3D.map { view in
            let followDesc = view.following.map { "\($0.view)" }
            return QACamera3DState.capture(from: view.camera, following: followDesc)
        } : nil

        let segment = FrameTimeRecorder.shared.snapshot()
        let builds = Map3DSceneBuildLog.shared.times
        let timings = QASubsystemTimings.make(segment: segment, buildTimes: builds)

        return QAStepInspection(
            capturedAtISO8601: QAProcessTelemetry.iso8601Now(),
            worldStats: worldStats,
            selection: selection,
            activePanel: activePanelName?(),
            camera2D: cam2D,
            camera3D: cam3D,
            simulationSpeed: session?.world.clock.speed.rawValue ?? "none",
            physFootprintMB: mem.physFootprintMB,
            availableMemoryMB: mem.availableMB,
            thermalState: QAProcessTelemetry.thermalStateName(),
            subsystemTimings: timings
        )
    }

    // MARK: - Screenshot Capture

    private func captureScreenshot(named rawName: String, runDirectory: URL, runFolderName: String) async -> String? {
        if let activeWatchdog {
            return await activeWatchdog.withSuspended {
                await self.captureScreenshotUnprotected(named: rawName, runDirectory: runDirectory, runFolderName: runFolderName)
            }
        }
        return await captureScreenshotUnprotected(named: rawName, runDirectory: runDirectory, runFolderName: runFolderName)
    }

    private func captureScreenshotUnprotected(named rawName: String, runDirectory: URL, runFolderName: String) async -> String? {
        let stem = QAHarnessParsers.sanitizedFileStem(rawName)
        let folder = runDirectory.appendingPathComponent("screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent("\(stem).png")

        let image: UIImage?
        if isShowing3D?() == true, let view3D, view3D.ground != nil {
            if let metalImage = await captureMetalViewImage(view3D, timeoutSeconds: 2.0) {
                image = metalImage
            } else {
                image = captureKeyWindowImage()
            }
        } else {
            image = captureKeyWindowImage()
        }

        guard let png = image?.pngData() else { return nil }
        do {
            try png.write(to: fileURL, options: [.atomic])
            return "\(runFolderName)/screenshots/\(stem).png"
        } catch {
            log("[QA-HARNESS] WARN screenshot write failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func captureMetalViewImage(_ view: Map3DMetalView, timeoutSeconds: Double) async -> UIImage? {
        await withCheckedContinuation { continuation in
            var resumed = false
            view.capture { image in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: image)
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int((timeoutSeconds * 1_000).rounded())))
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: nil)
            }
        }
    }

    private func captureKeyWindowImage() -> UIImage? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first(where: { !$0.isHidden })
        guard let window, window.bounds.width > 0, window.bounds.height > 0 else { return nil }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    // MARK: - Frame & Animation DisplayLinks

    private func startFrameSampling() {
        stopFrameSampling()
        lastFrameTimestamp = 0
        stepFrameIntervalsMs = []
        let target = QADisplayLinkTarget { [weak self] link in
            guard let self else { return }
            let ts = link.timestamp
            if self.lastFrameTimestamp > 0 {
                let deltaMs = (ts - self.lastFrameTimestamp) * 1_000.0
                if deltaMs.isFinite, deltaMs >= 0 {
                    self.stepFrameIntervalsMs.append(deltaMs)
                }
            }
            self.lastFrameTimestamp = ts
        }
        let link = CADisplayLink(target: target, selector: #selector(QADisplayLinkTarget.fire(_:)))
        link.add(to: .main, forMode: .common)
        frameLink = link
    }

    private func resetStepFrameIntervals() {
        lastFrameTimestamp = 0
        stepFrameIntervalsMs.removeAll(keepingCapacity: true)
    }

    private func stopFrameSampling() {
        frameLink?.invalidate()
        frameLink = nil
    }

    private func animateDisplayLink(durationSeconds: Double, step: @escaping @MainActor (Double) -> Void) async {
        await withCheckedContinuation { continuation in
            let start = CACurrentMediaTime()
            var finished = false
            let target = QADisplayLinkTarget { [weak self] link in
                guard !finished else { return }
                let progress = min(max((link.timestamp - start) / max(durationSeconds, 0.001), 0), 1)
                step(progress)
                if progress >= 1 {
                    finished = true
                    self?.animLink?.invalidate()
                    self?.animLink = nil
                    continuation.resume()
                }
            }
            let link = CADisplayLink(target: target, selector: #selector(QADisplayLinkTarget.fire(_:)))
            link.add(to: .main, forMode: .common)
            self.animLink = link
        }
    }

    // MARK: - Wait Helpers

    private func waitForRealWorldData(launcher: GameLauncher, timeoutSeconds: Double) async {
        let deadline = CACurrentMediaTime() + timeoutSeconds
        while launcher.isLoadingRealWorldData, CACurrentMediaTime() < deadline {
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private func waitForSessionAndHooks(launcher: GameLauncher, timeoutSeconds: Double) async {
        let deadline = CACurrentMediaTime() + timeoutSeconds
        while CACurrentMediaTime() < deadline {
            if launcher.session != nil, open3D != nil {
                try? await Task.sleep(for: .milliseconds(250))
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Report Persistence

    private func resolveRunFolderName(scriptName: String, outputArg: String?) -> String {
        if let outputArg, let safe = Self.safeRelativePath(outputArg) {
            return safe
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        return "\(QAHarnessParsers.sanitizedFileStem(scriptName))-\(stamp)"
    }

    @discardableResult
    private func writeReport(_ report: QARunReport, outputArg: String?) -> String {
        let qaRoot = Self.qaRootDirectory()
        let folderName = resolveRunFolderName(scriptName: report.scriptName, outputArg: outputArg)
        let runDir = qaRoot.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)

        let reportURL = runDir.appendingPathComponent("report.json")
        let summaryURL = runDir.appendingPathComponent("summary.md")
        let lastReportURL = qaRoot.appendingPathComponent("last-report.json")

        do {
            let jsonData = try report.encoded(prettyPrinted: true)
            try jsonData.write(to: reportURL, options: [.atomic])
            try jsonData.write(to: lastReportURL, options: [.atomic])
            let markdown = Data(report.markdownSummary().utf8)
            try markdown.write(to: summaryURL, options: [.atomic])
        } catch {
            log("[QA-HARNESS] ERROR failed to write report: \(error.localizedDescription)")
        }
        return "\(folderName)/report.json"
    }

    // MARK: - UserDefaults Isolation

    private static let isolatedDefaultsKeys: [String] = [
        "mapPopTravelMode",
        "mapShowsStationNames",
        "mapShowsWaitingCounts",
        "mapShowsCatchmentRings",
        "mapShowsFaresAndStamps",
        "mapShowsTrackNumbers",
        "map3DFollowView",
    ]

    private func snapshotIsolatedUserDefaults() -> [String: Any?] {
        var snapshot: [String: Any?] = [:]
        for key in Self.isolatedDefaultsKeys {
            snapshot[key] = UserDefaults.standard.object(forKey: key)
        }
        return snapshot
    }

    private func restoreIsolatedUserDefaults(_ snapshot: [String: Any?]) {
        for (key, value) in snapshot {
            if let value {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    // MARK: - Logging

    private func log(_ line: String) {
        print(line)
        fflush(stdout)
        Self.logger.notice("\(line, privacy: .public)")
    }
}

enum QAHarnessError: Error, Sendable {
    case scriptNotFound(String)
    case scriptDecodeFailed(String, String)

    var message: String {
        switch self {
        case .scriptNotFound(let name):
            return "QA script '\(name)' not found (not a built-in preset or file in QA/)"
        case .scriptDecodeFailed(let file, let detail):
            return "Failed to decode QA script '\(file)': \(detail)"
        }
    }
}

@MainActor
private final class QADisplayLinkTarget: NSObject {
    let tick: @MainActor (CADisplayLink) -> Void

    init(_ tick: @escaping @MainActor (CADisplayLink) -> Void) {
        self.tick = tick
    }

    @objc func fire(_ link: CADisplayLink) {
        tick(link)
    }
}
#endif
