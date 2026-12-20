import Foundation
import GameCore

// Decision 1251 (QA-COMMAND-HARNESS): cross-platform scenario script model,
// JSON DSL, deterministic camera/speed/region parsers, and built-in presets
// for automated on-device and Simulator QA runs. Pure Foundation + GameCore
// so Linux CI and SwiftPM unit tests validate the full contract without UIKit.

/// A complete scripted QA scenario executed inside the app under
/// `#if DEBUG || QA_HARNESS`.
public struct QAScenarioScript: Codable, Hashable, Sendable {
    public var name: String
    public var description: String
    /// When `true` (the default), the harness uses a disposable save folder
    /// and disables iCloud sync so real player saves and settings are never
    /// modified.
    public var isolateSaves: Bool
    /// Background memory & CPU sampling interval in seconds.
    public var sampleIntervalSeconds: Double
    /// Main-thread stall duration threshold in milliseconds that triggers a
    /// watchdog hang capture.
    public var hangThresholdMs: Double
    public var steps: [QAStep]

    public init(
        name: String,
        description: String = "",
        isolateSaves: Bool = true,
        sampleIntervalSeconds: Double = 1.0,
        hangThresholdMs: Double = 50.0,
        steps: [QAStep]
    ) {
        self.name = name
        self.description = description
        self.isolateSaves = isolateSaves
        self.sampleIntervalSeconds = max(0.1, sampleIntervalSeconds)
        self.hangThresholdMs = max(10.0, hangThresholdMs)
        self.steps = steps
    }

    private enum CodingKeys: String, CodingKey {
        case name, description, isolateSaves, sampleIntervalSeconds, hangThresholdMs, steps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        isolateSaves = try container.decodeIfPresent(Bool.self, forKey: .isolateSaves) ?? true
        sampleIntervalSeconds = max(0.1, try container.decodeIfPresent(Double.self, forKey: .sampleIntervalSeconds) ?? 1.0)
        hangThresholdMs = max(10.0, try container.decodeIfPresent(Double.self, forKey: .hangThresholdMs) ?? 50.0)
        steps = try container.decode([QAStep].self, forKey: .steps)
    }

    /// Encodes the script as pretty-printed sorted-key JSON.
    public func encoded(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys]
        if prettyPrinted { formatting.insert(.prettyPrinted) }
        encoder.outputFormatting = formatting
        return try encoder.encode(self)
    }

    /// Decodes a script from JSON data.
    public static func decoded(_ data: Data) throws -> QAScenarioScript {
        try JSONDecoder().decode(QAScenarioScript.self, from: data)
    }
}

/// One step inside a ``QAScenarioScript``.
public struct QAStep: Codable, Hashable, Sendable {
    public var name: String
    public var action: QAStepAction
    public var expect: QAStepExpectation?
    /// Optional screenshot stem captured automatically at the end of this step.
    public var captureScreenshot: String?

    public init(
        name: String,
        action: QAStepAction,
        expect: QAStepExpectation? = nil,
        captureScreenshot: String? = nil
    ) {
        self.name = name
        self.action = action
        self.expect = expect
        self.captureScreenshot = captureScreenshot
    }
}

/// Optional numeric and world assertions evaluated at the end of a ``QAStep``.
public struct QAStepExpectation: Codable, Hashable, Sendable {
    public var maxP95Ms: Double?
    public var maxP99Ms: Double?
    public var maxFrameMs: Double?
    /// Decision 1699: maximum allowed hitch time ratio in ms/s (Apple Tech Talk 10855: < 5 good, 5–10 noticeable, > 10 severe).
    public var maxHitchMsPerSecond: Double?
    public var maxPeakMemoryMB: Double?
    public var maxMemoryDeltaMB: Double?
    public var minAvailableMemoryMB: Double?
    public var maxLeakSlopeMBPerCycle: Double?
    public var maxCpuPercent: Double?
    public var maxHangCount: Int?
    public var maxHangMs: Double?
    public var minStations: Int?
    public var minLines: Int?
    public var minTrains: Int?
    public var require3D: Bool?
    /// Fraction of an upper limit (default `0.85`) above which a passing metric
    /// emits a `warn` status before crossing into `fail`.
    public var warnRatio: Double?

    public init(
        maxP95Ms: Double? = nil,
        maxP99Ms: Double? = nil,
        maxFrameMs: Double? = nil,
        maxHitchMsPerSecond: Double? = nil,
        maxPeakMemoryMB: Double? = nil,
        maxMemoryDeltaMB: Double? = nil,
        minAvailableMemoryMB: Double? = nil,
        maxLeakSlopeMBPerCycle: Double? = nil,
        maxCpuPercent: Double? = nil,
        maxHangCount: Int? = nil,
        maxHangMs: Double? = nil,
        minStations: Int? = nil,
        minLines: Int? = nil,
        minTrains: Int? = nil,
        require3D: Bool? = nil,
        warnRatio: Double? = nil
    ) {
        self.maxP95Ms = maxP95Ms
        self.maxP99Ms = maxP99Ms
        self.maxFrameMs = maxFrameMs
        self.maxHitchMsPerSecond = maxHitchMsPerSecond
        self.maxPeakMemoryMB = maxPeakMemoryMB
        self.maxMemoryDeltaMB = maxMemoryDeltaMB
        self.minAvailableMemoryMB = minAvailableMemoryMB
        self.maxLeakSlopeMBPerCycle = maxLeakSlopeMBPerCycle
        self.maxCpuPercent = maxCpuPercent
        self.maxHangCount = maxHangCount
        self.maxHangMs = maxHangMs
        self.minStations = minStations
        self.minLines = minLines
        self.minTrains = minTrains
        self.require3D = require3D
        self.warnRatio = warnRatio
    }
}

/// Tagged JSON action executed by the in-app QA command runner.
public enum QAStepAction: Hashable, Sendable {
    /// Opens an isolated read-only copy of an existing player save (`slot`:
    /// `nil`/`"latest"`/`"autosave"` or save name/id) or a staged JSON file
    /// under `QA/` (`stagedFile`), never overwriting real player saves.
    case openSaveCopy(slot: String? = nil, stagedFile: String? = nil)
    /// Starts a new game in `region` (`"taiwan"`, `"hongKong"`, `"fukuoka"`,
    /// `"kumamoto"`, `"nagasaki"`, `"kagoshima"`, `"sanyo"`, `"rovaniemi"`, etc.)
    /// with optional real-line acquisitions.
    case openNewGame(region: String, realistic: Bool = true, buyLines: [String]? = nil, buyAll: Bool? = nil)
    /// Opens the bundled demo layout, optionally advanced to `"HH:MM"` and paused.
    case openDemo(time: String? = nil, paused: Bool? = nil)
    /// Sets the simulation clock speed (`paused`, `1x`, `10x`, `60x`, `600x`/`normal`, `1200x`/`double`, `6000x`/`fast`).
    case setSpeed(speed: String)
    /// Waits for wall-clock `seconds` and/or `simMinutes` of in-game time.
    case wait(seconds: Double? = nil, simMinutes: Int? = nil)
    /// Positions and/or smoothly pans the 2D plan camera.
    case camera2D(
        latitude: Double? = nil,
        longitude: Double? = nil,
        zoom: Double? = nil,
        panDeltaLat: Double? = nil,
        panDeltaLon: Double? = nil,
        panDurationSeconds: Double? = nil
    )
    /// Selects a station (`"busiest"`, `"first"`, or name substring).
    case selectStation(query: String)
    /// Selects a service line (`"busiest"`, `"first"`, or name substring).
    case selectLine(query: String)
    /// Selects a train (`"first"`, `"running"`, 0-based index, or name substring).
    case selectTrain(query: String)
    /// Clears any active map selection and train follow state.
    case clearSelection
    /// Enables or disables a 2D map overlay/layer.
    case setMapLayer(layer: String, enabled: Bool)
    /// Opens a named UI panel or sheet (`lines`, `stations`, `finance`, `timetable`, `fleet`, `settings`, `diagnostics`, etc.).
    case openPanel(panel: String)
    /// Closes any active UI panel or sheet.
    case closePanel
    /// Opens the native 3D map and waits up to `waitReadySeconds` for scene upload.
    case open3D(waitReadySeconds: Double? = nil)
    /// Closes the native 3D map back to 2D.
    case close3D
    /// Drives the 3D camera smoothly along `mode` (`orbit`, `zoom_in`, `zoom_out`, `pitch`) for `durationSeconds`.
    case camera3D(mode: String, durationSeconds: Double)
    /// Follows an active train in 3D (optionally in cab view) for `durationSeconds`.
    case followTrain3D(cabView: Bool? = nil, durationSeconds: Double)
    /// Repeatedly opens 3D, orbits for `holdSeconds`, closes 3D, and settles for
    /// `settleAfterCloseSeconds`, measuring per-cycle memory footprint and leak slope.
    case toggle3DLoop(iterations: Int, holdSeconds: Double, settleAfterCloseSeconds: Double)
    /// Snapshots structured live game & runtime state into the step report.
    case inspect
    /// Captures a named PNG screenshot of the active app window.
    case screenshot(name: String)
    /// Decision 1699: posts `UIApplication.didReceiveMemoryWarningNotification`
    /// in `DEBUG || QA_HARNESS` builds to exercise the app's own memory-shedding
    /// handlers deterministically during stress runs.
    case simulateMemoryWarning

    /// Compact single-line description for logs and reports.
    public var summaryText: String {
        switch self {
        case .openSaveCopy(let slot, let stagedFile):
            if let stagedFile { return "openSaveCopy(stagedFile: \(stagedFile))" }
            return "openSaveCopy(slot: \(slot ?? "latest"))"
        case .openNewGame(let region, let realistic, let buyLines, let buyAll):
            var parts = ["region: \(region)", "realistic: \(realistic)"]
            if let buyLines, !buyLines.isEmpty { parts.append("buyLines: \(buyLines.count)") }
            if buyAll == true { parts.append("buyAll: true") }
            return "openNewGame(\(parts.joined(separator: ", ")))"
        case .openDemo(let time, let paused):
            var parts: [String] = []
            if let time { parts.append("time: \(time)") }
            if let paused { parts.append("paused: \(paused)") }
            return "openDemo(\(parts.joined(separator: ", ")))"
        case .setSpeed(let speed):
            return "setSpeed(\(speed))"
        case .wait(let seconds, let simMinutes):
            var parts: [String] = []
            if let seconds { parts.append(String(format: "%.1fs", seconds)) }
            if let simMinutes { parts.append("\(simMinutes)m sim") }
            return "wait(\(parts.joined(separator: ", ")))"
        case .camera2D(let lat, let lon, let zoom, let dLat, let dLon, let duration):
            var parts: [String] = []
            if let lat, let lon { parts.append(String(format: "%.4f,%.4f", lat, lon)) }
            if let zoom { parts.append(String(format: "z=%.1f", zoom)) }
            if let dLat, let dLon { parts.append(String(format: "pan=(%.4f,%.4f)", dLat, dLon)) }
            if let duration { parts.append(String(format: "%.1fs", duration)) }
            return "camera2D(\(parts.joined(separator: ", ")))"
        case .selectStation(let query):
            return "selectStation(\(query))"
        case .selectLine(let query):
            return "selectLine(\(query))"
        case .selectTrain(let query):
            return "selectTrain(\(query))"
        case .clearSelection:
            return "clearSelection"
        case .setMapLayer(let layer, let enabled):
            return "setMapLayer(\(layer)=\(enabled))"
        case .openPanel(let panel):
            return "openPanel(\(panel))"
        case .closePanel:
            return "closePanel"
        case .open3D(let waitReadySeconds):
            return waitReadySeconds.map { String(format: "open3D(wait: %.1fs)", $0) } ?? "open3D"
        case .close3D:
            return "close3D"
        case .camera3D(let mode, let durationSeconds):
            return String(format: "camera3D(%@, %.1fs)", mode, durationSeconds)
        case .followTrain3D(let cabView, let durationSeconds):
            return String(format: "followTrain3D(cab: %@, %.1fs)", cabView == true ? "true" : "false", durationSeconds)
        case .toggle3DLoop(let iterations, let holdSeconds, let settleAfterCloseSeconds):
            return String(format: "toggle3DLoop(x%d, hold: %.1fs, settle: %.1fs)", iterations, holdSeconds, settleAfterCloseSeconds)
        case .inspect:
            return "inspect"
        case .screenshot(let name):
            return "screenshot(\(name))"
        case .simulateMemoryWarning:
            return "simulateMemoryWarning"
        }
    }
}

extension QAStepAction: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case slot, stagedFile
        case region, realistic, buyLines, buyAll
        case time, paused
        case speed
        case seconds, simMinutes
        case latitude, longitude, zoom, panDeltaLat, panDeltaLon, panDurationSeconds
        case query
        case layer, enabled
        case panel
        case waitReadySeconds
        case mode, durationSeconds
        case cabView
        case iterations, holdSeconds, settleAfterCloseSeconds
        case name
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "openSaveCopy":
            self = .openSaveCopy(
                slot: try container.decodeIfPresent(String.self, forKey: .slot),
                stagedFile: try container.decodeIfPresent(String.self, forKey: .stagedFile)
            )
        case "openNewGame":
            self = .openNewGame(
                region: try container.decode(String.self, forKey: .region),
                realistic: try container.decodeIfPresent(Bool.self, forKey: .realistic) ?? true,
                buyLines: try container.decodeIfPresent([String].self, forKey: .buyLines),
                buyAll: try container.decodeIfPresent(Bool.self, forKey: .buyAll)
            )
        case "openDemo":
            self = .openDemo(
                time: try container.decodeIfPresent(String.self, forKey: .time),
                paused: try container.decodeIfPresent(Bool.self, forKey: .paused)
            )
        case "setSpeed":
            self = .setSpeed(speed: try container.decode(String.self, forKey: .speed))
        case "wait":
            self = .wait(
                seconds: try container.decodeIfPresent(Double.self, forKey: .seconds),
                simMinutes: try container.decodeIfPresent(Int.self, forKey: .simMinutes)
            )
        case "camera2D":
            self = .camera2D(
                latitude: try container.decodeIfPresent(Double.self, forKey: .latitude),
                longitude: try container.decodeIfPresent(Double.self, forKey: .longitude),
                zoom: try container.decodeIfPresent(Double.self, forKey: .zoom),
                panDeltaLat: try container.decodeIfPresent(Double.self, forKey: .panDeltaLat),
                panDeltaLon: try container.decodeIfPresent(Double.self, forKey: .panDeltaLon),
                panDurationSeconds: try container.decodeIfPresent(Double.self, forKey: .panDurationSeconds)
            )
        case "selectStation":
            self = .selectStation(query: try container.decode(String.self, forKey: .query))
        case "selectLine":
            self = .selectLine(query: try container.decode(String.self, forKey: .query))
        case "selectTrain":
            self = .selectTrain(query: try container.decode(String.self, forKey: .query))
        case "clearSelection":
            self = .clearSelection
        case "setMapLayer":
            self = .setMapLayer(
                layer: try container.decode(String.self, forKey: .layer),
                enabled: try container.decode(Bool.self, forKey: .enabled)
            )
        case "openPanel":
            self = .openPanel(panel: try container.decode(String.self, forKey: .panel))
        case "closePanel":
            self = .closePanel
        case "open3D":
            self = .open3D(waitReadySeconds: try container.decodeIfPresent(Double.self, forKey: .waitReadySeconds))
        case "close3D":
            self = .close3D
        case "camera3D":
            self = .camera3D(
                mode: try container.decode(String.self, forKey: .mode),
                durationSeconds: try container.decode(Double.self, forKey: .durationSeconds)
            )
        case "followTrain3D":
            self = .followTrain3D(
                cabView: try container.decodeIfPresent(Bool.self, forKey: .cabView),
                durationSeconds: try container.decode(Double.self, forKey: .durationSeconds)
            )
        case "toggle3DLoop":
            self = .toggle3DLoop(
                iterations: try container.decode(Int.self, forKey: .iterations),
                holdSeconds: try container.decode(Double.self, forKey: .holdSeconds),
                settleAfterCloseSeconds: try container.decode(Double.self, forKey: .settleAfterCloseSeconds)
            )
        case "inspect":
            self = .inspect
        case "screenshot":
            self = .screenshot(name: try container.decode(String.self, forKey: .name))
        case "simulateMemoryWarning":
            self = .simulateMemoryWarning
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown QAStepAction type '\(type)'"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .openSaveCopy(let slot, let stagedFile):
            try container.encode("openSaveCopy", forKey: .type)
            try container.encodeIfPresent(slot, forKey: .slot)
            try container.encodeIfPresent(stagedFile, forKey: .stagedFile)
        case .openNewGame(let region, let realistic, let buyLines, let buyAll):
            try container.encode("openNewGame", forKey: .type)
            try container.encode(region, forKey: .region)
            try container.encode(realistic, forKey: .realistic)
            try container.encodeIfPresent(buyLines, forKey: .buyLines)
            try container.encodeIfPresent(buyAll, forKey: .buyAll)
        case .openDemo(let time, let paused):
            try container.encode("openDemo", forKey: .type)
            try container.encodeIfPresent(time, forKey: .time)
            try container.encodeIfPresent(paused, forKey: .paused)
        case .setSpeed(let speed):
            try container.encode("setSpeed", forKey: .type)
            try container.encode(speed, forKey: .speed)
        case .wait(let seconds, let simMinutes):
            try container.encode("wait", forKey: .type)
            try container.encodeIfPresent(seconds, forKey: .seconds)
            try container.encodeIfPresent(simMinutes, forKey: .simMinutes)
        case .camera2D(let latitude, let longitude, let zoom, let panDeltaLat, let panDeltaLon, let panDurationSeconds):
            try container.encode("camera2D", forKey: .type)
            try container.encodeIfPresent(latitude, forKey: .latitude)
            try container.encodeIfPresent(longitude, forKey: .longitude)
            try container.encodeIfPresent(zoom, forKey: .zoom)
            try container.encodeIfPresent(panDeltaLat, forKey: .panDeltaLat)
            try container.encodeIfPresent(panDeltaLon, forKey: .panDeltaLon)
            try container.encodeIfPresent(panDurationSeconds, forKey: .panDurationSeconds)
        case .selectStation(let query):
            try container.encode("selectStation", forKey: .type)
            try container.encode(query, forKey: .query)
        case .selectLine(let query):
            try container.encode("selectLine", forKey: .type)
            try container.encode(query, forKey: .query)
        case .selectTrain(let query):
            try container.encode("selectTrain", forKey: .type)
            try container.encode(query, forKey: .query)
        case .clearSelection:
            try container.encode("clearSelection", forKey: .type)
        case .setMapLayer(let layer, let enabled):
            try container.encode("setMapLayer", forKey: .type)
            try container.encode(layer, forKey: .layer)
            try container.encode(enabled, forKey: .enabled)
        case .openPanel(let panel):
            try container.encode("openPanel", forKey: .type)
            try container.encode(panel, forKey: .panel)
        case .closePanel:
            try container.encode("closePanel", forKey: .type)
        case .open3D(let waitReadySeconds):
            try container.encode("open3D", forKey: .type)
            try container.encodeIfPresent(waitReadySeconds, forKey: .waitReadySeconds)
        case .close3D:
            try container.encode("close3D", forKey: .type)
        case .camera3D(let mode, let durationSeconds):
            try container.encode("camera3D", forKey: .type)
            try container.encode(mode, forKey: .mode)
            try container.encode(durationSeconds, forKey: .durationSeconds)
        case .followTrain3D(let cabView, let durationSeconds):
            try container.encode("followTrain3D", forKey: .type)
            try container.encodeIfPresent(cabView, forKey: .cabView)
            try container.encode(durationSeconds, forKey: .durationSeconds)
        case .toggle3DLoop(let iterations, let holdSeconds, let settleAfterCloseSeconds):
            try container.encode("toggle3DLoop", forKey: .type)
            try container.encode(iterations, forKey: .iterations)
            try container.encode(holdSeconds, forKey: .holdSeconds)
            try container.encode(settleAfterCloseSeconds, forKey: .settleAfterCloseSeconds)
        case .inspect:
            try container.encode("inspect", forKey: .type)
        case .screenshot(let name):
            try container.encode("screenshot", forKey: .type)
            try container.encode(name, forKey: .name)
        case .simulateMemoryWarning:
            try container.encode("simulateMemoryWarning", forKey: .type)
        }
    }
}

/// Target map region parsed from a ``QAStepAction/openNewGame`` region string.
public enum QARegionTarget: Hashable, Sendable {
    case blank
    case taiwan
    case overseas(OverseasMap, start: Int)
}

/// Supported 3D camera motion modes for ``QAStepAction/camera3D``.
public enum QACamera3DMode: String, CaseIterable, Hashable, Sendable {
    case orbit
    case zoomIn = "zoom_in"
    case zoomOut = "zoom_out"
    case pitch
    /// Decision 1699: smooth horizontal ground pan across adjacent 3D chunks.
    case pan
}

/// Cross-platform pure parsers and deterministic camera helpers shared between
/// the iOS runner and Linux unit tests.
public enum QAHarnessParsers {
    /// Parses any human-readable speed identifier into ``GameSpeed``.
    public static func parseSpeed(_ raw: String) -> GameSpeed? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "×", with: "x")
        switch normalized {
        case "paused", "pause", "0", "0x":
            return .paused
        case "1x", "x1", "1":
            return .x1
        case "10x", "x10", "10":
            return .x10
        case "60x", "x60", "60":
            return .x60
        case "normal", "600x", "x600", "600":
            return .normal
        case "double", "1200x", "x1200", "1200":
            return .double
        case "fast", "6000x", "x6000", "6000":
            return .fast
        default:
            return GameSpeed(rawValue: raw)
        }
    }

    /// Parses a region string into a ``QARegionTarget``, matching Taiwan,
    /// blank, and all overseas cities / Kyushu prefecture starts.
    public static func parseRegion(_ raw: String) -> QARegionTarget? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
        switch normalized {
        case "blank", "generated":
            return .blank
        case "taiwan", "tw", "wholetaiwan":
            return .taiwan
        case "hongkong", "hk":
            return .overseas(.hongKong, start: 0)
        case "rovaniemi", "finland", "fi":
            return .overseas(.rovaniemi, start: 0)
        case "fukuoka", "kyushu", "jp", "japan":
            return .overseas(.fukuoka, start: 0)
        case "saga":
            return .overseas(.fukuoka, start: 1)
        case "kumamoto":
            return .overseas(.fukuoka, start: 2)
        case "nagasaki":
            return .overseas(.fukuoka, start: 3)
        case "kagoshima":
            return .overseas(.fukuoka, start: 4)
        case "sanyo", "shimonoseki", "yamaguchi":
            return .overseas(.fukuoka, start: 5)
        case "oita":
            return .overseas(.fukuoka, start: 6)
        case "miyazaki":
            return .overseas(.fukuoka, start: 7)
        // Decision 1699: Kansai starts matching `kansai/pack.json`:
        // 0 Osaka, 1 Kyoto, 2 Kobe, 3 Nara, 4 Otsu, 5 Wakayama.
        case "kansai", "osaka", "keihanshin":
            return .overseas(.kansai, start: 0)
        case "kyoto":
            return .overseas(.kansai, start: 1)
        case "kobe", "hyogo":
            return .overseas(.kansai, start: 2)
        case "nara":
            return .overseas(.kansai, start: 3)
        case "otsu", "shiga":
            return .overseas(.kansai, start: 4)
        case "wakayama":
            return .overseas(.kansai, start: 5)
        default:
            return nil
        }
    }

    /// Parses a 3D camera motion mode name.
    public static func parseCamera3DMode(_ raw: String) -> QACamera3DMode? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "_")
        switch normalized {
        case "orbit": return .orbit
        case "zoom_in", "zoomin": return .zoomIn
        case "zoom_out", "zoomout": return .zoomOut
        case "pitch", "tilt": return .pitch
        case "pan", "drag": return .pan
        default: return nil
        }
    }

    /// Deterministic 3D camera pose at `progress` in `[0, 1]` along `mode`.
    public static func camera3D(from start: Map3DCamera, mode: QACamera3DMode, progress: Double) -> Map3DCamera {
        let t = Float(min(max(progress, 0), 1))
        var camera = start
        switch mode {
        case .orbit:
            camera.heading = start.heading + 2 * .pi * t
        case .zoomIn:
            let target = max(Map3DCamera.nearest, min(start.distance * 0.45, 220))
            camera.distance = start.distance + (target - start.distance) * t
        case .zoomOut:
            let target = min(Map3DCamera.farthest, max(start.distance * 2.2, 1_800))
            camera.distance = start.distance + (target - start.distance) * t
        case .pitch:
            let wave = sin(t * .pi)
            camera.distance = min(camera.distance, 420)
            camera.lean = min(max(start.lean + (Map3DCamera.mostLean - start.lean) * wave, 0), Map3DCamera.mostLean)
        case .pan:
            // Deterministic ground sweep across multiple 3D streaming chunks
            // along the camera's heading with a gentle lateral oscillation.
            let span = max(start.distance * 1.5, 900)
            let forward = span * t
            let lateral = span * 0.25 * sin(t * 2 * .pi)
            let sinH = sin(start.heading)
            let cosH = cos(start.heading)
            camera.target = Map3DPoint(
                start.target.x + sinH * forward + cosH * lateral,
                start.target.y + cosH * forward - sinH * lateral,
                start.target.z
            )
        }
        camera.distance = min(max(camera.distance, Map3DCamera.nearest), Map3DCamera.farthest)
        return camera
    }

    /// Converts a MapLibre zoom level at `latitude` into a ``PlanCamera``
    /// `pointsPerUnit` scale (the inverse of ``StationLabels/zoom(pointsPerUnit:latitude:)``).
    public static func pointsPerUnit(forZoom zoom: Double, latitude: Double) -> Double {
        let earth = 2 * Double.pi * RealWorldFrame.earthRadius * cos(latitude * .pi / 180)
        let pointsPerMetre = (512.0 * pow(2.0, zoom)) / max(earth, 1.0)
        return pointsPerMetre / Double(WorldCoordinate.unitsPerMetre)
    }

    /// Computes a new 2D ``PlanCamera`` positioned at optional `latitude`,
    /// `longitude`, and MapLibre `zoom`.
    public static func planCamera2D(
        from current: PlanCamera,
        in frame: RealWorldFrame?,
        latitude: Double?,
        longitude: Double?,
        zoom: Double?
    ) -> PlanCamera {
        var next = current
        let anchorLat = frame?.anchor.latitudeDegrees ?? 0
        if let latitude, let longitude, let frame {
            let target = frame.worldPosition(latitude: latitude, longitude: longitude)
            next = next.centered(atX: target.x, y: target.y)
        }
        if let zoom, zoom.isFinite, next.pointsPerUnit > 0 {
            let targetPPU = pointsPerUnit(forZoom: zoom, latitude: anchorLat)
            let factor = targetPPU / next.pointsPerUnit
            let centre = ScreenPoint(x: next.viewport.width / 2, y: next.viewport.height / 2)
            next = next.zoomed(by: factor, around: centre)
        }
        return next
    }

    /// Computes a smooth 2D pan step from `start` by `(deltaLat, deltaLon)`
    /// scaled by `progress` in `[0, 1]`. Works on both real-world and blank maps.
    public static func pannedCamera2D(
        from start: PlanCamera,
        in frame: RealWorldFrame?,
        deltaLat: Double,
        deltaLon: Double,
        progress: Double
    ) -> PlanCamera {
        let t = min(max(progress, 0), 1)
        if let frame {
            let startGeo = frame.coordinate(worldX: start.centerX, worldY: start.centerY)
            let target = frame.worldPosition(
                latitude: startGeo.latitude + deltaLat * t,
                longitude: startGeo.longitude + deltaLon * t
            )
            return start.centered(atX: target.x, y: target.y)
        }
        let metresPerDegree = 111_000.0
        let unitsPerMetre = Double(WorldCoordinate.unitsPerMetre)
        let dx = deltaLon * metresPerDegree * unitsPerMetre * t
        let dy = -deltaLat * metresPerDegree * unitsPerMetre * t
        return start.centered(atX: start.centerX + dx, y: start.centerY + dy)
    }

    /// Sanitizes an arbitrary screenshot/file stem into a safe filename component.
    public static func sanitizedFileStem(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return collapsed.isEmpty ? "capture" : collapsed
    }
}

/// Built-in QA scenario presets selectable directly via `-qa-script <preset>`.
public enum QAScenarioPresets {
    /// Canonical list of all built-in preset identifiers.
    public static let allNames: [String] = [
        "smoke-taiwan",
        "stress-taiwan-2d-3d",
        "active-save-stress",
        "memory-3d-toggle",
        "hk-2d-audit",
        "panels-tour",
        "all-regions-smoke",
    ]

    /// Looks up a built-in preset by name (case-insensitive, hyphen/underscore tolerant).
    public static func named(_ raw: String) -> QAScenarioScript? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "_", with: "-")
        switch key {
        case "smoke-taiwan": return smokeTaiwan
        case "stress-taiwan-2d-3d": return stressTaiwan2D3D
        case "active-save-stress": return activeSaveStress
        case "memory-3d-toggle": return memory3DToggle
        case "hk-2d-audit": return hk2DAudit
        case "panels-tour": return panelsTour
        case "all-regions-smoke": return allRegionsSmoke
        default: return nil
        }
    }

    /// Fast end-to-end smoke scenario covering 2D, selection, speed, 3D orbit,
    /// structured inspection, and screenshots.
    public static let smokeTaiwan = QAScenarioScript(
        name: "smoke-taiwan",
        description: "Fast end-to-end smoke test: open demo at 07:30, 2D pan, select busiest station, 60x, open 3D, orbit 3s, inspect, close 3D.",
        isolateSaves: true,
        sampleIntervalSeconds: 1.0,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(
                name: "open-demo",
                action: .openDemo(time: "07:30", paused: false),
                expect: QAStepExpectation(minStations: 1, minLines: 1, minTrains: 1)
            ),
            QAStep(
                name: "inspect-2d-initial",
                action: .inspect,
                captureScreenshot: "smoke-2d-initial"
            ),
            QAStep(
                name: "pan-2d",
                action: .camera2D(panDeltaLat: 0.015, panDeltaLon: 0.02, panDurationSeconds: 2.0)
            ),
            QAStep(
                name: "select-busiest-station",
                action: .selectStation(query: "busiest")
            ),
            QAStep(
                name: "speed-60x",
                action: .setSpeed(speed: "60x")
            ),
            QAStep(
                name: "run-2d-60x",
                action: .wait(seconds: 2.0)
            ),
            QAStep(
                name: "open-3d",
                action: .open3D(waitReadySeconds: 20.0),
                expect: QAStepExpectation(require3D: true)
            ),
            QAStep(
                name: "orbit-3d",
                action: .camera3D(mode: "orbit", durationSeconds: 3.0),
                expect: QAStepExpectation(require3D: true),
                captureScreenshot: "smoke-3d-orbit"
            ),
            QAStep(
                name: "inspect-3d",
                action: .inspect,
                expect: QAStepExpectation(require3D: true)
            ),
            QAStep(
                name: "close-3d",
                action: .close3D,
                expect: QAStepExpectation(require3D: false)
            ),
            QAStep(
                name: "final-screenshot",
                action: .screenshot(name: "smoke-taiwan-end")
            ),
        ]
    )

    /// High-speed 2D + 3D stress test with 6000x simulation, 3D camera moves,
    /// and a 3-cycle 3D memory toggle loop.
    public static let stressTaiwan2D3D = QAScenarioScript(
        name: "stress-taiwan-2d-3d",
        description: "High-speed 6000x stress across 2D and 3D views plus 3-cycle 3D open/close memory loop.",
        isolateSaves: true,
        sampleIntervalSeconds: 0.5,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(
                name: "open-demo",
                action: .openDemo(time: "07:30", paused: false),
                expect: QAStepExpectation(minStations: 1, minLines: 1, minTrains: 1)
            ),
            QAStep(
                name: "select-busiest-station",
                action: .selectStation(query: "busiest")
            ),
            QAStep(
                name: "select-busiest-line",
                action: .selectLine(query: "busiest")
            ),
            QAStep(
                name: "speed-6000x",
                action: .setSpeed(speed: "6000x")
            ),
            QAStep(
                name: "stress-2d-6000x",
                action: .wait(seconds: 8.0),
                captureScreenshot: "stress-2d-6000x"
            ),
            QAStep(
                name: "inspect-after-2d-stress",
                action: .inspect
            ),
            QAStep(
                name: "open-3d",
                action: .open3D(waitReadySeconds: 25.0),
                expect: QAStepExpectation(require3D: true)
            ),
            QAStep(
                name: "orbit-3d",
                action: .camera3D(mode: "orbit", durationSeconds: 4.0),
                captureScreenshot: "stress-3d-orbit"
            ),
            QAStep(
                name: "zoom-in-3d",
                action: .camera3D(mode: "zoom_in", durationSeconds: 2.5)
            ),
            QAStep(
                name: "zoom-out-3d",
                action: .camera3D(mode: "zoom_out", durationSeconds: 2.5)
            ),
            QAStep(
                name: "close-3d",
                action: .close3D
            ),
            QAStep(
                name: "toggle-3d-loop-x3",
                action: .toggle3DLoop(iterations: 3, holdSeconds: 2.0, settleAfterCloseSeconds: 2.0)
            ),
            QAStep(
                name: "inspect-final",
                action: .inspect
            ),
        ]
    )

    /// Opens an isolated read-only copy of the device's latest active player
    /// save and runs 6000x 2D + 3D + toggle stress without touching real saves.
    public static let activeSaveStress = QAScenarioScript(
        name: "active-save-stress",
        description: "Stress-tests an isolated copy of the latest active save at 6000x in 2D and 3D plus 3D toggle leak check.",
        isolateSaves: true,
        sampleIntervalSeconds: 0.5,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(
                name: "open-latest-save-copy",
                action: .openSaveCopy(slot: nil, stagedFile: nil)
            ),
            QAStep(
                name: "inspect-loaded-save",
                action: .inspect,
                captureScreenshot: "active-save-loaded"
            ),
            QAStep(
                name: "select-busiest-station",
                action: .selectStation(query: "busiest")
            ),
            QAStep(
                name: "speed-6000x",
                action: .setSpeed(speed: "6000x")
            ),
            QAStep(
                name: "stress-2d-6000x",
                action: .wait(seconds: 8.0),
                captureScreenshot: "active-save-2d-6000x"
            ),
            QAStep(
                name: "open-3d",
                action: .open3D(waitReadySeconds: 30.0)
            ),
            QAStep(
                name: "orbit-3d",
                action: .camera3D(mode: "orbit", durationSeconds: 4.0),
                captureScreenshot: "active-save-3d-orbit"
            ),
            QAStep(
                name: "zoom-in-3d",
                action: .camera3D(mode: "zoom_in", durationSeconds: 2.5)
            ),
            QAStep(
                name: "close-3d",
                action: .close3D
            ),
            QAStep(
                name: "toggle-3d-loop-x3",
                action: .toggle3DLoop(iterations: 3, holdSeconds: 2.0, settleAfterCloseSeconds: 2.5)
            ),
            QAStep(
                name: "inspect-final",
                action: .inspect
            ),
        ]
    )

    /// Dedicated 5-cycle 3D open/close memory leak and headroom check.
    public static let memory3DToggle = QAScenarioScript(
        name: "memory-3d-toggle",
        description: "Five-cycle 3D open/orbit/close/settle memory retention and leak slope probe.",
        isolateSaves: true,
        sampleIntervalSeconds: 0.5,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(
                name: "open-demo",
                action: .openDemo(time: "07:30", paused: false)
            ),
            QAStep(
                name: "baseline-inspect",
                action: .inspect
            ),
            QAStep(
                name: "toggle-3d-loop-x5",
                action: .toggle3DLoop(iterations: 5, holdSeconds: 2.5, settleAfterCloseSeconds: 2.5),
                expect: QAStepExpectation(maxLeakSlopeMBPerCycle: 25.0)
            ),
            QAStep(
                name: "post-loop-inspect",
                action: .inspect,
                captureScreenshot: "memory-3d-toggle-end"
            ),
        ]
    )

    /// Audits Hong Kong 2D rendering across Victoria Harbour, SW sea, and Lamma / HK Island.
    public static let hk2DAudit = QAScenarioScript(
        name: "hk-2d-audit",
        description: "Audits Hong Kong 2D basemap tiles across Victoria Harbour, SW waters, and Lamma / HK Island at z11-z13.",
        isolateSaves: true,
        sampleIntervalSeconds: 0.5,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(
                name: "open-hong-kong",
                action: .openNewGame(region: "hongKong", realistic: true)
            ),
            QAStep(
                name: "victoria-harbour-z12-5",
                action: .camera2D(latitude: 22.286, longitude: 114.165, zoom: 12.5),
                captureScreenshot: "hk-victoria-harbour-z12-5"
            ),
            QAStep(
                name: "wait-harbour",
                action: .wait(seconds: 2.0)
            ),
            QAStep(
                name: "sw-sea-z11-5",
                action: .camera2D(latitude: 22.215, longitude: 114.085, zoom: 11.5),
                captureScreenshot: "hk-sw-sea-z11-5"
            ),
            QAStep(
                name: "wait-sw-sea",
                action: .wait(seconds: 2.0)
            ),
            QAStep(
                name: "lamma-island-z12",
                action: .camera2D(latitude: 22.235, longitude: 114.135, zoom: 12.0),
                captureScreenshot: "hk-lamma-z12"
            ),
            QAStep(
                name: "hk-island-z13",
                action: .camera2D(latitude: 22.278, longitude: 114.175, zoom: 13.0, panDeltaLat: -0.01, panDeltaLon: 0.015, panDurationSeconds: 2.5),
                captureScreenshot: "hk-island-z13"
            ),
            QAStep(
                name: "inspect-hk",
                action: .inspect
            ),
        ]
    )

    /// Opens and closes major in-game UI panels checking hangs and memory delta.
    public static let panelsTour = QAScenarioScript(
        name: "panels-tour",
        description: "Opens and closes major management panels (lines, stations, finance, timetable, fleet, settings) checking hangs and memory.",
        isolateSaves: true,
        sampleIntervalSeconds: 0.5,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(name: "open-demo", action: .openDemo(time: "07:30", paused: false)),
            QAStep(name: "open-lines", action: .openPanel(panel: "lines"), captureScreenshot: "panel-lines"),
            QAStep(name: "wait-lines", action: .wait(seconds: 1.0)),
            QAStep(name: "close-lines", action: .closePanel),
            QAStep(name: "open-stations", action: .openPanel(panel: "stations"), captureScreenshot: "panel-stations"),
            QAStep(name: "wait-stations", action: .wait(seconds: 1.0)),
            QAStep(name: "close-stations", action: .closePanel),
            QAStep(name: "open-finance", action: .openPanel(panel: "finance"), captureScreenshot: "panel-finance"),
            QAStep(name: "wait-finance", action: .wait(seconds: 1.0)),
            QAStep(name: "close-finance", action: .closePanel),
            QAStep(name: "open-timetable", action: .openPanel(panel: "timetable"), captureScreenshot: "panel-timetable"),
            QAStep(name: "wait-timetable", action: .wait(seconds: 1.0)),
            QAStep(name: "close-timetable", action: .closePanel),
            QAStep(name: "open-fleet", action: .openPanel(panel: "fleet"), captureScreenshot: "panel-fleet"),
            QAStep(name: "wait-fleet", action: .wait(seconds: 1.0)),
            QAStep(name: "close-fleet", action: .closePanel),
            QAStep(name: "open-settings", action: .openPanel(panel: "settings"), captureScreenshot: "panel-settings"),
            QAStep(name: "wait-settings", action: .wait(seconds: 1.0)),
            QAStep(name: "close-settings", action: .closePanel),
            QAStep(name: "inspect-after-tour", action: .inspect),
        ]
    )

    /// Sequentially opens Taiwan, Hong Kong, Kyushu (Fukuoka & Kumamoto), and
    /// Rovaniemi, gracefully marking missing optional map packs as skipped.
    public static let allRegionsSmoke = QAScenarioScript(
        name: "all-regions-smoke",
        description: "Sequentially opens Taiwan, Hong Kong, Fukuoka, Kumamoto, and Rovaniemi; missing optional map packs are recorded as skipped.",
        isolateSaves: true,
        sampleIntervalSeconds: 1.0,
        hangThresholdMs: 50.0,
        steps: [
            QAStep(name: "open-taiwan", action: .openNewGame(region: "taiwan", realistic: true), captureScreenshot: "region-taiwan"),
            QAStep(name: "inspect-taiwan", action: .inspect),
            QAStep(name: "open-hong-kong", action: .openNewGame(region: "hongKong", realistic: true), captureScreenshot: "region-hong-kong"),
            QAStep(name: "inspect-hong-kong", action: .inspect),
            QAStep(name: "open-fukuoka", action: .openNewGame(region: "fukuoka", realistic: true), captureScreenshot: "region-fukuoka"),
            QAStep(name: "inspect-fukuoka", action: .inspect),
            QAStep(name: "open-kumamoto", action: .openNewGame(region: "kumamoto", realistic: true), captureScreenshot: "region-kumamoto"),
            QAStep(name: "inspect-kumamoto", action: .inspect),
            QAStep(name: "open-rovaniemi", action: .openNewGame(region: "rovaniemi", realistic: true), captureScreenshot: "region-rovaniemi"),
            QAStep(name: "inspect-rovaniemi", action: .inspect),
        ]
    )
}
