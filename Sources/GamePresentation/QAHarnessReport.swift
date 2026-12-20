import Foundation
import GameCore

// Decision 1251 (QA-COMMAND-HARNESS): cross-platform structured QA run report,
// subsystem timing breakdown, threshold evaluator, bottleneck ranking, and
// pure-Swift A/B report diff. Compiles cleanly on Linux and Apple platforms.

/// Outcome status of a single QA step or overall run.
public enum QAStepStatus: String, Codable, Hashable, Sendable {
    case pass
    case warn
    case fail
    case skipped
}

/// Snapshot of live world counters and simulation state.
public struct QAWorldStats: Codable, Hashable, Sendable {
    public var stationCount: Int
    public var lineCount: Int
    public var trainCount: Int
    public var runningTrainCount: Int
    public var waitingPassengers: Int
    public var simTimeSeconds: Int64
    public var simTimeText: String
    public var speed: String
    public var in3D: Bool
    public var isRealWorldMap: Bool

    public init(
        stationCount: Int,
        lineCount: Int,
        trainCount: Int,
        runningTrainCount: Int = 0,
        waitingPassengers: Int = 0,
        simTimeSeconds: Int64 = 0,
        simTimeText: String,
        speed: String = "paused",
        in3D: Bool,
        isRealWorldMap: Bool = false
    ) {
        self.stationCount = stationCount
        self.lineCount = lineCount
        self.trainCount = trainCount
        self.runningTrainCount = runningTrainCount
        self.waitingPassengers = waitingPassengers
        self.simTimeSeconds = simTimeSeconds
        self.simTimeText = simTimeText
        self.speed = speed
        self.in3D = in3D
        self.isRealWorldMap = isRealWorldMap
    }

    /// Captures stats directly from a ``GameWorld``.
    public static func capture(from world: GameWorld, in3D: Bool, language: DisplayLanguage = .english) -> QAWorldStats {
        let running = world.trains.reduce(0) { $0 + ($1.position != nil ? 1 : 0) }
        let waiting = world.passengers.reduce(Int64(0)) { $0 + $1.waitingCount }
        return QAWorldStats(
            stationCount: world.stations.count,
            lineCount: world.lines.count,
            trainCount: world.trains.count,
            runningTrainCount: running,
            waitingPassengers: Int(waiting),
            simTimeSeconds: world.clock.now.seconds,
            simTimeText: world.clock.shortCalendarText(in: language),
            speed: world.clock.speed.rawValue,
            in3D: in3D,
            isRealWorldMap: world.geoAnchor != nil
        )
    }
}

/// Per-step frame interval distribution and hitch counters.
public struct QAStepFrameMetrics: Codable, Hashable, Sendable {
    public var frameCount: Int
    public var fps: Double
    public var medMs: Double
    public var p95Ms: Double
    public var p99Ms: Double
    public var maxMs: Double
    public var over16ms: Int
    public var over33ms: Int
    public var over50ms: Int
    /// Decision 1699: hitch time ratio in ms/s (`Σ max(0, Δt − targetFrameMs) / totalSeconds`,
    /// targeting 60 Hz / `16.67 ms` by default). Optional for backward-compatible decoding of older reports.
    public var hitchMsPerSecond: Double?
    public var cpuMedMs: Double?
    public var cpuP95Ms: Double?
    public var gpuMedMs: Double?
    public var gpuP95Ms: Double?

    public init(
        frameCount: Int,
        fps: Double,
        medMs: Double,
        p95Ms: Double,
        p99Ms: Double,
        maxMs: Double,
        over16ms: Int,
        over33ms: Int,
        over50ms: Int,
        hitchMsPerSecond: Double? = nil,
        cpuMedMs: Double? = nil,
        cpuP95Ms: Double? = nil,
        gpuMedMs: Double? = nil,
        gpuP95Ms: Double? = nil
    ) {
        self.frameCount = frameCount
        self.fps = fps
        self.medMs = medMs
        self.p95Ms = p95Ms
        self.p99Ms = p99Ms
        self.maxMs = maxMs
        self.over16ms = over16ms
        self.over33ms = over33ms
        self.over50ms = over50ms
        self.hitchMsPerSecond = hitchMsPerSecond.map(QAMath.round2)
        self.cpuMedMs = cpuMedMs
        self.cpuP95Ms = cpuP95Ms
        self.gpuMedMs = gpuMedMs
        self.gpuP95Ms = gpuP95Ms
    }

    /// Computes exact nearest-rank frame timing percentiles from raw frame
    /// intervals in milliseconds.
    public static func from(
        frameIntervalsMs: [Double],
        durationSeconds: Double,
        targetFrameMs: Double = 1_000.0 / 60.0,
        cpuStats: FrameTimeStats? = nil,
        gpuStats: FrameTimeStats? = nil
    ) -> QAStepFrameMetrics? {
        let valid = frameIntervalsMs.filter { $0.isFinite && $0 >= 0 }
        guard !valid.isEmpty else { return nil }
        let sorted = valid.sorted()
        let count = sorted.count
        func nearestRank(_ fraction: Double) -> Double {
            let index = min(max(Int(ceil(Double(count) * fraction)) - 1, 0), count - 1)
            return QAMath.round2(sorted[index])
        }
        let totalSeconds = durationSeconds > 0 ? durationSeconds : valid.reduce(0, +) / 1_000.0
        let fps = totalSeconds > 0 ? QAMath.round1(Double(count) / totalSeconds) : 0
        var over16 = 0
        var over33 = 0
        var over50 = 0
        var totalHitchMs = 0.0
        let frameBudgetMs = max(targetFrameMs, 1.0)
        for ms in sorted {
            if ms > 16.7 { over16 += 1 }
            if ms > 33.3 { over33 += 1 }
            if ms > 50.0 { over50 += 1 }
            if ms > frameBudgetMs { totalHitchMs += ms - frameBudgetMs }
        }
        let hitchRatio = totalSeconds > 0 ? QAMath.round2(totalHitchMs / totalSeconds) : 0
        return QAStepFrameMetrics(
            frameCount: count,
            fps: fps,
            medMs: nearestRank(0.50),
            p95Ms: nearestRank(0.95),
            p99Ms: nearestRank(0.99),
            maxMs: QAMath.round2(sorted[count - 1]),
            over16ms: over16,
            over33ms: over33,
            over50ms: over50,
            hitchMsPerSecond: hitchRatio,
            cpuMedMs: cpuStats.map { QAMath.round2($0.median) },
            cpuP95Ms: cpuStats.map { QAMath.round2($0.p95) },
            gpuMedMs: gpuStats.map { QAMath.round2($0.median) },
            gpuP95Ms: gpuStats.map { QAMath.round2($0.p95) }
        )
    }
}

/// Per-step process memory metrics (in megabytes) and optional leak-loop slope.
public struct QAStepMemoryMetrics: Codable, Hashable, Sendable {
    public var startMB: Double
    public var endMB: Double
    public var deltaMB: Double
    public var peakMB: Double
    public var minAvailableMB: Double?
    public var internalMB: Double?
    public var compressedMB: Double?
    public var residentMB: Double?
    public var leakSlopeMBPerCycle: Double?
    public var cycleEndFootprintsMB: [Double]?

    public init(
        startMB: Double,
        endMB: Double,
        deltaMB: Double? = nil,
        peakMB: Double,
        minAvailableMB: Double? = nil,
        internalMB: Double? = nil,
        compressedMB: Double? = nil,
        residentMB: Double? = nil,
        leakSlopeMBPerCycle: Double? = nil,
        cycleEndFootprintsMB: [Double]? = nil
    ) {
        self.startMB = QAMath.round2(startMB)
        self.endMB = QAMath.round2(endMB)
        self.deltaMB = QAMath.round2(deltaMB ?? (endMB - startMB))
        self.peakMB = QAMath.round2(peakMB)
        self.minAvailableMB = minAvailableMB.map(QAMath.round2)
        self.internalMB = internalMB.map(QAMath.round2)
        self.compressedMB = compressedMB.map(QAMath.round2)
        self.residentMB = residentMB.map(QAMath.round2)
        self.leakSlopeMBPerCycle = leakSlopeMBPerCycle.map(QAMath.round2)
        self.cycleEndFootprintsMB = cycleEndFootprintsMB?.map(QAMath.round2)
    }

    /// Ordinary least-squares slope (MB per cycle) across sequential cycle
    /// footprints; returns `nil` when fewer than 2 samples exist.
    public static func linearSlope(of values: [Double]) -> Double? {
        guard values.count >= 2 else { return nil }
        let n = Double(values.count)
        let meanX = (n - 1) / 2.0
        let meanY = values.reduce(0, +) / n
        var numerator = 0.0
        var denominator = 0.0
        for (index, value) in values.enumerated() {
            let dx = Double(index) - meanX
            numerator += dx * (value - meanY)
            denominator += dx * dx
        }
        guard denominator > 0 else { return nil }
        return QAMath.round2(numerator / denominator)
    }
}

/// Structured timing entry for a presentation/frame-cost subsystem part.
public struct QAFrameCostPartTiming: Codable, Hashable, Sendable {
    public var part: String
    public var milliseconds: Double
    public var count: Int?
    public var longestMs: Double?

    public init(part: String, milliseconds: Double, count: Int? = nil, longestMs: Double? = nil) {
        self.part = part
        self.milliseconds = QAMath.round2(milliseconds)
        self.count = count
        self.longestMs = longestMs.map(QAMath.round2)
    }
}

/// Presentation-layer subsystem timing breakdown gathered from existing
/// ``FrameTimeSegment``, ``FrameCostReading``, and ``Map3DSceneBuildTime``
/// diagnostics without modifying `GameCore`.
public struct QASubsystemTimings: Codable, Hashable, Sendable {
    public struct FrameTimeBuckets: Codable, Hashable, Sendable {
        public var screen: String
        public var segmentSeconds: Double
        public var intervalCount: Int
        public var medianMs: Double?
        public var p95Ms: Double?
        public var p99Ms: Double?
        public var longestMs: Double?
        public var notPresentedCount: Int
        public var stallsShort50To100Ms: Int
        public var stallsLong100To250Ms: Int
        public var stallsSevereOver250Ms: Int
        public var longestStallMs: Double?
        public var longestStallAtSeconds: Double?
        public var longestStallParts: [QAFrameCostPartTiming]

        public init(
            screen: String,
            segmentSeconds: Double,
            intervalCount: Int,
            medianMs: Double?,
            p95Ms: Double?,
            p99Ms: Double?,
            longestMs: Double?,
            notPresentedCount: Int,
            stallsShort50To100Ms: Int,
            stallsLong100To250Ms: Int,
            stallsSevereOver250Ms: Int,
            longestStallMs: Double? = nil,
            longestStallAtSeconds: Double? = nil,
            longestStallParts: [QAFrameCostPartTiming] = []
        ) {
            self.screen = screen
            self.segmentSeconds = QAMath.round2(segmentSeconds)
            self.intervalCount = intervalCount
            self.medianMs = medianMs.map(QAMath.round2)
            self.p95Ms = p95Ms.map(QAMath.round2)
            self.p99Ms = p99Ms.map(QAMath.round2)
            self.longestMs = longestMs.map(QAMath.round2)
            self.notPresentedCount = notPresentedCount
            self.stallsShort50To100Ms = stallsShort50To100Ms
            self.stallsLong100To250Ms = stallsLong100To250Ms
            self.stallsSevereOver250Ms = stallsSevereOver250Ms
            self.longestStallMs = longestStallMs.map(QAMath.round2)
            self.longestStallAtSeconds = longestStallAtSeconds.map(QAMath.round2)
            self.longestStallParts = longestStallParts
        }
    }

    public struct Render3DStats: Codable, Hashable, Sendable {
        public var peakTriangles: Int
        public var peakDrawCalls: Int
        public var peakChunks: Int
        public var peakBreakdownText: String?
        public var cpuMedianMs: Double?
        public var cpuP95Ms: Double?
        public var gpuMedianMs: Double?
        public var gpuP95Ms: Double?

        public init(
            peakTriangles: Int,
            peakDrawCalls: Int,
            peakChunks: Int,
            peakBreakdownText: String? = nil,
            cpuMedianMs: Double? = nil,
            cpuP95Ms: Double? = nil,
            gpuMedianMs: Double? = nil,
            gpuP95Ms: Double? = nil
        ) {
            self.peakTriangles = peakTriangles
            self.peakDrawCalls = peakDrawCalls
            self.peakChunks = peakChunks
            self.peakBreakdownText = peakBreakdownText
            self.cpuMedianMs = cpuMedianMs.map(QAMath.round2)
            self.cpuP95Ms = cpuP95Ms.map(QAMath.round2)
            self.gpuMedianMs = gpuMedianMs.map(QAMath.round2)
            self.gpuP95Ms = gpuP95Ms.map(QAMath.round2)
        }
    }

    public struct Scene3DBuildEntry: Codable, Hashable, Sendable {
        public struct SlowStep: Codable, Hashable, Sendable {
            public var name: String
            public var seconds: Double
            public var workingSeconds: Double?

            public init(name: String, seconds: Double, workingSeconds: Double? = nil) {
                self.name = name
                self.seconds = QAMath.round3(seconds)
                self.workingSeconds = workingSeconds.map(QAMath.round3)
            }
        }

        public var why: String
        public var realWorld: Bool
        public var edges: Int
        public var chunks: Int
        public var triangles: Int
        public var readSeconds: Double
        public var buildSeconds: Double
        public var showSeconds: Double?
        public var totalSeconds: Double
        public var rebuiltChunks: Int?
        public var slowestSteps: [SlowStep]
        public var formattedLine: String

        public init(from time: Map3DSceneBuildTime, language: DisplayLanguage = .english) {
            self.why = switch time.why {
            case .first: "first"
            case .track: "track"
            case .other: "other"
            }
            self.realWorld = time.realWorld
            self.edges = time.edges
            self.chunks = time.chunks
            self.triangles = time.triangles
            self.readSeconds = QAMath.round3(time.readSeconds)
            self.buildSeconds = QAMath.round3(time.buildSeconds)
            self.showSeconds = time.showSeconds.map(QAMath.round3)
            self.totalSeconds = QAMath.round3(time.readSeconds + time.buildSeconds + (time.showSeconds ?? 0))
            self.rebuiltChunks = time.rebuiltChunks
            self.slowestSteps = time.slowest.map { SlowStep(name: $0.name, seconds: $0.seconds, workingSeconds: $0.workingSeconds) }
            self.formattedLine = time.reportLine(in: language)
        }
    }

    public var frameTimeBuckets: FrameTimeBuckets?
    public var frameCostParts: [QAFrameCostPartTiming]
    public var render3DStats: Render3DStats?
    public var scene3DBuildEntries: [Scene3DBuildEntry]
    public var scene3DBuildLogs: [String]

    public init(
        frameTimeBuckets: FrameTimeBuckets? = nil,
        frameCostParts: [QAFrameCostPartTiming] = [],
        render3DStats: Render3DStats? = nil,
        scene3DBuildEntries: [Scene3DBuildEntry] = [],
        scene3DBuildLogs: [String] = []
    ) {
        self.frameTimeBuckets = frameTimeBuckets
        self.frameCostParts = frameCostParts
        self.render3DStats = render3DStats
        self.scene3DBuildEntries = scene3DBuildEntries
        self.scene3DBuildLogs = scene3DBuildLogs
    }

    /// Builds a structured ``QASubsystemTimings`` snapshot from presentation
    /// diagnostics. Returns `nil` if no timing data is available.
    public static func make(
        segment: FrameTimeSegment?,
        buildTimes: [Map3DSceneBuildTime],
        costReading: FrameCostReading? = nil
    ) -> QASubsystemTimings? {
        var buckets: FrameTimeBuckets?
        var render3D: Render3DStats?
        var parts: [QAFrameCostPartTiming] = []

        if let segment {
            let stallParts = segment.longest?.parts.map {
                QAFrameCostPartTiming(part: $0.part, milliseconds: $0.milliseconds)
            } ?? []
            buckets = FrameTimeBuckets(
                screen: segment.context.screen.rawValue,
                segmentSeconds: segment.seconds,
                intervalCount: segment.intervals?.count ?? 0,
                medianMs: segment.intervals?.median,
                p95Ms: segment.intervals?.p95,
                p99Ms: segment.intervals?.p99,
                longestMs: segment.intervals?.longest,
                notPresentedCount: segment.notPresented,
                stallsShort50To100Ms: segment.stalls.short,
                stallsLong100To250Ms: segment.stalls.long,
                stallsSevereOver250Ms: segment.stalls.severe,
                longestStallMs: segment.longest?.milliseconds,
                longestStallAtSeconds: segment.longest?.at,
                longestStallParts: stallParts
            )
            if segment.context.screen.isPresented || segment.triangles > 0 || segment.cpu != nil || segment.gpu != nil {
                render3D = Render3DStats(
                    peakTriangles: segment.triangles,
                    peakDrawCalls: segment.drawCalls,
                    peakChunks: segment.chunks,
                    peakBreakdownText: segment.peak?.text(of: segment.triangles),
                    cpuMedianMs: segment.cpu?.median,
                    cpuP95Ms: segment.cpu?.p95,
                    gpuMedianMs: segment.gpu?.median,
                    gpuP95Ms: segment.gpu?.p95
                )
            }
            if parts.isEmpty {
                parts = stallParts
            }
        }

        if let costReading {
            parts = costReading.parts
                .sorted { $0.millisecondsPerSecond > $1.millisecondsPerSecond }
                .map {
                    QAFrameCostPartTiming(
                        part: $0.part.rawValue,
                        milliseconds: $0.millisecondsPerSecond,
                        count: $0.count,
                        longestMs: $0.longestMilliseconds
                    )
                }
        }

        let entries = buildTimes.map { Scene3DBuildEntry(from: $0) }
        let logs = entries.map(\.formattedLine)

        guard buckets != nil || render3D != nil || !parts.isEmpty || !entries.isEmpty else {
            return nil
        }
        return QASubsystemTimings(
            frameTimeBuckets: buckets,
            frameCostParts: parts,
            render3DStats: render3D,
            scene3DBuildEntries: entries,
            scene3DBuildLogs: logs
        )
    }
}

/// Snapshot of the 2D plan camera for `inspect` steps.
public struct QACamera2DState: Codable, Hashable, Sendable {
    public var centerX: Double
    public var centerY: Double
    public var pointsPerUnit: Double
    public var latitude: Double?
    public var longitude: Double?
    public var zoom: Double?

    public init(
        centerX: Double,
        centerY: Double,
        pointsPerUnit: Double,
        latitude: Double? = nil,
        longitude: Double? = nil,
        zoom: Double? = nil
    ) {
        self.centerX = QAMath.round2(centerX)
        self.centerY = QAMath.round2(centerY)
        self.pointsPerUnit = pointsPerUnit
        self.latitude = latitude
        self.longitude = longitude
        self.zoom = zoom.map(QAMath.round2)
    }

    public static func capture(from camera: PlanCamera, in frame: RealWorldFrame?) -> QACamera2DState {
        let geo = frame?.coordinate(worldX: camera.centerX, worldY: camera.centerY)
        let zoom = StationLabels.zoom(pointsPerUnit: camera.pointsPerUnit, latitude: frame?.anchor.latitudeDegrees ?? 0)
        return QACamera2DState(
            centerX: camera.centerX,
            centerY: camera.centerY,
            pointsPerUnit: camera.pointsPerUnit,
            latitude: geo?.latitude,
            longitude: geo?.longitude,
            zoom: zoom
        )
    }
}

/// Snapshot of the 3D Metal camera for `inspect` steps.
public struct QACamera3DState: Codable, Hashable, Sendable {
    public var targetX: Double
    public var targetY: Double
    public var targetZ: Double
    public var distance: Double
    public var headingRadians: Double
    public var tiltRadians: Double
    public var following: String?

    public init(
        targetX: Double,
        targetY: Double,
        targetZ: Double,
        distance: Double,
        headingRadians: Double,
        tiltRadians: Double,
        following: String? = nil
    ) {
        self.targetX = QAMath.round2(targetX)
        self.targetY = QAMath.round2(targetY)
        self.targetZ = QAMath.round2(targetZ)
        self.distance = QAMath.round2(distance)
        self.headingRadians = QAMath.round3(headingRadians)
        self.tiltRadians = QAMath.round3(tiltRadians)
        self.following = following
    }

    public static func capture(from camera: Map3DCamera, following: String? = nil) -> QACamera3DState {
        QACamera3DState(
            targetX: Double(camera.target.x),
            targetY: Double(camera.target.y),
            targetZ: Double(camera.target.z),
            distance: Double(camera.distance),
            headingRadians: Double(camera.heading),
            tiltRadians: Double(camera.tilt),
            following: following
        )
    }
}

/// Active map selection snapshot for `inspect` steps.
public struct QASelectionState: Codable, Hashable, Sendable {
    public var stationID: Int?
    public var stationName: String?
    public var lineID: Int?
    public var lineName: String?
    public var trainID: Int?
    public var trainName: String?
    public var followedTrainID: Int?

    public init(
        stationID: Int? = nil,
        stationName: String? = nil,
        lineID: Int? = nil,
        lineName: String? = nil,
        trainID: Int? = nil,
        trainName: String? = nil,
        followedTrainID: Int? = nil
    ) {
        self.stationID = stationID
        self.stationName = stationName
        self.lineID = lineID
        self.lineName = lineName
        self.trainID = trainID
        self.trainName = trainName
        self.followedTrainID = followedTrainID
    }
}

/// Structured live runtime & game-state inspection snapshot produced by ``QAStepAction/inspect``.
public struct QAStepInspection: Codable, Hashable, Sendable {
    public var capturedAtISO8601: String
    public var worldStats: QAWorldStats?
    public var selection: QASelectionState
    public var activePanel: String?
    public var camera2D: QACamera2DState?
    public var camera3D: QACamera3DState?
    public var simulationSpeed: String
    public var physFootprintMB: Double
    public var availableMemoryMB: Double?
    public var thermalState: String
    public var subsystemTimings: QASubsystemTimings?

    public init(
        capturedAtISO8601: String,
        worldStats: QAWorldStats?,
        selection: QASelectionState,
        activePanel: String? = nil,
        camera2D: QACamera2DState? = nil,
        camera3D: QACamera3DState? = nil,
        simulationSpeed: String,
        physFootprintMB: Double,
        availableMemoryMB: Double? = nil,
        thermalState: String,
        subsystemTimings: QASubsystemTimings? = nil
    ) {
        self.capturedAtISO8601 = capturedAtISO8601
        self.worldStats = worldStats
        self.selection = selection
        self.activePanel = activePanel
        self.camera2D = camera2D
        self.camera3D = camera3D
        self.simulationSpeed = simulationSpeed
        self.physFootprintMB = QAMath.round2(physFootprintMB)
        self.availableMemoryMB = availableMemoryMB.map(QAMath.round2)
        self.thermalState = thermalState
        self.subsystemTimings = subsystemTimings
    }
}

/// Periodic memory/CPU sample appended to ``QARunReport/memoryTimeline``.
public struct QAMemorySample: Codable, Hashable, Sendable {
    public var elapsedSeconds: Double
    public var stepIndex: Int
    public var stepName: String
    public var physFootprintMB: Double
    public var availableMemoryMB: Double?
    public var compressedMB: Double?
    public var cpuPercent: Double?
    public var thermalState: String

    public init(
        elapsedSeconds: Double,
        stepIndex: Int,
        stepName: String,
        physFootprintMB: Double,
        availableMemoryMB: Double? = nil,
        compressedMB: Double? = nil,
        cpuPercent: Double? = nil,
        thermalState: String
    ) {
        self.elapsedSeconds = QAMath.round2(elapsedSeconds)
        self.stepIndex = stepIndex
        self.stepName = stepName
        self.physFootprintMB = QAMath.round2(physFootprintMB)
        self.availableMemoryMB = availableMemoryMB.map(QAMath.round2)
        self.compressedMB = compressedMB.map(QAMath.round2)
        self.cpuPercent = cpuPercent.map(QAMath.round1)
        self.thermalState = thermalState
    }
}

/// Main-thread stall event recorded by the QA watchdog.
public struct QAHangEvent: Codable, Hashable, Sendable {
    public var elapsedSeconds: Double
    public var stepIndex: Int
    public var stepName: String
    public var durationMs: Double
    public var timestampISO8601: String
    public var callStackAddresses: [String]
    public var symbolicatedFrames: [String]
    /// Number of continuous stack samples captured while the main thread stayed
    /// unresponsive (decision 1254). Optional for backward compatibility with
    /// single-sample reports.
    public var sampleCount: Int?
    /// Raw hexadecimal PC/return-address frames for each sample taken during
    /// the hang (first sample matches ``callStackAddresses``).
    public var stackSamples: [[String]]?
    /// Symbolicated frames corresponding to ``stackSamples`` (first sample
    /// matches ``symbolicatedFrames``).
    public var symbolicatedSamples: [[String]]?

    public init(
        elapsedSeconds: Double,
        stepIndex: Int,
        stepName: String,
        durationMs: Double,
        timestampISO8601: String,
        callStackAddresses: [String] = [],
        symbolicatedFrames: [String] = [],
        sampleCount: Int? = nil,
        stackSamples: [[String]]? = nil,
        symbolicatedSamples: [[String]]? = nil
    ) {
        self.elapsedSeconds = QAMath.round2(elapsedSeconds)
        self.stepIndex = stepIndex
        self.stepName = stepName
        self.durationMs = QAMath.round1(durationMs)
        self.timestampISO8601 = timestampISO8601
        self.callStackAddresses = callStackAddresses
        self.symbolicatedFrames = symbolicatedFrames
        self.sampleCount = sampleCount
        self.stackSamples = stackSamples
        self.symbolicatedSamples = symbolicatedSamples
    }
}

/// Structured metrics and outcome for one executed step.
public struct QAStepReport: Codable, Hashable, Sendable {
    public var index: Int
    public var name: String
    public var actionSummary: String
    public var status: QAStepStatus
    public var note: String?
    public var durationSeconds: Double
    public var worldStats: QAWorldStats?
    public var frameMetrics: QAStepFrameMetrics?
    public var memory: QAStepMemoryMetrics?
    public var cpuPercent: Double?
    public var thermalState: String?
    public var scene3DBuildLogs: [String]
    public var subsystemTimings: QASubsystemTimings?
    public var inspection: QAStepInspection?
    public var hangCount: Int
    public var maxHangMs: Double
    public var failures: [String]
    public var warnings: [String]
    public var screenshotPath: String?

    public init(
        index: Int,
        name: String,
        actionSummary: String,
        status: QAStepStatus,
        note: String? = nil,
        durationSeconds: Double,
        worldStats: QAWorldStats? = nil,
        frameMetrics: QAStepFrameMetrics? = nil,
        memory: QAStepMemoryMetrics? = nil,
        cpuPercent: Double? = nil,
        thermalState: String? = nil,
        scene3DBuildLogs: [String] = [],
        subsystemTimings: QASubsystemTimings? = nil,
        inspection: QAStepInspection? = nil,
        hangCount: Int = 0,
        maxHangMs: Double = 0,
        failures: [String] = [],
        warnings: [String] = [],
        screenshotPath: String? = nil
    ) {
        self.index = index
        self.name = name
        self.actionSummary = actionSummary
        self.status = status
        self.note = note
        self.durationSeconds = QAMath.round2(durationSeconds)
        self.worldStats = worldStats
        self.frameMetrics = frameMetrics
        self.memory = memory
        self.cpuPercent = cpuPercent.map(QAMath.round1)
        self.thermalState = thermalState
        self.scene3DBuildLogs = scene3DBuildLogs
        self.subsystemTimings = subsystemTimings
        self.inspection = inspection
        self.hangCount = hangCount
        self.maxHangMs = QAMath.round1(maxHangMs)
        self.failures = failures
        self.warnings = warnings
        self.screenshotPath = screenshotPath
    }
}

/// Top-bottleneck entry ranked across all steps of a run.
public struct QARankedMetric: Codable, Hashable, Sendable {
    public var stepIndex: Int
    public var stepName: String
    public var value: Double
    public var unit: String

    public init(stepIndex: Int, stepName: String, value: Double, unit: String) {
        self.stepIndex = stepIndex
        self.stepName = stepName
        self.value = QAMath.round2(value)
        self.unit = unit
    }
}

/// Aggregated KPIs and top-bottleneck lists across a complete QA run.
public struct QARunSummary: Codable, Hashable, Sendable {
    public var totalSteps: Int
    public var passedSteps: Int
    public var warnedSteps: Int
    public var failedSteps: Int
    public var skippedSteps: Int
    public var peakMemoryMB: Double
    public var minAvailableMemoryMB: Double?
    public var maxP99Ms: Double
    public var maxCpuPercent: Double
    public var totalHangCount: Int
    public var worstHangMs: Double
    public var topMemorySteps: [QARankedMetric]
    public var topCpuSteps: [QARankedMetric]
    public var topP99Steps: [QARankedMetric]
    public var topHangs: [QAHangEvent]

    public init(
        totalSteps: Int,
        passedSteps: Int,
        warnedSteps: Int,
        failedSteps: Int,
        skippedSteps: Int = 0,
        peakMemoryMB: Double,
        minAvailableMemoryMB: Double? = nil,
        maxP99Ms: Double,
        maxCpuPercent: Double,
        totalHangCount: Int,
        worstHangMs: Double,
        topMemorySteps: [QARankedMetric] = [],
        topCpuSteps: [QARankedMetric] = [],
        topP99Steps: [QARankedMetric] = [],
        topHangs: [QAHangEvent] = []
    ) {
        self.totalSteps = totalSteps
        self.passedSteps = passedSteps
        self.warnedSteps = warnedSteps
        self.failedSteps = failedSteps
        self.skippedSteps = skippedSteps
        self.peakMemoryMB = QAMath.round2(peakMemoryMB)
        self.minAvailableMemoryMB = minAvailableMemoryMB.map(QAMath.round2)
        self.maxP99Ms = QAMath.round2(maxP99Ms)
        self.maxCpuPercent = QAMath.round1(maxCpuPercent)
        self.totalHangCount = totalHangCount
        self.worstHangMs = QAMath.round1(worstHangMs)
        self.topMemorySteps = topMemorySteps
        self.topCpuSteps = topCpuSteps
        self.topP99Steps = topP99Steps
        self.topHangs = topHangs
    }
}

/// Complete JSON report written atomically at the end of a QA scenario run.
public struct QARunReport: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var scriptName: String
    public var scriptDescription: String
    public var startedAtISO8601: String
    public var finishedAtISO8601: String
    public var durationSeconds: Double
    public var buildConfiguration: String
    public var deviceModel: String
    public var osVersion: String
    public var isSimulator: Bool
    public var physicalMemoryMB: Double
    public var activeProcessorCount: Int
    public var binaryImageUUID: String
    public var binarySlideHex: String
    public var overallStatus: QAStepStatus
    public var summary: QARunSummary
    public var steps: [QAStepReport]
    public var memoryTimeline: [QAMemorySample]
    public var hangs: [QAHangEvent]
    public var screenshots: [String]

    public init(
        schemaVersion: Int = QARunReport.currentSchemaVersion,
        scriptName: String,
        scriptDescription: String = "",
        startedAtISO8601: String,
        finishedAtISO8601: String,
        durationSeconds: Double,
        buildConfiguration: String,
        deviceModel: String,
        osVersion: String,
        isSimulator: Bool,
        physicalMemoryMB: Double,
        activeProcessorCount: Int,
        binaryImageUUID: String,
        binarySlideHex: String,
        overallStatus: QAStepStatus,
        summary: QARunSummary,
        steps: [QAStepReport],
        memoryTimeline: [QAMemorySample] = [],
        hangs: [QAHangEvent] = [],
        screenshots: [String] = []
    ) {
        self.schemaVersion = schemaVersion
        self.scriptName = scriptName
        self.scriptDescription = scriptDescription
        self.startedAtISO8601 = startedAtISO8601
        self.finishedAtISO8601 = finishedAtISO8601
        self.durationSeconds = QAMath.round2(durationSeconds)
        self.buildConfiguration = buildConfiguration
        self.deviceModel = deviceModel
        self.osVersion = osVersion
        self.isSimulator = isSimulator
        self.physicalMemoryMB = QAMath.round1(physicalMemoryMB)
        self.activeProcessorCount = activeProcessorCount
        self.binaryImageUUID = binaryImageUUID
        self.binarySlideHex = binarySlideHex
        self.overallStatus = overallStatus
        self.summary = summary
        self.steps = steps
        self.memoryTimeline = memoryTimeline
        self.hangs = hangs
        self.screenshots = screenshots
    }

    public func encoded(prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.sortedKeys]
        if prettyPrinted { formatting.insert(.prettyPrinted) }
        encoder.outputFormatting = formatting
        return try encoder.encode(self)
    }

    public static func decoded(_ data: Data) throws -> QARunReport {
        try JSONDecoder().decode(QARunReport.self, from: data)
    }

    /// Generates a compact human-readable Markdown summary for `summary.md`.
    public func markdownSummary() -> String {
        var lines: [String] = []
        lines.append("# QA Run Report: `\(scriptName)`")
        lines.append("")
        if !scriptDescription.isEmpty {
            lines.append(scriptDescription)
            lines.append("")
        }
        lines.append("- **Status**: `\(overallStatus.rawValue.uppercased())`")
        lines.append("- **Build**: `\(buildConfiguration)` | **Device**: `\(deviceModel)` (\(isSimulator ? "Simulator" : "Device")) | **OS**: `\(osVersion)`")
        lines.append(String(format: "- **Hardware**: %.0f MB RAM, %d cores | **Duration**: %.2f s", physicalMemoryMB, activeProcessorCount, durationSeconds))
        lines.append("- **Binary**: UUID `\(binaryImageUUID)` slide `\(binarySlideHex)`")
        lines.append(
            String(
                format: "- **KPIs**: steps=%d (pass=%d warn=%d fail=%d skip=%d) | peakMem=%.1f MB%@ | maxP99=%.1f ms | maxCPU=%.1f%% | hangs=%d (worst %.1f ms)",
                summary.totalSteps,
                summary.passedSteps,
                summary.warnedSteps,
                summary.failedSteps,
                summary.skippedSteps,
                summary.peakMemoryMB,
                summary.minAvailableMemoryMB.map { String(format: " (minAvail %.1f MB)", $0) } ?? "",
                summary.maxP99Ms,
                summary.maxCpuPercent,
                summary.totalHangCount,
                summary.worstHangMs
            )
        )
        lines.append("")
        lines.append("## Steps")
        lines.append("")
        lines.append("| # | Step | Status | Duration | FPS | p95/p99 (ms) | Peak Mem (MB) | Delta (MB) | CPU% | Hangs |")
        lines.append("| --: | --- | --- | --: | --: | --: | --: | --: | --: | --: |")
        for step in steps {
            let fps = step.frameMetrics.map { String(format: "%.1f", $0.fps) } ?? "-"
            let p95p99 = step.frameMetrics.map { String(format: "%.1f / %.1f", $0.p95Ms, $0.p99Ms) } ?? "-"
            let peak = step.memory.map { String(format: "%.1f", $0.peakMB) } ?? "-"
            let delta = step.memory.map { String(format: "%+.1f", $0.deltaMB) } ?? "-"
            let cpu = step.cpuPercent.map { String(format: "%.1f", $0) } ?? "-"
            let hangs = step.hangCount > 0 ? "\(step.hangCount) (\(String(format: "%.0f", step.maxHangMs))ms)" : "0"
            lines.append(
                "| \(step.index + 1) | `\(step.name)` | `\(step.status.rawValue)` | \(String(format: "%.2fs", step.durationSeconds)) | \(fps) | \(p95p99) | \(peak) | \(delta) | \(cpu) | \(hangs) |"
            )
        }
        if !summary.topMemorySteps.isEmpty || !summary.topP99Steps.isEmpty || !summary.topCpuSteps.isEmpty {
            lines.append("")
            lines.append("## Top Bottlenecks")
            lines.append("")
            if !summary.topMemorySteps.isEmpty {
                let items = summary.topMemorySteps.map { "`\($0.stepName)` (\(String(format: "%.1f", $0.value)) \($0.unit))" }.joined(separator: ", ")
                lines.append("- **Peak Memory**: \(items)")
            }
            if !summary.topP99Steps.isEmpty {
                let items = summary.topP99Steps.map { "`\($0.stepName)` (\(String(format: "%.1f", $0.value)) \($0.unit))" }.joined(separator: ", ")
                lines.append("- **Frame p99**: \(items)")
            }
            if !summary.topCpuSteps.isEmpty {
                let items = summary.topCpuSteps.map { "`\($0.stepName)` (\(String(format: "%.1f", $0.value)) \($0.unit))" }.joined(separator: ", ")
                lines.append("- **CPU**: \(items)")
            }
        }
        if !summary.topHangs.isEmpty {
            lines.append("")
            lines.append("## Worst Main-Thread Hangs")
            lines.append("")
            for hang in summary.topHangs {
                let topFrame = hang.symbolicatedFrames.first ?? hang.callStackAddresses.first ?? "-"
                let sampleNote = hang.sampleCount.map { $0 > 1 ? " (\($0) samples)" : "" } ?? ""
                lines.append(String(format: "- **%.1f ms**%@ at `%.1fs` in `%@` — `%@`", hang.durationMs, sampleNote, hang.elapsedSeconds, hang.stepName, topFrame))
            }
        }
        if !screenshots.isEmpty {
            lines.append("")
            lines.append("## Screenshots")
            lines.append("")
            for path in screenshots {
                lines.append("- `\(path)`")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Pure threshold evaluator and run-summary aggregator (tested on Linux & macOS).
public enum QAHarnessEvaluator {
    public struct Evaluation: Hashable, Sendable {
        public let status: QAStepStatus
        public let warnings: [String]
        public let failures: [String]

        public init(status: QAStepStatus, warnings: [String], failures: [String]) {
            self.status = status
            self.warnings = warnings
            self.failures = failures
        }
    }

    /// Evaluates optional `expectation` against measured step metrics.
    public static func evaluate(
        expectation: QAStepExpectation?,
        frameMetrics: QAStepFrameMetrics?,
        memory: QAStepMemoryMetrics?,
        cpuPercent: Double?,
        hangCount: Int,
        maxHangMs: Double,
        worldStats: QAWorldStats?
    ) -> Evaluation {
        guard let expect = expectation else {
            return Evaluation(status: .pass, warnings: [], failures: [])
        }
        let ratio = min(max(expect.warnRatio ?? 0.85, 0.0), 1.0)
        var warnings: [String] = []
        var failures: [String] = []

        func checkUpper(_ label: String, actual: Double?, limit: Double?, unit: String) {
            guard let limit, let actual else { return }
            if actual > limit {
                failures.append(String(format: "%@ %.2f%@ exceeded limit %.2f%@", label, actual, unit, limit, unit))
            } else if ratio < 1.0, limit > 0, actual >= limit * ratio {
                warnings.append(String(format: "%@ %.2f%@ near limit %.2f%@", label, actual, unit, limit, unit))
            }
        }

        func checkLower(_ label: String, actual: Double?, limit: Double?, unit: String) {
            guard let limit, let actual else { return }
            if actual < limit {
                failures.append(String(format: "%@ %.2f%@ below minimum %.2f%@", label, actual, unit, limit, unit))
            } else if ratio < 1.0, limit > 0, actual <= limit / max(ratio, 0.01) {
                warnings.append(String(format: "%@ %.2f%@ near minimum %.2f%@", label, actual, unit, limit, unit))
            }
        }

        checkUpper("p95", actual: frameMetrics?.p95Ms, limit: expect.maxP95Ms, unit: "ms")
        checkUpper("p99", actual: frameMetrics?.p99Ms, limit: expect.maxP99Ms, unit: "ms")
        checkUpper("maxFrame", actual: frameMetrics?.maxMs, limit: expect.maxFrameMs, unit: "ms")
        checkUpper("hitch", actual: frameMetrics?.hitchMsPerSecond, limit: expect.maxHitchMsPerSecond, unit: "ms/s")
        checkUpper("peakMemory", actual: memory?.peakMB, limit: expect.maxPeakMemoryMB, unit: "MB")
        checkUpper("memoryDelta", actual: memory?.deltaMB, limit: expect.maxMemoryDeltaMB, unit: "MB")
        checkLower("minAvailableMemory", actual: memory?.minAvailableMB, limit: expect.minAvailableMemoryMB, unit: "MB")
        checkUpper("leakSlope", actual: memory?.leakSlopeMBPerCycle, limit: expect.maxLeakSlopeMBPerCycle, unit: "MB/cycle")
        checkUpper("cpu", actual: cpuPercent, limit: expect.maxCpuPercent, unit: "%")
        checkUpper("maxHang", actual: maxHangMs, limit: expect.maxHangMs, unit: "ms")

        if let maxHangs = expect.maxHangCount {
            if hangCount > maxHangs {
                failures.append("hangCount \(hangCount) exceeded limit \(maxHangs)")
            } else if maxHangs > 0, Double(hangCount) >= Double(maxHangs) * ratio {
                warnings.append("hangCount \(hangCount) near limit \(maxHangs)")
            }
        }

        if let minStations = expect.minStations {
            let actual = worldStats?.stationCount ?? 0
            if actual < minStations {
                failures.append("stations \(actual) < minimum \(minStations)")
            }
        }
        if let minLines = expect.minLines {
            let actual = worldStats?.lineCount ?? 0
            if actual < minLines {
                failures.append("lines \(actual) < minimum \(minLines)")
            }
        }
        if let minTrains = expect.minTrains {
            let actual = worldStats?.trainCount ?? 0
            if actual < minTrains {
                failures.append("trains \(actual) < minimum \(minTrains)")
            }
        }
        if let require3D = expect.require3D {
            let in3D = worldStats?.in3D ?? false
            if in3D != require3D {
                failures.append("in3D was \(in3D), expected \(require3D)")
            }
        }

        let status: QAStepStatus = if !failures.isEmpty {
            .fail
        } else if !warnings.isEmpty {
            .warn
        } else {
            .pass
        }
        return Evaluation(status: status, warnings: warnings, failures: failures)
    }

    /// Aggregates per-step reports, timeline samples, and hangs into overall
    /// status, KPI summary, and top-N bottleneck lists.
    public static func summarize(
        steps: [QAStepReport],
        memoryTimeline: [QAMemorySample],
        hangs: [QAHangEvent],
        topLimit: Int = 5
    ) -> (overallStatus: QAStepStatus, summary: QARunSummary) {
        var passed = 0
        var warned = 0
        var failed = 0
        var skipped = 0
        for step in steps {
            switch step.status {
            case .pass: passed += 1
            case .warn: warned += 1
            case .fail: failed += 1
            case .skipped: skipped += 1
            }
        }

        let stepPeaks = steps.compactMap { $0.memory?.peakMB }
        let timelinePeaks = memoryTimeline.map(\.physFootprintMB)
        let peakMemoryMB = (stepPeaks + timelinePeaks).max() ?? 0

        let stepAvail = steps.compactMap { $0.memory?.minAvailableMB }
        let timelineAvail = memoryTimeline.compactMap(\.availableMemoryMB)
        let minAvailableMemoryMB = (stepAvail + timelineAvail).min()

        let maxP99Ms = steps.compactMap { $0.frameMetrics?.p99Ms }.max() ?? 0
        let maxCpuPercent = steps.compactMap(\.cpuPercent).max() ?? 0
        let totalHangCount = max(hangs.count, steps.reduce(0) { $0 + $1.hangCount })
        let worstHangMs = max(hangs.map(\.durationMs).max() ?? 0, steps.map(\.maxHangMs).max() ?? 0)

        let topMemory = steps.compactMap { step -> QARankedMetric? in
            guard let peak = step.memory?.peakMB else { return nil }
            return QARankedMetric(stepIndex: step.index, stepName: step.name, value: peak, unit: "MB")
        }
        .sorted { ($0.value, -$0.stepIndex) > ($1.value, -$1.stepIndex) }
        .prefix(topLimit)

        let topCpu = steps.compactMap { step -> QARankedMetric? in
            guard let cpu = step.cpuPercent else { return nil }
            return QARankedMetric(stepIndex: step.index, stepName: step.name, value: cpu, unit: "%")
        }
        .sorted { ($0.value, -$0.stepIndex) > ($1.value, -$1.stepIndex) }
        .prefix(topLimit)

        let topP99 = steps.compactMap { step -> QARankedMetric? in
            guard let p99 = step.frameMetrics?.p99Ms else { return nil }
            return QARankedMetric(stepIndex: step.index, stepName: step.name, value: p99, unit: "ms")
        }
        .sorted { ($0.value, -$0.stepIndex) > ($1.value, -$1.stepIndex) }
        .prefix(topLimit)

        let topHangs = hangs
            .sorted { ($0.durationMs, -$0.elapsedSeconds) > ($1.durationMs, -$1.elapsedSeconds) }
            .prefix(topLimit)

        let overall: QAStepStatus = if failed > 0 {
            .fail
        } else if warned > 0 {
            .warn
        } else if passed == 0 && skipped > 0 {
            .skipped
        } else {
            .pass
        }

        let summary = QARunSummary(
            totalSteps: steps.count,
            passedSteps: passed,
            warnedSteps: warned,
            failedSteps: failed,
            skippedSteps: skipped,
            peakMemoryMB: peakMemoryMB,
            minAvailableMemoryMB: minAvailableMemoryMB,
            maxP99Ms: maxP99Ms,
            maxCpuPercent: maxCpuPercent,
            totalHangCount: totalHangCount,
            worstHangMs: worstHangMs,
            topMemorySteps: Array(topMemory),
            topCpuSteps: Array(topCpu),
            topP99Steps: Array(topP99),
            topHangs: Array(topHangs)
        )
        return (overall, summary)
    }
}

/// Pure-Swift A/B performance and memory comparison between two ``QARunReport``s.
public struct QAReportComparison: Codable, Hashable, Sendable {
    public struct StepDiff: Codable, Hashable, Sendable {
        public var name: String
        public var baselineStatus: QAStepStatus
        public var candidateStatus: QAStepStatus
        public var baselineP95Ms: Double?
        public var candidateP95Ms: Double?
        public var p95MsDelta: Double?
        public var baselineP99Ms: Double?
        public var candidateP99Ms: Double?
        public var p99MsDelta: Double?
        public var baselinePeakMemoryMB: Double?
        public var candidatePeakMemoryMB: Double?
        public var peakMemoryMBDelta: Double?
        public var baselineDeltaMB: Double?
        public var candidateDeltaMB: Double?
        public var deltaMBDelta: Double?
        public var baselineMinAvailableMemoryMB: Double?
        public var candidateMinAvailableMemoryMB: Double?
        public var minAvailableMemoryMBDelta: Double?
        public var baselineCpuPercent: Double?
        public var candidateCpuPercent: Double?
        public var cpuPercentDelta: Double?
        public var baselineHangCount: Int
        public var candidateHangCount: Int
        public var hangCountDelta: Int
        public var baselineWorstHangMs: Double
        public var candidateWorstHangMs: Double
        public var worstHangMsDelta: Double

        public init(baseline: QAStepReport, candidate: QAStepReport) {
            self.name = baseline.name
            self.baselineStatus = baseline.status
            self.candidateStatus = candidate.status
            self.baselineP95Ms = baseline.frameMetrics?.p95Ms
            self.candidateP95Ms = candidate.frameMetrics?.p95Ms
            self.p95MsDelta = Self.diff(candidate.frameMetrics?.p95Ms, baseline.frameMetrics?.p95Ms)
            self.baselineP99Ms = baseline.frameMetrics?.p99Ms
            self.candidateP99Ms = candidate.frameMetrics?.p99Ms
            self.p99MsDelta = Self.diff(candidate.frameMetrics?.p99Ms, baseline.frameMetrics?.p99Ms)
            self.baselinePeakMemoryMB = baseline.memory?.peakMB
            self.candidatePeakMemoryMB = candidate.memory?.peakMB
            self.peakMemoryMBDelta = Self.diff(candidate.memory?.peakMB, baseline.memory?.peakMB)
            self.baselineDeltaMB = baseline.memory?.deltaMB
            self.candidateDeltaMB = candidate.memory?.deltaMB
            self.deltaMBDelta = Self.diff(candidate.memory?.deltaMB, baseline.memory?.deltaMB)
            self.baselineMinAvailableMemoryMB = baseline.memory?.minAvailableMB
            self.candidateMinAvailableMemoryMB = candidate.memory?.minAvailableMB
            self.minAvailableMemoryMBDelta = Self.diff(candidate.memory?.minAvailableMB, baseline.memory?.minAvailableMB)
            self.baselineCpuPercent = baseline.cpuPercent
            self.candidateCpuPercent = candidate.cpuPercent
            self.cpuPercentDelta = Self.diff(candidate.cpuPercent, baseline.cpuPercent)
            self.baselineHangCount = baseline.hangCount
            self.candidateHangCount = candidate.hangCount
            self.hangCountDelta = candidate.hangCount - baseline.hangCount
            self.baselineWorstHangMs = baseline.maxHangMs
            self.candidateWorstHangMs = candidate.maxHangMs
            self.worstHangMsDelta = QAMath.round1(candidate.maxHangMs - baseline.maxHangMs)
        }

        private static func diff(_ candidate: Double?, _ baseline: Double?) -> Double? {
            guard let candidate, let baseline else { return nil }
            return QAMath.round2(candidate - baseline)
        }
    }

    public var baselineScriptName: String
    public var candidateScriptName: String
    public var baselineBuild: String
    public var candidateBuild: String
    public var baselineDevice: String
    public var candidateDevice: String
    public var peakMemoryMBDelta: Double
    public var minAvailableMemoryMBDelta: Double?
    public var maxP99MsDelta: Double
    public var maxCpuPercentDelta: Double
    public var totalHangCountDelta: Int
    public var worstHangMsDelta: Double
    public var matchedSteps: [StepDiff]
    public var onlyInBaseline: [String]
    public var onlyInCandidate: [String]

    /// Compares `baseline` and `candidate`, matching steps by name (preserving
    /// baseline order; duplicate names pair sequentially).
    public init(baseline: QARunReport, candidate: QARunReport) {
        self.baselineScriptName = baseline.scriptName
        self.candidateScriptName = candidate.scriptName
        self.baselineBuild = baseline.buildConfiguration
        self.candidateBuild = candidate.buildConfiguration
        self.baselineDevice = baseline.deviceModel
        self.candidateDevice = candidate.deviceModel
        self.peakMemoryMBDelta = QAMath.round2(candidate.summary.peakMemoryMB - baseline.summary.peakMemoryMB)
        if let candAvail = candidate.summary.minAvailableMemoryMB, let baseAvail = baseline.summary.minAvailableMemoryMB {
            self.minAvailableMemoryMBDelta = QAMath.round2(candAvail - baseAvail)
        } else {
            self.minAvailableMemoryMBDelta = nil
        }
        self.maxP99MsDelta = QAMath.round2(candidate.summary.maxP99Ms - baseline.summary.maxP99Ms)
        self.maxCpuPercentDelta = QAMath.round1(candidate.summary.maxCpuPercent - baseline.summary.maxCpuPercent)
        self.totalHangCountDelta = candidate.summary.totalHangCount - baseline.summary.totalHangCount
        self.worstHangMsDelta = QAMath.round1(candidate.summary.worstHangMs - baseline.summary.worstHangMs)

        var candidateBuckets: [String: [QAStepReport]] = [:]
        for step in candidate.steps {
            candidateBuckets[step.name, default: []].append(step)
        }
        var matched: [StepDiff] = []
        var missingInCandidate: [String] = []
        for baseStep in baseline.steps {
            if var list = candidateBuckets[baseStep.name], !list.isEmpty {
                let candStep = list.removeFirst()
                candidateBuckets[baseStep.name] = list
                matched.append(StepDiff(baseline: baseStep, candidate: candStep))
            } else {
                missingInCandidate.append(baseStep.name)
            }
        }
        var extraInCandidate: [String] = []
        for step in candidate.steps {
            if var list = candidateBuckets[step.name], let idx = list.firstIndex(where: { $0.index == step.index }) {
                list.remove(at: idx)
                candidateBuckets[step.name] = list
                extraInCandidate.append(step.name)
            }
        }
        self.matchedSteps = matched
        self.onlyInBaseline = missingInCandidate
        self.onlyInCandidate = extraInCandidate
    }

    /// Formats a Markdown A/B comparison table suitable for PR comments and logs.
    public func markdownSummary() -> String {
        func signed(_ value: Double?, unit: String = "") -> String {
            guard let value else { return "-" }
            return String(format: "%+.1f%@", value, unit)
        }
        var lines: [String] = []
        lines.append("# QA A/B Comparison: `\(baselineScriptName)` vs `\(candidateScriptName)`")
        lines.append("")
        lines.append("- **Baseline**: `\(baselineBuild)` on `\(baselineDevice)`")
        lines.append("- **Candidate**: `\(candidateBuild)` on `\(candidateDevice)`")
        lines.append(
            String(
                format: "- **Overall Delta**: peakMem=%@ | minAvail=%@ | maxP99=%@ | maxCPU=%@ | hangs=%+d | worstHang=%@",
                signed(peakMemoryMBDelta, unit: " MB"),
                signed(minAvailableMemoryMBDelta, unit: " MB"),
                signed(maxP99MsDelta, unit: " ms"),
                signed(maxCpuPercentDelta, unit: "%"),
                totalHangCountDelta,
                signed(worstHangMsDelta, unit: " ms")
            )
        )
        lines.append("")
        lines.append("| Step | Status | Δ p95 (ms) | Δ p99 (ms) | Δ Peak Mem (MB) | Δ Step Mem (MB) | Δ Min Avail (MB) | Δ CPU% | Δ Hangs | Δ Worst Hang (ms) |")
        lines.append("| --- | --- | --: | --: | --: | --: | --: | --: | --: | --: |")
        for diff in matchedSteps {
            let statusText = diff.baselineStatus == diff.candidateStatus
                ? "`\(diff.candidateStatus.rawValue)`"
                : "`\(diff.baselineStatus.rawValue)` → `\(diff.candidateStatus.rawValue)`"
            lines.append(
                "| `\(diff.name)` | \(statusText) | \(signed(diff.p95MsDelta)) | \(signed(diff.p99MsDelta)) | \(signed(diff.peakMemoryMBDelta)) | \(signed(diff.deltaMBDelta)) | \(signed(diff.minAvailableMemoryMBDelta)) | \(signed(diff.cpuPercentDelta)) | \(String(format: "%+d", diff.hangCountDelta)) | \(signed(diff.worstHangMsDelta)) |"
            )
        }
        if !onlyInBaseline.isEmpty {
            lines.append("")
            lines.append("- **Only in baseline**: \(onlyInBaseline.map { "`\($0)`" }.joined(separator: ", "))")
        }
        if !onlyInCandidate.isEmpty {
            lines.append("")
            lines.append("- **Only in candidate**: \(onlyInCandidate.map { "`\($0)`" }.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

private enum QAMath {
    static func round1(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (value * 10.0).rounded() / 10.0
    }

    static func round2(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (value * 100.0).rounded() / 100.0
    }

    static func round3(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return (value * 1_000.0).rounded() / 1_000.0
    }
}
