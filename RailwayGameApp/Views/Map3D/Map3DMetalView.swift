import GameCore
import GamePresentation
import ImageIO
import MetalKit
import os
import UIKit

/// ARCHITECTURE decision 229: the native 3D map drawn with Metal. It only
/// uploads and draws what GamePresentation works out (``Map3DScene``,
/// ``Map3DTrains``, ``Map3DCamera``, ``Map3DLighting``) and the surfaces'
/// textures (decision 231): one pipeline for the
/// still scene a buffer per chunk, the chunks out of view skipped, the
/// trains one buffer made each frame. It also measures itself (frames a
/// second, the CPU's and the GPU's time a frame), since the step before the
/// 3D map replaces the 2D one is measuring it on devices (NEXT_PRIORITIES
/// §0 item 14).
///
/// A subclass of `MTKView` drawing in ``draw(_:)``, as MetalKit allows in
/// place of a delegate: everything stays on the main actor with the view.
final class Map3DMetalView: MTKView {
    /// What a frame costs, over the last half second.
    struct Stats: Equatable {
        var framesPerSecond: Double
        /// The CPU's time to prepare a frame and the GPU's to draw it, the
        /// middle value, in milliseconds.
        var cpuMilliseconds: Double
        /// The CPU's wait for the drawable (and for a street life buffer
        /// the GPU still reads), not counted in ``cpuMilliseconds``: the
        /// screen's pace, not the frame's work (2026-10-21).
        var waitMilliseconds: Double
        var gpuMilliseconds: Double
        /// Decision 485: the main thread's busy time a frame (everything
        /// it ran between waits, the frame's own work and SwiftUI's and the
        /// game loop's), and the longest busy stretch: a tick's work on the
        /// main thread shows here, not in ``cpuMilliseconds``.
        var mainMilliseconds: Double
        var mainLongestMilliseconds: Double
        var drawCalls: Int
        var triangles: Int
        /// Decision 259: the figures and vehicles drawn, and how much
        /// street life the device draws now.
        var people: Int
        var vehicles: Int
        var streetDetail: Map3DStreetDetail
        /// Decision 417: the rung the map has climbed to or stepped down
        /// to under load, its triangles for what moves among it (`nil`
        /// without a tier).
        var level: Map3DLoadLevel?
        /// The pixels a point drawn (``Map3DDrawScale``).
        var drawScale: Double
        /// Decision 394: whether the cab is deep in a tunnel, drawing only
        /// what is under the ground (``Map3DUnderground``).
        var underground: Bool
        /// PERF (2026-10-30): the frames a second aimed for
        /// (`preferredFramesPerSecond`), which the rain over the map
        /// keeps to.
        var aim: Int
        /// Decision 645 (D6): the light the last frame drew: its hour,
        /// how far night it was and how far the city's lights were on, so
        /// a device shows whether the 3D map's light followed the clock.
        var drawnHour: Float = 12
        var drawnNight: Float = 0
        var drawnLights: Float = 0
        /// Decision 750: the model buffers put on the GPU so far
        /// (``Map3DModelBuffers/bytes``), MB, and how many models of all.
        var modelMegabytes: Double = 0
        var modelsMade: Int = 0
        var models: Int = 0
        /// WURI-FPS (decision 1027): the still scene's chunks held, their
        /// buffers' MB, and the longest the main thread spent handing
        /// chunks to the view (shown, placed, let go) in the half second.
        var sceneChunks: Int = 0
        var sceneMegabytes: Double = 0
        var placingLongestMilliseconds: Double = 0
        /// Decision 1244: the last frame's triangles taken apart: the
        /// still scene's chunks as decision 711 counts them against its
        /// budget, the rest of its own pass (what moves, the closest
        /// detail, the sky; what the budget counts and the street
        /// furniture's distance leaves out comes off it),
        /// and what the sun's shadow map took the last time it was drawn
        /// again (a few times a second, on top of a frame's own).
        var sceneTriangles: Int = 0
        var restTriangles: Int = 0
        var sunMapTriangles: Int = 0
        /// Decision 1062: whether Low Power Mode is on, in which the
        /// system slows the GPU down.
        var lowPower = false
    }

    var camera = Map3DCamera()
    /// Decision 1263: how far the picture is to move aside for the panel
    /// open over the map (``CameraFramingShift``); the camera eases to it
    /// a frame at a time (``easeFramingShift(at:)``), at once with Reduce
    /// Motion.
    var framingShiftGoal: CameraFramingShift = .none
    /// When the picture's move aside last eased.
    private var lastFramingStep: CFTimeInterval?
    /// Decision 333: the train the camera follows, from behind
    /// (``Map3DFollow``); set with ``follow(_:reduceMotion:)``.
    private(set) var following: Map3DFollow?
    /// Decision 1976: whether the followed train's marker posts are drawn
    /// now, so the feed works them out only then.
    var wantsMarkerPosts: Bool {
        following?.wantsMarkerPosts(reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled) ?? false
    }
    /// Decision 714 (MAP3D-FAR): the map from above (scene x and z), which
    /// a drag cannot take the camera's target off; `nil` before a scene
    /// is shown.
    var ground: (x: ClosedRange<Float>, z: ClosedRange<Float>)?
    /// Decision 333: the camera flying to the follow view (`to` is `nil`)
    /// or to a still view (`to`), a frame at a time.
    private var flying: (flight: Map3DFlight, to: Map3DCamera?)?
    /// When the follow camera last moved, for how far it turns.
    private var lastFollowStep: CFTimeInterval?
    /// Decision 1233: the follow camera as it stands in the open, before
    /// the tunnel guard draws its eye into the bore (``Map3DFollow/guarded(_:head:enclosure:)``),
    /// which the next frame turns on from; and how far in the eye is.
    private var followOpen: Map3DCamera?
    /// Decision 2583: where the view from the train is turned to, if it is.
    private var sight: Map3DPoint?
    private var followEnclosure: Float?
    /// Decision 1966: what of the followed train's sense of speed lasts
    /// from frame to frame.
    private var speedSense = Map3DSpeedSenseState()
    /// Decision 1971: the marker posts beside its track, in the sun's
    /// shadows and without them; and the air past the picture's edges, over
    /// everything but the cab's interior.
    private var flowPostDrawing: (shadowed: MTLRenderPipelineState, plain: MTLRenderPipelineState)?
    private var airDrawing: (pipeline: MTLRenderPipelineState, depth: MTLDepthStencilState)?
    /// Where the cabin followed is seen through (decision 342's supplement); set with the camera each frame.
    private var followedSeeThrough: Map3DPoint?
    /// Decision 334: a flight asked for, its goal worked out at the next
    /// frame from the camera as laid out (``fly(reduceMotion:to:)``).
    private var flightAsked: (reduceMotion: Bool, goal: (Map3DCamera) -> Map3DCamera?)?
    /// Decision 334: the train ringed, asked about on a station's board.
    var ringed: TrainID?
    /// Decision 403 (續二): who waits for the next frame drawn, as a
    /// picture (``capture(_:)``).
    private var captures: [@MainActor @Sendable (UIImage?) -> Void] = []
    /// Decision 394: whether the cab is deep in a tunnel this frame, and
    /// where the scene's tunnels open (``Map3DTrackCover/openings``).
    private var underground = Map3DUnderground()
    private var openings: [Map3DPoint] = []
    /// Decision 2357: the skyline's landmarks (``showSkyline(of:scene:)``)
    /// in the scene of ``skylineOrigin``, and the chunks whose own the
    /// scene leaves out (track runs through it), as last built.
    private var skylineBeacons: [SkylineBeacon] = []
    private var skylineOrigin: SIMD2<Double>?
    private var skylineLeftOut = Set<Map3DStreaming.Key>()
    private var skylineTask: Task<Void, Never>?
    /// Decision 2365: the mountains round the map (``showMountains(of:)``):
    /// what is held of them, and them on the GPU: their triangles, the same
    /// for every map and made once; two buffers of vertices, filled by
    /// turns; the one drawn; and vertices waiting for the other.
    private var mountains = Map3DHorizonKeeper()
    private var mountainIndices: MTLBuffer?
    private var mountainBuffers: [MountainBuffer] = []
    private var mountainsShown: MountainBuffer?
    private var mountainsWaiting: [Map3DCompactVertex]?
    /// Decision 334: called as a flight to a still view lands, for the
    /// compass.
    var landed: (@MainActor () -> Void)?
    var lighting = Map3DLighting(minute: 12 * 60)
    /// Decision 1605: active render style & isometric ink configuration (borrowed per frame by Photo Mode).
    var photoRenderStyle: Map3DPhotoRenderStyle = .standard
    var isometricInkConfig: Map3DIsometricInkConfig = .standard
    /// Decision 1651 (`YEO-4`): optional Architectural Clay / Transit Overview mode (`false` by default).
    var showsClayOverview = Map3DClayOverviewConfig.defaultEnabled
    var clayOverviewConfig: Map3DClayOverviewConfig = .standard
    /// Decision 277: the day's weather. The first is shown at once; a
    /// later one turns the light over ``Map3DWeather/changeSeconds``.
    var weather: Map3DWeather? {
        didSet {
            guard let weather, weather != oldValue else { return }
            let now = CACurrentMediaTime()
            let from = oldValue == nil ? weather : weatherChange?.weather(at: now) ?? weather
            weatherChange = Map3DWeather.Change(from: from, to: weather, began: now)
        }
    }
    private var weatherChange: Map3DWeather.Change?
    /// Decision 320: the day's rain, its streaks drawn last over the frame
    /// (PERF_3D_RAIN, 2026-10-30: by the GPU, no longer by a SwiftUI
    /// `Canvas` on the main thread).
    var rain = Map3DRain.none
    /// Decision 1186 (`TRAIN-SIM-3D-CAB`): whether to show the 3D cab interior when in `.cab` follow mode.
    var showsCabInterior = Map3DCabViewMode.defaultShowsCabInterior
    /// Decision 1186: the cab variant of the currently followed train (`nil` when not following a train).
    private var followedCabVariant: Map3DCabVariant?
    /// Decision 1186: pipelines, depth states and lazy-uploaded buffers for 3D cab interior & windshield.
    private var cabDrawing: Map3DCabDrawing?
    /// PERF_3D_RAIN: the streaks' pipeline and depth test (none where the
    /// shader does not load: then only decision 277's light shows the
    /// rain), their seeds, and the buffer holding them, made again only
    /// when the rain or the street detail changes.
    private var rainPipeline: (pipeline: MTLRenderPipelineState, depth: MTLDepthStencilState)?
    private var rainSeeds = Map3DRainDrawing()
    private var rainBuffer: MTLBuffer?
    /// Decision 1189: cross-platform steam exhaust plume pipeline (alpha-blended
    /// billboards, reversed-Z depth test, no depth write).
    private var steamPuffDrawing: (pipeline: MTLRenderPipelineState, depth: MTLDepthStencilState)?
    /// Decision 2013: the New Year's fireworks' pipeline (laid over, reversed-Z
    /// depth test, no depth write), and this frame's stars as the shader
    /// reads them (``Map3DNewYearFireworks``), seen by the camera in the
    /// light given, fewer with `true`.
    private var fireworkDrawing: (pipeline: MTLRenderPipelineState, depth: MTLDepthStencilState)?
    var fireworks: (@MainActor (Map3DCamera, Map3DLighting, Bool) -> [Float])?
    /// Decision 2375: the trains' lit destination signs: their pipeline (laid
    /// over what is there, tested against the depth, writing none), the one
    /// picture their dots are on, made when the first sign shows, which text
    /// is where on it, and the signs that may show in a frame of trains.
    private var trainBoardPipeline: MTLRenderPipelineState?
    private var trainBoardDots: MTLTexture?
    private var trainBoardDrawing = Map3DTrainBoardDrawing()
    var trainBoards: (@MainActor (Map3DTrains.Frame) -> [Map3DTrainBoard])?
    /// This frame's light: the hour's, under the weather as far as it has
    /// turned.
    private var shown = Map3DLighting(minute: 12 * 60)
    /// The trains for this frame, seen from the eye given; decision 417:
    /// their far models and boxes from the reach given.
    var trains: (@MainActor (Map3DPoint, Map3DModelReach) -> Map3DTrains.Frame)?
    /// Decision 314: this frame's trains' fronts, as the camera sees them,
    /// for their labels.
    var trainHeads: (@MainActor ([Map3DTrains.Head], Map3DCamera) -> Void)?
    /// Decision 400 (FOLLOWBUS): where the bus followed is this frame, as
    /// the follow camera reads a vehicle (``Map3DFollow/Pose``); `nil` when
    /// it is not out.
    var busPose: (@MainActor (BusID) -> Map3DFollow.Pose?)?
    /// Decision 583 (CABLEFOLLOW): the same for the cable car cabin followed.
    var cabinPose: (@MainActor (CabinID) -> Map3DFollow.Pose?)?
    /// Decision 585 PR-4 (FERRYFOLLOW): the same for the ferry boat
    /// followed. Not seen through: it sails on open water.
    var ferryPose: (@MainActor (FerryBoatID) -> Map3DFollow.Pose?)?
    /// Decision 702 (FOLLOW-AIR): the same for the aircraft followed;
    /// `nil` once it can no longer be followed, and the camera stays.
    var aircraftPose: (@MainActor (Map3DAircraft.FlightID) -> Map3DFollow.Pose?)?
    /// Decision 606 (IDLEREAL): where a real timetable's train is.
    var realTrainPose: (@MainActor (RealTrainID) -> Map3DFollow.Pose?)?
    /// Decision 259: the people and vehicles for this frame, seen with the
    /// camera given, with the city's lights on so far; decision 417: within
    /// the budget given (the trains' triangles this frame among it).
    var streetLife: (@MainActor (Map3DCamera, Float, Map3DMotionBudget) -> Map3DStreetLife.Frame)?
    /// Decision 259: three buffers of their instances, a frame's each in
    /// turn, so none is made each frame; a frame waits for the GPU to be
    /// done with the one it fills. Decision 608, second continuation: and
    /// so the trains' boxes and shadows, the cars' instances and the glass
    /// (``Map3DFrameBuffers``), with the same wait.
    private var frameBuffers = Map3DFrameBuffers<MTLBuffer>()
    private let frameInFlight = DispatchSemaphore(value: Map3DFrameBuffers<MTLBuffer>.sets)
    /// Decision 417: how much that moves this device draws at most, by its
    /// GPU, and as the 3D look in Settings has it (decision 259's street
    /// detail with it).
    private var deviceTier: Map3DDeviceTier?
    /// Decision 1759: the most bytes of model buffers kept on the GPU, by
    /// how much memory the device gives the app.
    private let modelBufferLimit = Map3DModelBufferBudget.byteLimit(for: FrameTimeRecorder.memoryTier)
    /// Map3D phone performance, step 5: whether this GPU keeps the finest
    /// sun shadows (``Map3DSunShadow/keepsFinest(gpuName:)``).
    private var keepsFinestShadows = false
    /// Decision 417: the rung climbed to while the device keeps up and
    /// stepped down to while it cannot (fewer on the streets, the trains'
    /// far models nearer, fewer pixels), capped at the tier of the 3D look
    /// in Settings; and whether the map draws fewer pixels: for that, or
    /// as the 3D look, Low Power Mode or the phone's heat say
    /// (``Map3DQuality``).
    private var load = Map3DLoadGovernor()
    /// Decision 460: what is left to the app, looked at every half second.
    private var memoryWatch = Map3DMemoryWatch()
    private var level: Map3DLoadLevel? { quality.tier(device: deviceTier) == nil ? nil : load.level }
    private var drawsFewerPixels = false
    /// Decision 2001: the tier of the views that follow something, and what
    /// waits for the train to stand at a station.
    private var ride = Map3DRideAdaptiveQuality(base: .standard)
    /// The pixels' cap ``ride``'s tier had when the view was last laid out.
    private var rideScale: Double?
    /// Decision 2311: holds the pixels a point to what the GPU keeps up
    /// with, under what the rules above allow.
    private var adaptiveScale = Map3DAdaptiveScaleGovernor()
    private var warmUp = Map3DWarmUp()
    /// Decision 610: whether the real buildings' street fronts are drawn
    /// (``Map3DRealFacade/draws(quality:lowPower:heat:tier:)``).
    private var drawsFacades = false
    /// Decision 617: whether the glows round the lights are drawn
    /// (``Map3DGlow/draws(quality:lowPower:heat:tier:overBudget:)``).
    private var drawsGlows = false
    /// Phase 4b: rigid-body micro-animation guardrail budget, evaluated
    /// alongside ``drawsGlows`` in ``applyQuality()``.
    private(set) var microAnimBudget: Map3DMicroAnim.Budget = .off
    /// Decision 259: how much street life the device draws now; PERF_3D_RAIN:
    /// and how many rain streaks fall (``Map3DRain/streakCount(_:)``).
    private var streetDetail: Map3DStreetDetail {
        level.map { $0.streets >= .fewestOnStreets ? $0.tier.streetDetail.lowered : $0.tier.streetDetail } ?? .off
    }
    /// Decision 238's later note: the 3D look chosen in Settings.
    var quality = Map3DQuality.automatic {
        didSet {
            guard quality != oldValue else { return }
            startClimbing()
            adaptiveScale.restart()
            ride.choose(quality)
            rememberRide()
            applyQuality()
            setNeedsLayout()
        }
    }
    /// Decision 352: with Reduce Motion the screens hold one picture;
    /// decision 356: and the water's ripples stand still.
    var reduceMotion = false {
        didSet {
            if reduceMotion != oldValue { applyQuality() }
        }
    }
    /// Decision 230: the train models, and a buffer of each one's vertices;
    /// decision 608: the pack without its vertices, which are only in the
    /// buffers (``Map3DUploadedModels``, shared by every 3D view).
    private var models: (pack: Map3DModelPack, buffers: Map3DModelBuffers)?
    /// Decision 617: every model's glow spots (``Map3DGlow/Table``) and
    /// the buffer holding them, made once with the models.
    private var glowSpots: (table: Map3DGlow.Table, buffer: MTLBuffer)?
    /// Map3D phone performance, step 5: the street furniture too small to
    /// cast a sun shadow (``Map3DSunShadow/propsCastingNone(in:)``), found
    /// once with the models.
    private var sunCastingNone: Set<Int> = []
    /// Decision 1217 (PR 2B): models verified as closed outward CCW solids,
    /// drawn with GPU `.back` culling.
    private var closedCCWModels: Set<Int> = []
    /// Track 4b: precomputed street prop distance LOD tiers (small <= 420 m,
    /// medium <= 950 m, tall/lamps/trees full detailed range).
    private var propLOD: Map3DPropLOD.Table?
    /// Track 4b: dedicated screen-door dissolve pipelines for brand-new streamed
    /// chunks during their 0.28 s smoothstep reveal (leaving steady-state
    /// `pipeline` / `boxPipeline` free of `discard_fragment()` for Early-Z).
    private var revealPipeline: MTLRenderPipelineState?
    private var boxRevealPipeline: MTLRenderPipelineState?
    /// Track 4b: GPU buffers removed/replaced on the main thread, deferred to
    /// Metal's background completion handler so buffer deallocation never stalls
    /// the 60 fps main thread.
    private var retiredBuffers: [MTLBuffer] = []
    private struct RetiredBuffers: @unchecked Sendable { let buffers: [MTLBuffer] }
    private var transparentGlass = Map3DTransparentGlass.Cache(models: [])
    /// Decision 1212: three-slot ring signature cache for ``Map3DPropBatch``,
    /// paired with `frameBuffers.buffer(.propBatch, ...)`. Holds each ring
    /// slot's source buffers so `ObjectIdentifier` cannot alias across chunk reloads.
    private var propBatchCache = Map3DPropBatch.RingCache<ObjectIdentifier>()
    private var propBatchSources: [[MTLBuffer]] = Array(repeating: [], count: Map3DFrameBuffers<MTLBuffer>.sets)
    /// Decision 1437: the city's kit layouts' shared prototypes on the GPU
    /// (``Map3DCityKitPrototypes``), each made the first time a chunk
    /// close up draws it and kept; and the ring cache of the frame's batch
    /// of their instances, as the street furniture's.
    private var cityKitPrototypes: [Int: IndexedMesh] = [:]
    private var cityKitBatchCache = Map3DPropBatch.RingCache<ObjectIdentifier>()
    private var cityKitBatchSources: [[MTLBuffer]] = Array(repeating: [], count: Map3DFrameBuffers<MTLBuffer>.sets)
    /// Decision 1989: the repeated landmarks' shared meshes on the GPU
    /// (``Map3DLandmarkPrototypes``), one near and one far each, made the
    /// first time a chunk that holds one is drawn and kept.
    private var landmarkPrototypes: [Int: (near: IndexedMesh, far: IndexedMesh)] = [:]
    /// Decision 1989: the fragment stages the chunks take and no other
    /// instanced model does (the sun's map in one tap, decision 342's
    /// cones, a streamed chunk's reveal) behind the instanced vertex
    /// stage, so a landmark drawn as an instance looks as its copy in the
    /// chunk's mesh did.
    private var landmarkOneTapPipeline: MTLRenderPipelineState?
    private var landmarkSeeThroughPipeline: MTLRenderPipelineState?
    private var landmarkRevealPipeline: MTLRenderPipelineState?
    /// Decision 1666: Wave B1 street vehicle prototypes uploaded lazily on
    /// first draw (`0..<Map3DStreetVehiclesWaveB1.prototypes.count`).
    private var waveB1VehiclePrototypes: [Int: (vertices: MTLBuffer, vertexCount: Int)] = [:]
    private var glassDrawing: Map3DGlassPipeline?
    /// Decision 672: seeing underground, see-through, neither tested
    /// against the depth nor writing it.
    private var xrayDrawing: (pipeline: MTLRenderPipelineState, depth: MTLDepthStencilState)?
    /// Decision 672: the tunnels and underground platforms seen through
    /// the ground, made into buffers when given; `nil` (the switch off,
    /// the default): nothing of it is kept or drawn.
    var xray: Map3DXRay? {
        didSet {
            guard let mesh = xray?.mesh, !mesh.isEmpty, let vertices = makeBuffer(mesh.vertices), let indices = makeBuffer(mesh.indices) else {
                xrayBuffers = nil
                return
            }
            xrayBuffers = (vertices, indices, mesh.indices.count)
            // Decision 2311: only that it is on is asked from here on; the
            // mesh lives in the buffers.
            xray = Map3DXRay()
        }
    }
    private var xrayBuffers: (vertices: MTLBuffer, indices: MTLBuffer, indexCount: Int)?
    /// Decision 1080 (SMALLSF-BUILDING-WIREFRAME): 3D wireframe highlight
    /// for a tapped building, landmark, station or track-laying demolition
    /// preview; `nil` draws nothing. Updated via ``setBuildingWireframe(_:revision:)``
    /// so clock ticks compare a single revision integer instead of vertex arrays.
    private var buildingWireframeRevision: UInt64 = 0
    private var wireframeBuffers: (visible: MTLBuffer, occluded: MTLBuffer, vertexCount: Int)?
    func setBuildingWireframe(_ mesh: Map3DBuildingWireframe.Mesh?, revision: UInt64) {
        guard revision != buildingWireframeRevision else { return }
        buildingWireframeRevision = revision
        guard let mesh, !mesh.isEmpty,
              let visible = makeBuffer(mesh.visibleVertices),
              let occluded = makeBuffer(mesh.occludedVertices) else {
            wireframeBuffers = nil
            return
        }
        wireframeBuffers = (visible, occluded, mesh.visibleVertices.count)
    }
    /// Playable 3D (Step 2): translucent 3D track-laying ghost ribbon and
    /// terrain-draped station catchment radius ring; `nil` draws nothing.
    /// Updated via ``setBuildPreview(_:revision:)`` so 600× simulation ticks
    /// compare one integer instead of scanning thousands of vertices.
    private var buildPreviewRevision: UInt64 = 0
    func setBuildPreview(_ mesh: Map3DBuildPreview.Mesh?, revision: UInt64) {
        guard revision != buildPreviewRevision || (mesh == nil && buildPreviewBuffers != nil) else { return }
        buildPreviewRevision = revision
        guard let mesh, !mesh.isEmpty else {
            buildPreviewBuffers = nil
            return
        }
        let visTri = mesh.visibleTriangles.isEmpty ? nil : makeBuffer(mesh.visibleTriangles)
        let occTri = mesh.occludedTriangles.isEmpty ? nil : makeBuffer(mesh.occludedTriangles)
        let visLine = mesh.visibleLines.isEmpty ? nil : makeBuffer(mesh.visibleLines)
        let occLine = mesh.occludedLines.isEmpty ? nil : makeBuffer(mesh.occludedLines)
        buildPreviewBuffers = (
            visTri, mesh.visibleTriangles.count,
            occTri, mesh.occludedTriangles.count,
            visLine, mesh.visibleLines.count,
            occLine, mesh.occludedLines.count
        )
    }
    private var buildPreviewBuffers: (
        visibleTri: MTLBuffer?, visibleTriCount: Int,
        occludedTri: MTLBuffer?, occludedTriCount: Int,
        visibleLine: MTLBuffer?, visibleLineCount: Int,
        occludedLine: MTLBuffer?, occludedLineCount: Int
    )?
    /// Decision 429: the signals' three models in `models`, and the game
    /// clock their lights follow (`nil`: as they stand, the main road
    /// green).
    private var signalModels: Map3DSignalTiming.Models?
    var signalClock: Map3DSignalTiming.Clock?
    /// Decision 1208: the active simulation speed, forwarded to
    /// ``Map3DMotionBudget`` so decorative street crowds halve at 60× and
    /// above and restore immediately when paused or at 1×/10×.
    var simulationSpeed: GameSpeed = .x1
    /// Decision 445: the pedestrian signals' faces and countdowns in
    /// `models`, drawn close up as `signalClock` shows.
    private var walkModels: Map3DPedestrianSignal.Models?
    /// Review K2-6: how far their little green men have walked, carried
    /// from frame to frame.
    private var walkPace = Map3DPedestrianSignal.Pace()
    var onStats: (@MainActor (Stats) -> Void)?
    /// Decision 358: the camera each frame, once it has moved, and when.
    var onCamera: (@MainActor (Map3DCamera, CFTimeInterval) -> Void)?
    /// Decision 1340: the photo mode's trackside camera (decision 1319),
    /// which turns a camera standing by the track toward a train each
    /// frame, once the trains are placed and before ``onCamera``. Not
    /// asked while a vehicle is followed; it takes over from a flight.
    var steerCamera: (@MainActor (Map3DTrains.Frame, Map3DCamera, CFTimeInterval) -> Map3DCamera)?
    /// Decision 1348: notified when ``fly(reduceMotion:to:)`` clears
    /// ``steerCamera``, so the photo mode resets its trackside UI flag.
    var onSteerCameraCleared: (@MainActor () -> Void)?
    /// Forward horizontal heading (scene x, z) of the currently followed
    /// vehicle, including player trains, so `Map3DChunkStreamer` prefetches
    /// the forward corridor even while paused, accelerating, or curving.
    private(set) var followedForward: SIMD2<Float>?
    /// Decision 711: memory runs short (the system's warning, or little
    /// left to the app): the chunks out of the camera's reach are let go.
    var onMemoryShort: (@MainActor () -> Void)?
    /// Decision 711: the bytes of the chunks' buffers held.
    /// FOLLOW-FPS-154: summed in place; `reduce` copied every chunk (its
    /// dozen buffers retained and released) three times a frame.
    var heldBytes: Int {
        var total = 0
        for index in chunks.indices { total += chunks[index].bytes }
        // Decision 1437: the kit layouts' prototypes, once for every chunk.
        for prototype in cityKitPrototypes.values { total += prototype.vertices.length + prototype.indices.length }
        // Decision 1989: and the repeated landmarks' shared meshes.
        for prototype in landmarkPrototypes.values {
            total += prototype.near.vertices.length + prototype.near.indices.length + prototype.far.vertices.length + prototype.far.indices.length
        }
        // Decision 1666: Wave B1 street vehicle prototypes, once per prototype.
        for prototype in waveB1VehiclePrototypes.values { total += prototype.vertices.length }
        return total
    }
    /// Decision 578: whether the chunks round the platform the station view
    /// stands on are built; until they are, the camera stays above and
    /// behind the train, and flies to the platform once they are.
    var lookoutBuilt: (@MainActor (Map3DPoint) -> Bool)?
    /// Decision 606 (續): whether the ground round a followed real train
    /// is built, with the city in full.
    var trainGroundBuilt: (@MainActor (Map3DPoint) -> Bool)?
    private var lookoutWasBuilt = true

    /// Decision 1244: the triangles the sun's shadow map took the last
    /// time it was drawn again, for the debug numbers.
    private var sunMapTriangles = 0

    /// Track 4a: a packed scene mesh on the GPU (32 B vertices + automatic
    /// `UInt16` indices when `vertices.count <= 65_535`, falling back to `UInt32`).
    /// Decisions 2302 and 2530: a chunk's own at 20 B (``Map3DCompactMesh``), its
    /// places on a texture from `placesOffset` of the same buffer.
    struct IndexedMesh {
        let vertices: MTLBuffer
        var placesOffset = 0
        let indices: MTLBuffer
        let indexCount: Int
        let indexType: MTLIndexType
        var indexStride: Int { indexType == .uint16 ? 2 : 4 }
    }

    /// WURI-FPS (decision 1027): internal, so a streamed block's chunks
    /// are made on the thread that built them (``Map3DReadyChunks``).
    struct Chunk {
        let vertices: MTLBuffer
        /// Decision 2302: as ``IndexedMesh/placesOffset``.
        let placesOffset: Int
        let indices: MTLBuffer
        let indexCount: Int
        let indexType: MTLIndexType
        var indexStride: Int { indexType == .uint16 ? 2 : 4 }
        /// Decision 238: how many of the indices are its ground, track and
        /// roads, and its city simplified for afar, if it has a city.
        let baseIndexCount: Int
        let far: IndexedMesh?
        /// Decision 455: the simplified city's boxes, an instance each of
        /// the one box (``Map3DBoxInstance``), and the triangles they make.
        let farBoxes: (instances: MTLBuffer, count: Int, triangles: Int)?
        /// Decision 709: what it draws from afar at each level, the first
        /// so many of its base indices, far indices, boxes and shadows.
        let farLevels: [Map3DFarDetail.Counts]
        /// Decision 2348: its simple ground, for afar, is in its buffers
        /// after its ``indexCount`` indices.
        var farGroundStart: Int { indexCount }
        /// Whether it was drawn in full last frame (decision 238's margin).
        var detailed = false
        /// Decision 267: its closest detail, and whether it was drawn last
        /// frame.
        let close: IndexedMesh?
        /// Decision 1437: its kit layouts close up, an instance each of
        /// a shared prototype (``Map3DCityKitRuns``), drawn when ``close``
        /// is; `nil` with none.
        let cityKits: (instances: MTLBuffer, runs: [Map3DCityKitRuns.Run])?
        /// Decision 1989: its landmarks made of a shared mesh, an instance
        /// each (``Map3DLandmarkRuns``), drawn in full with its city and
        /// from afar with its ``far``, and the triangles of each; `nil`
        /// with none.
        var landmarks: (instances: MTLBuffer, runs: [Map3DCityKitRuns.Run], near: Int, far: Int)?
        var closeUp = false
        /// Decision 445: whether it is near enough for the pedestrian
        /// signals, as close up but whether or not it has a closest detail.
        var walksClose = false
        /// The boxes standing in for some of `close`'s models: drawn in
        /// full, but not close up.
        let standIn: IndexedMesh?
        /// Decision 232: its shadows, if it has any.
        let shadows: IndexedMesh?
        /// Decision 1212: static metadata for skipping dark-only or light-pool-only
        /// chunks when the active pass draws none of that kind.
        let shadowsHasDarkShadow: Bool
        let shadowsHasLightPool: Bool
        /// Decision 244: its street furniture's instances, sorted by model,
        /// and where each model's run of them starts.
        /// Decision 429: a run a model and signal group for the frame, one
        /// a model for the sun's shadow map (``Map3DPropRuns``).
        let props: (instances: MTLBuffer, runs: [Map3DPropRuns.Run], shapes: [Map3DPropRuns.Run])?
        /// Decision 352: its signs' instances.
        let signs: (instances: MTLBuffer, count: Int)?
        let minimum: Map3DPoint
        let maximum: Map3DPoint
        /// Decision 342: where it is and its city's tops, for the cones
        /// of ``Map3DSeeThrough``.
        let column: Int
        let row: Int
        let cityTops: [Float]
        /// Decision 368: built without its city in full, so drawn
        /// simplified until built again.
        let coarse: Bool
        /// Decision 1400: a raised deck crosses it (``Map3DScene/Chunk/raisedDeck``).
        var raisedDeck = false
        /// Decision 2357: a landmark of the skyline stands in it.
        var holdsSkyline = false
        /// Decision 1651 (`YEO-4`): station building index ranges in `indices`
        /// and `far.indices`, kept vivid when Architectural Clay mode is active.
        var stationNearRange: Range<Int> = 0..<0
        var stationFarRange: Range<Int> = 0..<0
        /// Decision 610: the real buildings' street fronts, made into
        /// buffers only once the chunk is drawn close up with them on
        /// (``drawsFacades``), and let go when they go off; whether they
        /// were drawn last frame.
        let facadeMesh: Map3DMesh
        var facade: IndexedMesh?
        var frontsUp = false
        /// Track 4b: timestamp when a brand-new streamed chunk arrived, driving
        /// its 0.28 s smoothstep reveal (`nil` for initial scene & in-place updates).
        var revealedAt: CFTimeInterval? = nil

        var allBuffers: [MTLBuffer] {
            [vertices, indices, far?.vertices, far?.indices, farBoxes?.instances, close?.vertices, close?.indices, cityKits?.instances, landmarks?.instances,
             standIn?.vertices, standIn?.indices, shadows?.vertices, shadows?.indices, props?.instances, signs?.instances,
             facade?.vertices, facade?.indices].compactMap { $0 }
        }
        /// Decision 711: how much of it this frame draws within the still
        /// scene's budget (``Map3DSceneBudget``).
        var share = Map3DSceneBudget.Share.whole
        /// Decisions 709 and 1244: the level it was last drawn at from
        /// afar, its own (``Map3DFarDetail/distance(minimum:maximum:from:)``),
        /// held at a step (``Map3DFarDetail/level(distance:was:)``).
        var farLevel = 0
        /// What the budget gave it in the last frame that had it in view,
        /// `nil` when that frame did not: the budget keeps a chunk at what
        /// it drew a little past itself (REVIEW-L20 P2-3).
        var shareWas: Map3DSceneBudget.Share?
        /// Decision 711: its buffers' bytes (the street fronts' apart).
        var bytes = 0

        /// Decision 711: its triangles as the camera asks, simplified and
        /// as its ground alone. Decision 709: simplified, what the far
        /// `level` draws of it this frame, not all it holds.
        /// Decision 2348: by a camera `distance` from what it looks at.
        func cost(pack: Map3DModelPack?, level: Int, distance: Float, quality: Map3DQuality) -> Map3DSceneBudget.Cost {
            let afar = Map3DFarDetail.drawn(farLevels[level], distance: distance), shadow = (shadows?.indexCount ?? 0) / 3
            let ground = afar.baseTriangles
            // Decision 1418: and its tree clumps, when the frame draws them.
            var simplified = ground + (far == nil ? 0 : afar.far / 3) + (farBoxes == nil ? 0 : afar.boxTriangles + Map3DFarCanopy.triangles(afar, quality: quality))
                + (shadows == nil ? 0 : afar.shadows / 3)
            // Decision 1989: and its landmarks drawn as instances.
            simplified += landmarks?.far ?? 0
            guard detailed else { return Map3DSceneBudget.Cost(whole: simplified, simplified: simplified, ground: ground) }
            var whole = indexCount / 3 + (standIn?.indexCount ?? 0) / 3 + shadow + 2 * (signs?.count ?? 0)
            whole += landmarks?.near ?? 0
            if let pack, let props {
                for run in props.runs where run.model < pack.models.count { whole += pack.models[run.model].triangleCount * run.count }
            }
            return Map3DSceneBudget.Cost(whole: whole, simplified: simplified, ground: ground)
        }
    }

    /// Decision 2364: a chunk as this frame draws it: its place in ``chunks``
    /// and plain numbers. A list of them retains nothing, where each copy of
    /// a ``Chunk`` retains and releases every buffer and array it holds.
    private struct DrawnChunk {
        /// Its place in ``chunks``, which stays as it is until the frame's
        /// commands are handed over.
        let at: Int
        let column: Int
        let row: Int
        let holdsSkyline: Bool
        let walksClose: Bool
        let farLevel: Int
        /// What the budget gave it last frame (``Chunk/shareWas``).
        let shareWas: Map3DSceneBudget.Share?
        // As the camera asks, then as the budget leaves it; ``chunks`` keeps
        // the camera's own `closeUp` and `frontsUp`, for their margins.
        var detailed: Bool
        var closeUp: Bool
        var frontsUp: Bool
        var share = Map3DSceneBudget.Share.whole
    }

    /// Decision 2364: the lists a frame works out, kept from one frame to
    /// the next so they are not allocated anew. Emptied as each frame ends
    /// (``letGo()``), so no buffer is held between frames.
    private struct FrameScratch {
        var visible: [DrawnChunk] = []
        var nearestFirst: [(place: Int, distance: Float)] = []
        var costs: [Map3DSceneBudget.Cost] = []
        var sharesWere: [Map3DSceneBudget.Share?] = []
        var visibleNearest: [DrawnChunk] = []
        var visibleNearestMeta: [(seen: Bool, reveal: Float)] = []
        var seenChunks: [(chunk: DrawnChunk, afar: Map3DFarDetail.Counts)] = []
        var cars: [Map3DInstance] = []
        var openCars: [Map3DInstance] = []
        var life: [Map3DInstance] = []
        var waveB1: [Map3DInstance] = []
        var farBoxes: [Map3DFarBoxBatch.Entry] = []
        var farBoxSources: [MTLBuffer] = []
        var propRuns: [Map3DPropBatch.Run] = []
        var propSources: [MTLBuffer] = []
        var kitRuns: [Map3DPropBatch.Run] = []
        var kitSources: [MTLBuffer] = []
        var landmarks = LandmarkList()
        var signs: [Map3DSignBatch.Entry] = []
        var signSources: [MTLBuffer] = []
        var sourceIDs: [ObjectIdentifier] = []
        var glowRuns: [(instances: MTLBuffer, offset: Int, model: Int, count: Int)] = []
        var chunkShadows: [(mesh: IndexedMesh, count: Int)] = []
        // The sun's shadow map's own, filled while the frame's are in use.
        var sunSeen: [Int] = []
        var sunBoxes: [Map3DFarBoxBatch.Entry] = []
        var sunBoxSources: [MTLBuffer] = []
        var sunPropRuns: [Map3DPropBatch.Run] = []
        var sunPropSources: [MTLBuffer] = []
        var sunKitRuns: [Map3DPropBatch.Run] = []
        var sunKitSources: [MTLBuffer] = []
        var sunLandmarks = LandmarkList()

        /// Chunks' landmarks made of a shared mesh, and the buffers they
        /// are in.
        struct LandmarkList {
            var entries: [Map3DLandmarkBatch.Entry] = []
            var sources: [MTLBuffer] = []

            mutating func letGo() {
                entries.removeAll(keepingCapacity: true)
                sources.removeAll(keepingCapacity: true)
            }
        }

        mutating func letGo() {
            visible.removeAll(keepingCapacity: true)
            nearestFirst.removeAll(keepingCapacity: true)
            costs.removeAll(keepingCapacity: true)
            sharesWere.removeAll(keepingCapacity: true)
            visibleNearest.removeAll(keepingCapacity: true)
            visibleNearestMeta.removeAll(keepingCapacity: true)
            seenChunks.removeAll(keepingCapacity: true)
            cars.removeAll(keepingCapacity: true)
            openCars.removeAll(keepingCapacity: true)
            life.removeAll(keepingCapacity: true)
            waveB1.removeAll(keepingCapacity: true)
            farBoxes.removeAll(keepingCapacity: true)
            farBoxSources.removeAll(keepingCapacity: true)
            propRuns.removeAll(keepingCapacity: true)
            propSources.removeAll(keepingCapacity: true)
            kitRuns.removeAll(keepingCapacity: true)
            kitSources.removeAll(keepingCapacity: true)
            landmarks.letGo()
            signs.removeAll(keepingCapacity: true)
            signSources.removeAll(keepingCapacity: true)
            sourceIDs.removeAll(keepingCapacity: true)
            glowRuns.removeAll(keepingCapacity: true)
            chunkShadows.removeAll(keepingCapacity: true)
            sunSeen.removeAll(keepingCapacity: true)
            sunBoxes.removeAll(keepingCapacity: true)
            sunBoxSources.removeAll(keepingCapacity: true)
            sunPropRuns.removeAll(keepingCapacity: true)
            sunPropSources.removeAll(keepingCapacity: true)
            sunKitRuns.removeAll(keepingCapacity: true)
            sunKitSources.removeAll(keepingCapacity: true)
            sunLandmarks.letGo()
        }
    }
    /// Decision 2466: per-frame working state shared across `draw(_:)`'s
    /// `@inline(never)` phases, allocated once on the view and cleared in
    /// `defer` so each phase keeps a small stack frame with zero per-frame
    /// heap allocation and no GPU resources retained between frames.
    private final class DrawFrame {
        var waited = 0.0
        var drawCalls = 0
        var triangles = 0
        var sceneTriangles = 0
        var sunMapNow = 0
        var sunShadowBegan = 0.0
        var sunShadowDrawCalls = 0
        var opaqueSceneBegan = 0.0
        var opaqueSceneDrawCalls = 0
        var movingItemsBegan = 0.0
        var movingItemsDrawCalls = 0
        var translucentAndLateBegan = 0.0
        var framePassEnded = 0.0
        var redrawsSunMap = false
        var stillTrees = false
        var frame: Map3DTrains.Frame?
        var doorBuffers: [Int: MTLBuffer] = [:]
        var followedSubject: Map3DFollow.Subject?
        var below = false
        var camera = Map3DCamera()
        var cabVariant: Map3DCabVariant?
        var matrix = Map3DMatrix.identity
        var sunRegion: (drawn: Map3DSunShadow.Region?, redraw: Map3DSunShadow.Region?) = (nil, nil)
        var skylineCamera: Map3DCamera?
        var mountainsDrawn: MountainBuffer?
        var uniforms: [Float] = []
        var skyline: [Int] = []
        var seeThrough: Map3DSeeThrough?
        var lifePeople = 0
        var lifeVehicles = 0
        var glassVertices: [Map3DVertex] = []
        var boxMesh: Map3DMesh?
        var shadowMesh: Map3DMesh?
        var glows = false
        var trainGlowFloats: [Float] = []
        var steamPuffFloats: [Float] = []
        var fireworkFloats: [Float] = []
        var boards = Map3DTrainBoardDrawing.Frame()
        var boardDots: MTLTexture?
        var drawsXRay = false
        var xrayCarMesh: Map3DMesh?
        var farBoxPlan: Map3DFarBoxBatch.MainPlan?
        var landmarkPlan: Map3DLandmarkBatch?
        var signPlan: Map3DSignBatch.Plan?
        var hasDarkShadowsActive = false
        var hasLightPoolsActive = false
        var drawsDynamicShadows = false
        var fills = false
        var trainBoxes: (mesh: IndexedMesh, triangles: Int)?
        var trainShadows: (mesh: IndexedMesh, triangles: Int)?
        var farBoxSolidBuffer: MTLBuffer?
        var farBoxSeeThroughBuffer: MTLBuffer?
        var signBatchBuffer: MTLBuffer?
        var activePropBatch: (batch: Map3DPropBatch, buffer: MTLBuffer)?
        var activeKitBatch: (batch: Map3DPropBatch, buffer: MTLBuffer)?
        var landmarkInstances: MTLBuffer?
        var xrayCars: (vertices: MTLBuffer, indices: MTLBuffer, indexCount: Int)?
        var cars: MTLBuffer?
        var lifeDraw: MTLBuffer?
        var waveB1Draw: MTLBuffer?
        var glassBuffer: (buffer: MTLBuffer, vertices: Int)?
        var trainGlows: MTLBuffer?
        var steamPuffsBuffer: MTLBuffer?
        var fireworksBuffer: MTLBuffer?
        var activeChunkPipeline: MTLRenderPipelineState?
        var activeLandmarkPipeline: MTLRenderPipelineState?
        var activeBoxPipeline: MTLRenderPipelineState?

        func letGo() {
            waited = 0
            drawCalls = 0
            triangles = 0
            sceneTriangles = 0
            sunMapNow = 0
            sunShadowBegan = 0
            sunShadowDrawCalls = 0
            opaqueSceneBegan = 0
            opaqueSceneDrawCalls = 0
            movingItemsBegan = 0
            movingItemsDrawCalls = 0
            translucentAndLateBegan = 0
            framePassEnded = 0
            redrawsSunMap = false
            stillTrees = false
            frame = nil
            doorBuffers.removeAll(keepingCapacity: true)
            followedSubject = nil
            below = false
            cabVariant = nil
            sunRegion = (nil, nil)
            skylineCamera = nil
            mountainsDrawn = nil
            uniforms = []
            skyline = []
            seeThrough = nil
            lifePeople = 0
            lifeVehicles = 0
            glassVertices = []
            boxMesh = nil
            shadowMesh = nil
            glows = false
            trainGlowFloats = []
            steamPuffFloats = []
            fireworkFloats = []
            boards = Map3DTrainBoardDrawing.Frame()
            boardDots = nil
            drawsXRay = false
            xrayCarMesh = nil
            farBoxPlan = nil
            landmarkPlan = nil
            signPlan = nil
            hasDarkShadowsActive = false
            hasLightPoolsActive = false
            drawsDynamicShadows = false
            fills = false
            trainBoxes = nil
            trainShadows = nil
            farBoxSolidBuffer = nil
            farBoxSeeThroughBuffer = nil
            signBatchBuffer = nil
            activePropBatch = nil
            activeKitBatch = nil
            landmarkInstances = nil
            xrayCars = nil
            cars = nil
            lifeDraw = nil
            waveB1Draw = nil
            glassBuffer = nil
            trainGlows = nil
            steamPuffsBuffer = nil
            fireworksBuffer = nil
            activeChunkPipeline = nil
            activeLandmarkPipeline = nil
            activeBoxPipeline = nil
        }
    }
    private var scratch = FrameScratch()
    private let drawFrame = DrawFrame()
    /// The chunks this frame draws, the nearest first, and their far boxes.
    private var visibleNearest: [DrawnChunk] { scratch.visibleNearest }
    private var farBoxes: [Map3DFarBoxBatch.Entry] { scratch.farBoxes }
    /// Decision 2364: the last frame's uniforms' array, for the next to fill.
    private var uniformStore: [Float] = []

    private let queue: MTLCommandQueue
    /// Decision 1211: compile-time specialized opaque/instanced pipeline matrix
    /// (<= 10 PSOs) keyed by runtime shadow, tap, reflection and street-life needs.
    private let specialized: SpecializedPipelines
    private let instancedPipeline: MTLRenderPipelineState
    /// Decision 342: the city in front of the trains, seen through
    /// (``Map3DSeeThrough``).
    private let seeThroughPipeline: MTLRenderPipelineState
    /// Decision 455: the simplified city's boxes, each vertex made of its
    /// box's instance and its number in the one box's
    /// (``Map3DBoxInstance/indices``), solid and seen through.
    private let boxSeeThroughPipeline: MTLRenderPipelineState
    private let boxIndices: MTLBuffer
    /// Decision 232 + Decision 1212: ground shadows and street light pools,
    /// split so static chunks keep `kEnableShadowHeightGuard = false` while
    /// dynamic train/aircraft shadows fade out when floating over lower terrain.
    private let chunkShadowPipeline: MTLRenderPipelineState
    private let dynamicShadowPipeline: MTLRenderPipelineState
    private let shadowDepthState: MTLDepthStencilState
    private let depthState: MTLDepthStencilState
    /// Decision 347: the sky behind everything.
    private let skyPipeline: MTLRenderPipelineState
    private let skyDepthState: MTLDepthStencilState
    /// Decision 231: the surfaces' textures, one layer each.
    private let surfaces: MTLTexture
    /// Decision 1214 (PR 2A): instance-level GPU colour lookup table bound at
    /// vertex `buffer(3)` for `map3dInstancedVertex` (trains and pedestrians).
    private let paintLUT: Map3DPaintLUT
    private let paintLUTBuffer: MTLBuffer
    /// Decision 352: the signs' pipeline and their atlas; none where the
    /// shader or the picture does not load (the map is drawn without).
    /// Decision 2388: the atlas is the scene's own (``Map3DScene/signSheet``),
    /// one at a time, and none for a scene that hangs no signs.
    private var signDrawing: (pipeline: MTLRenderPipelineState, atlas: MTLTexture)?
    private var signPipeline: MTLRenderPipelineState?
    private var signPicture: String?
    /// Decision 2598: sign atlas requested while inactive/backgrounded,
    /// applied once active so GPU mipmap generation never runs in background.
    private var pendingSignPicture: String?
    /// Decision 2598: set if `makeSurfaces` deferred mipmap generation while
    /// backgrounded; completed on the next active foreground turn.
    private var needsSurfaceMipmaps = false
    /// Decision 2598: thread-safe reference to the most recently committed
    /// command buffer, drained on `didEnterBackgroundNotification` without
    /// retaining `self`.
    private struct CommandBufferRef: @unchecked Sendable {
        let buffer: MTLCommandBuffer
    }
    private struct SubmittedCommandBox: Sendable {
        var command: CommandBufferRef?
        var id: UInt64 = 0
    }
    private let lastSubmittedCommands = OSAllocatedUnfairLock(initialState: SubmittedCommandBox())
    /// Decision 617: the glows' pipelines (round the models' lights, round
    /// the signs), added to the picture, tested against the depth and
    /// writing none; none where they do not load (no glows are drawn).
    private var glowDrawing: (spots: MTLRenderPipelineState, signs: MTLRenderPipelineState?, depth: MTLDepthStencilState)?
    /// Decision 357: the sun's shadow map's pipelines (the chunks, the
    /// street furniture) and depth test; none where they do not load (the
    /// map is drawn with decision 232's shadows alone).
    private var sunDrawing: (chunks: MTLRenderPipelineState, instanced: MTLRenderPipelineState, boxes: MTLRenderPipelineState,
                             depth: MTLDepthStencilState)?
    /// Decision 357: the map, the region it was drawn for and when, and
    /// whether the scene changed since. A texel of nothing in its place
    /// while there is none, so the shaders always have one.
    private var sunMap: MTLTexture?
    private var sunDrawn: Map3DSunShadow.Region?
    /// Decision 1285: what the weather has left on the surfaces (how wet,
    /// how much snow), which way the depth map above is drawn (from the
    /// sun, or from straight above as the rain's shelter) and how far the
    /// trees sway, moved on once a frame.
    private var surfaceWeather = Map3DSurfaceWeather()
    /// Decision 1285: this frame's rows for each model of a tree
    /// (``Map3DFoliage/updateTable(_:wind:seconds:season:region:snow:)``).
    private var foliageRows: [Int: [Float]] = [:]
    /// Decision 1295: scratch uniform buffer reused across vegetation model
    /// draws inside a frame so switching tree models does not allocate.
    private var drawUniformScratch: [Float] = []
    private var sunDrawnAt: CFTimeInterval = 0
    private var sunSceneChanged = true
    private var noSunMap: MTLTexture?
    /// Decision 357: how the sun's shadows are drawn now (``Map3DSunShadow/plan(_:lowPower:heat:overBudget:)``).
    private var sunPlan: Map3DSunShadow.Plan?
    /// Decision 450: whether the trains' glass and stainless mirror, 0 or 1
    /// (``Map3DReflection/trainStrength(_:lowPower:heat:)``).
    private var trainMaterials: Float = 0
    private var chunks: [Chunk] = []
    /// Decision 1678: the chunks of a scene shown a part at a time
    /// (``showStaged(_:keeping:)``) not yet placed, and whether the task
    /// that places them runs.
    private var staged: [Map3DScene.Chunk] = []
    private var staging = false
    /// Decision 2454: where those whose buffers are being made off the main
    /// thread go; one placed, let go or queued anew there meanwhile is left
    /// out (``unstage(_:)``) and the older buffers are dropped.
    private var stagingNow: Set<Map3DStreaming.Key> = []
    /// Decision 1863: the chunks of the scene last shown whose meshes were
    /// gone when they were wanted (a view made anew of a scene another one
    /// drew): for ``Map3DChunkStreamer`` to build again
    /// (``takeWithoutMeshes()``).
    private var withoutMeshes: Set<Map3DStreaming.Key> = []
    /// Decision 1325: the platform guides of the streamed chunks drawn,
    /// kept beside ``chunks`` (placed, kept and let go with them), so a
    /// train stopping beyond the scene's own region opens its doors.
    private(set) var streamedPlatforms = Map3DTrainDoors.StreamedPlatforms()
    private let gpuTimes = OSAllocatedUnfairLock(initialState: [Double]())
    private var cpuTimes: [Double] = []
    private var waitTimes: [Double] = []
    private var frames = 0
    private var lastStats = CACurrentMediaTime()
    private var lastCounts = (drawCalls: 0, triangles: 0, scene: 0, rest: 0)
    private var lastLife = (people: 0, vehicles: 0)
    /// Decision 485: the main run loop's busy stretches, from waking to
    /// waiting again, over the last half second.
    private var mainBusy = (total: 0.0, longest: 0.0)
    /// WURI-FPS (decision 1027): the longest handing over of chunks since
    /// the last stats (``Stats/placingLongestMilliseconds``).
    private var placingLongest = 0.0

    /// Runs `body`, the chunks handed over, and notes how long it took.
    private func placing(_ body: () -> Void) {
        let start = CACurrentMediaTime()
        body()
        placingLongest = max(placingLongest, CACurrentMediaTime() - start)
    }
    private var mainAwake: CFTimeInterval?
    private var mainObservers: [CFRunLoopObserver] = []

    /// The view, or `nil` where the device has no Metal or the shaders do
    /// not load.
    /// Decision 365: `samples` a pixel against jagged edges
    /// (``Map3DQuality/samplesPerPixel(device:)``: two on Automatic below
    /// the A17 Pro since 2026-12-03), fixed while the view lives; a GPU
    /// that cannot take that many takes four, or one
    /// (``Map3DQuality/supportedSamples(_:supports:)``).
    static func make(samples asked: Int = 4) -> Map3DMetalView? {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let compactVertexFunction = library.makeFunction(name: "map3dCompactVertex"),
              let instancedFunction = library.makeFunction(name: "map3dInstancedVertex"),
              let compactShadowVertex = library.makeFunction(name: "map3dCompactShadowVertex"),
              let shadowVertex = library.makeFunction(name: "map3dShadowVertex"),
              let boxVertex = library.makeFunction(name: "map3dBoxVertex"),
              let skyVertex = library.makeFunction(name: "map3dSkyVertex"),
              let skyFragment = library.makeFunction(name: "map3dSkyFragment")
        else { return nil }
        // Decision 2311: beside the pipelines made here, on another thread,
        // so the first frame does not make them on this one.
        Task.detached(priority: .userInitiated) { guard !Task.isCancelled else { return }; Map3DWarmUp.readyTables() }
        let samples = Map3DQuality.supportedSamples(asked) { device.supportsTextureSampleCount($0) }
        // 40-byte vertex descriptor for pre-baked Map3DModelPack models, glass & xray.
        let vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.attributes[1].format = .float3
        vertexDescriptor.attributes[1].offset = 12
        vertexDescriptor.attributes[1].bufferIndex = 0
        vertexDescriptor.attributes[2].format = .uchar4Normalized
        vertexDescriptor.attributes[2].offset = 24
        vertexDescriptor.attributes[2].bufferIndex = 0
        vertexDescriptor.attributes[3].format = .float3
        vertexDescriptor.attributes[3].offset = 28
        vertexDescriptor.attributes[3].bufferIndex = 0
        vertexDescriptor.layouts[0].stride = MemoryLayout<Map3DVertex>.stride
        // Track 4a: 32-byte packed vertex descriptor for the models drawn as instances (-20%).
        let packedVertexDescriptor = MTLVertexDescriptor()
        packedVertexDescriptor.attributes[0].format = .float3
        packedVertexDescriptor.attributes[0].offset = 0
        packedVertexDescriptor.attributes[0].bufferIndex = 0
        packedVertexDescriptor.attributes[1].format = .short2Normalized
        packedVertexDescriptor.attributes[1].offset = 12
        packedVertexDescriptor.attributes[1].bufferIndex = 0
        packedVertexDescriptor.attributes[2].format = .uchar4Normalized
        packedVertexDescriptor.attributes[2].offset = 16
        packedVertexDescriptor.attributes[2].bufferIndex = 0
        packedVertexDescriptor.attributes[3].format = .float2
        packedVertexDescriptor.attributes[3].offset = 20
        packedVertexDescriptor.attributes[3].bufferIndex = 0
        packedVertexDescriptor.attributes[4].format = .short
        packedVertexDescriptor.attributes[4].offset = 28
        packedVertexDescriptor.attributes[4].bufferIndex = 0
        packedVertexDescriptor.layouts[0].stride = MemoryLayout<Map3DPackedVertex>.stride
        // Decision 2302: the scene chunks' meshes and shadows, their places
        // on a texture apart (`bindVertices`); decision 2530: 20 bytes.
        let compactVertexDescriptor = MTLVertexDescriptor()
        compactVertexDescriptor.attributes[0].format = .float3
        compactVertexDescriptor.attributes[0].offset = 0
        compactVertexDescriptor.attributes[0].bufferIndex = 0
        compactVertexDescriptor.attributes[1].format = .uchar4Normalized
        compactVertexDescriptor.attributes[1].offset = 12
        compactVertexDescriptor.attributes[1].bufferIndex = 0
        compactVertexDescriptor.attributes[2].format = .uint
        compactVertexDescriptor.attributes[2].offset = 16
        compactVertexDescriptor.attributes[2].bufferIndex = 0
        compactVertexDescriptor.layouts[0].stride = MemoryLayout<Map3DCompactVertex>.stride

        let backfaceTint = isBackfaceTintEnabled()
        let archiveURL = backfaceTint ? nil : shaderArchiveURL(deviceName: device.name)
        var loadedArchive = false
        var archiveHitFailed = false
        var archive: MTLBinaryArchive?
        #if !targetEnvironment(simulator)
        if let archiveURL {
            let archiveDesc = MTLBinaryArchiveDescriptor()
            if FileManager.default.fileExists(atPath: archiveURL.path) {
                archiveDesc.url = archiveURL
                if let existing = try? device.makeBinaryArchive(descriptor: archiveDesc) {
                    archive = existing
                    loadedArchive = true
                }
            }
            if archive == nil {
                archiveDesc.url = nil
                archive = try? device.makeBinaryArchive(descriptor: archiveDesc)
            }
        }
        #endif
        var archiveDescriptors: [MTLRenderPipelineDescriptor] = []

        func buildPipeline(_ desc: MTLRenderPipelineDescriptor) -> MTLRenderPipelineState? {
            let archiveCopy = desc.copy() as? MTLRenderPipelineDescriptor
            if let archive {
                desc.binaryArchives = [archive]
                if let state = try? device.makeRenderPipelineState(descriptor: desc) {
                    if let archiveCopy { archiveDescriptors.append(archiveCopy) }
                    return state
                }
                desc.binaryArchives = nil
                archiveHitFailed = true
            }
            guard let state = try? device.makeRenderPipelineState(descriptor: desc) else { return nil }
            if let archiveCopy { archiveDescriptors.append(archiveCopy) }
            return state
        }

        func configureShadowAlphaBlend(_ attachment: MTLRenderPipelineColorAttachmentDescriptor) {
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .sourceAlpha
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .zero
            attachment.destinationAlphaBlendFactor = .one
        }

        func makeSpecializedPipeline(
            vertex: MTLFunction,
            fragmentName: String,
            constants rawConstants: Map3DShaderConstants,
            vertexLayout: MTLVertexDescriptor?,
            alphaToCoverage: Bool = false
        ) -> MTLRenderPipelineState? {
            var constants = rawConstants
            constants.enableBackfaceTint = backfaceTint
            guard let fragment = try? library.makeFunction(name: fragmentName, constantValues: constants.makeValues()) else {
                return nil
            }
            let specDesc = MTLRenderPipelineDescriptor()
            specDesc.vertexFunction = vertex
            specDesc.fragmentFunction = fragment
            specDesc.vertexDescriptor = vertexLayout
            specDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            specDesc.depthAttachmentPixelFormat = .depth32Float
            specDesc.rasterSampleCount = samples
            specDesc.isAlphaToCoverageEnabled = alphaToCoverage
            return buildPipeline(specDesc)
        }

        func makeShadowPipeline(
            vertex: MTLFunction,
            vertexLayout: MTLVertexDescriptor,
            enableHeightGuard: Bool
        ) -> MTLRenderPipelineState? {
            let constants = Map3DShaderConstants(enableShadowHeightGuard: enableHeightGuard)
            guard let fragment = try? library.makeFunction(name: "map3dShadowFragment", constantValues: constants.makeValues()) else {
                return nil
            }
            let shadowDesc = MTLRenderPipelineDescriptor()
            shadowDesc.vertexFunction = vertex
            shadowDesc.fragmentFunction = fragment
            shadowDesc.vertexDescriptor = vertexLayout
            shadowDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
            configureShadowAlphaBlend(shadowDesc.colorAttachments[0])
            shadowDesc.depthAttachmentPixelFormat = .depth32Float
            shadowDesc.rasterSampleCount = samples
            return buildPipeline(shadowDesc)
        }

        // Specialized opaque/instanced matrix (strictly <= 10 PSOs).
        guard let chunkFull = makeSpecializedPipeline(
            vertex: compactVertexFunction, fragmentName: "map3dOpaqueFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: false, enableReflections: true,
                                            enableDetailTex: true, enableSurfaceArray: true, enableAlphaDiscard: false),
            vertexLayout: compactVertexDescriptor
        ),
              let chunkFull1Tap = makeSpecializedPipeline(
                  vertex: compactVertexFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                                  enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false),
                  vertexLayout: compactVertexDescriptor
              ),
              let chunkNoShadow = makeSpecializedPipeline(
                  vertex: compactVertexFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: false, shadowSingleTap: false, enableReflections: true,
                                                  enableDetailTex: true, enableSurfaceArray: true, enableAlphaDiscard: false),
                  vertexLayout: compactVertexDescriptor
              ),
              let chunkNoShadowLite = makeSpecializedPipeline(
                  vertex: compactVertexFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: false, shadowSingleTap: false, enableReflections: false,
                                                  enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false),
                  vertexLayout: compactVertexDescriptor
              ),
              let farBoxShadow = makeSpecializedPipeline(
                  vertex: boxVertex, fragmentName: "map3dFarFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                                  enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false),
                  vertexLayout: nil
              ),
              let farBoxNoShadow = makeSpecializedPipeline(
                  vertex: boxVertex, fragmentName: "map3dFarFragment",
                  constants: Map3DShaderConstants(enableSunShadow: false, shadowSingleTap: false, enableReflections: false,
                                                  enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false),
                  vertexLayout: nil
              ),
              let trainHero = makeSpecializedPipeline(
                  vertex: instancedFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: false, enableReflections: true,
                                                  enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false),
                  vertexLayout: packedVertexDescriptor
              ),
              let trainHeroNoShadow = makeSpecializedPipeline(
                  vertex: instancedFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: false, shadowSingleTap: false, enableReflections: true,
                                                  enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false),
                  vertexLayout: packedVertexDescriptor
              ),
              let propOpaque = makeSpecializedPipeline(
                  vertex: instancedFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: false,
                                                  enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false),
                  vertexLayout: packedVertexDescriptor
              ),
              let streetLifeLite = makeSpecializedPipeline(
                  vertex: instancedFunction, fragmentName: "map3dOpaqueFragment",
                  constants: Map3DShaderConstants(enableSunShadow: false, shadowSingleTap: false, enableReflections: false,
                                                  enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false),
                  vertexLayout: packedVertexDescriptor
              )
        else { return nil }
        let specialized = SpecializedPipelines(
            chunkFull: chunkFull,
            chunkFull1Tap: chunkFull1Tap,
            chunkNoShadow: chunkNoShadow,
            chunkNoShadowLite: chunkNoShadowLite,
            farBoxShadow: farBoxShadow,
            farBoxNoShadow: farBoxNoShadow,
            trainHero: trainHero,
            trainHeroNoShadow: trainHeroNoShadow,
            propOpaque: propOpaque,
            streetLifeLite: streetLifeLite
        )

        let depthDescriptor = MTLDepthStencilDescriptor()
        // Decision 342: the depth runs from 1 near to 0 far
        // (``Map3DCamera/projection``), so the nearer is the greater.
        depthDescriptor.depthCompareFunction = .greater
        depthDescriptor.isDepthWriteEnabled = true
        guard let instancedPipeline = makeSpecializedPipeline(
            vertex: instancedFunction, fragmentName: "map3dAlphaFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: false, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: true),
            vertexLayout: packedVertexDescriptor
        ),
              let depthState = device.makeDepthStencilState(descriptor: depthDescriptor),
              let surfaceAtlas = makeSurfaces(device: device, queue: queue),
              let seeThroughPipeline = makeSpecializedPipeline(
                  vertex: compactVertexFunction, fragmentName: "map3dSeeThroughFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: false, enableReflections: true,
                                                  enableDetailTex: true, enableSurfaceArray: true, enableAlphaDiscard: false,
                                                  enableSeeThrough: true),
                  vertexLayout: compactVertexDescriptor, alphaToCoverage: true
              ),
              let boxSeeThroughPipeline = makeSpecializedPipeline(
                  vertex: boxVertex, fragmentName: "map3dFarSeeThroughFragment",
                  constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                                  enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false,
                                                  enableSeeThrough: true),
                  vertexLayout: nil, alphaToCoverage: true
              ),
              let boxIndices = Map3DBoxInstance.indices.withUnsafeBytes({ bytes in
                  bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
              })
        else { return nil }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.rasterSampleCount = samples
        // Decision 347: the sky, one triangle at the far plane, where the
        // depth is still the cleared 0 (nothing drawn there).
        descriptor.vertexFunction = skyVertex
        descriptor.fragmentFunction = skyFragment
        descriptor.vertexDescriptor = nil
        let skyDepthDescriptor = MTLDepthStencilDescriptor()
        skyDepthDescriptor.depthCompareFunction = .greaterEqual
        skyDepthDescriptor.isDepthWriteEnabled = false
        guard let skyPipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
              let skyDepthState = device.makeDepthStencilState(descriptor: skyDepthDescriptor)
        else { return nil }
        // Decision 232 + Decision 1212: split chunk shadows (packed vertices,
        // no height guard) from dynamic train/aircraft shadows (unpacked vertices,
        // elevated height guard active when sun shadows are drawn).
        configureShadowAlphaBlend(descriptor.colorAttachments[0])
        let shadowDepthDescriptor = MTLDepthStencilDescriptor()
        shadowDepthDescriptor.depthCompareFunction = .greaterEqual
        shadowDepthDescriptor.isDepthWriteEnabled = false
        guard let chunkShadowPipeline = makeShadowPipeline(
                  vertex: compactShadowVertex,
                  vertexLayout: compactVertexDescriptor,
                  enableHeightGuard: false
              ),
              let dynamicShadowPipeline = makeShadowPipeline(
                  vertex: shadowVertex,
                  vertexLayout: vertexDescriptor,
                  enableHeightGuard: true
              ),
              let shadowDepthState = device.makeDepthStencilState(descriptor: shadowDepthDescriptor)
        else { return nil }
        let paintLUT = Map3DPaintLUT.standard
        let lutSwaps = paintLUT.swaps.isEmpty ? [Map3DPaintSwap.identity] : paintLUT.swaps
        guard let paintLUTBuffer = lutSwaps.withUnsafeBytes({ bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }) else { return nil }
        let view = Map3DMetalView(device: device, queue: queue, specialized: specialized,
                                  instancedPipeline: instancedPipeline, seeThroughPipeline: seeThroughPipeline,
                                  boxSeeThroughPipeline: boxSeeThroughPipeline, boxIndices: boxIndices,
                                  chunkShadowPipeline: chunkShadowPipeline, dynamicShadowPipeline: dynamicShadowPipeline,
                                  shadowDepthState: shadowDepthState, depthState: depthState, skyPipeline: skyPipeline,
                                  skyDepthState: skyDepthState, surfaces: surfaceAtlas.texture,
                                  paintLUT: paintLUT, paintLUTBuffer: paintLUTBuffer, samples: samples)
        view.needsSurfaceMipmaps = !surfaceAtlas.mipmapsGenerated
        guard let glassDrawing = Map3DGlassPipeline.make(device: device, library: library, vertexDescriptor: vertexDescriptor, samples: samples) else { return nil }
        view.glassDrawing = glassDrawing
        // Track 4b: dedicated Bayer 4×4 dissolve pipelines for newly streamed chunks.
        view.revealPipeline = makeSpecializedPipeline(
            vertex: compactVertexFunction, fragmentName: "map3dRevealFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false,
                                            enableRevealDither: true),
            vertexLayout: compactVertexDescriptor
        )
        view.boxRevealPipeline = makeSpecializedPipeline(
            vertex: boxVertex, fragmentName: "map3dFarRevealFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false,
                                            enableRevealDither: true),
            vertexLayout: nil
        )
        // Decision 1989: the chunks' own fragment stages for the landmarks
        // drawn as instances (plain colours: no surface's texture).
        view.landmarkOneTapPipeline = makeSpecializedPipeline(
            vertex: instancedFunction, fragmentName: "map3dOpaqueFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false),
            vertexLayout: packedVertexDescriptor
        )
        view.landmarkSeeThroughPipeline = makeSpecializedPipeline(
            vertex: instancedFunction, fragmentName: "map3dSeeThroughFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: false, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false,
                                            enableSeeThrough: true),
            vertexLayout: packedVertexDescriptor, alphaToCoverage: true
        )
        view.landmarkRevealPipeline = makeSpecializedPipeline(
            vertex: instancedFunction, fragmentName: "map3dRevealFragment",
            constants: Map3DShaderConstants(enableSunShadow: true, shadowSingleTap: true, enableReflections: true,
                                            enableDetailTex: false, enableSurfaceArray: false, enableAlphaDiscard: false,
                                            enableRevealDither: true),
            vertexLayout: packedVertexDescriptor
        )
        #if !targetEnvironment(simulator)
        if let archiveURL, !archiveDescriptors.isEmpty, !loadedArchive || archiveHitFailed {
            var targetArchive = archive
            if archiveHitFailed {
                let freshDesc = MTLBinaryArchiveDescriptor()
                targetArchive = try? device.makeBinaryArchive(descriptor: freshDesc)
            }
            if let targetArchive {
                let archiveBox = Map3DShaderArchiveBox(archive: targetArchive, descriptors: archiveDescriptors, destinationURL: archiveURL)
                Map3DShaderArchiveBox.queue.async {
                    archiveBox.serialize()
                }
            }
        }
        #endif
        // Decision 352: the signs, four corners an instance, solid, tested
        // and written into the depth as the city is.
        if let signVertex = library.makeFunction(name: "map3dSignVertex"), let signFragment = library.makeFunction(name: "map3dSignFragment") {
            let signs = MTLRenderPipelineDescriptor()
            signs.vertexFunction = signVertex
            signs.fragmentFunction = signFragment
            signs.colorAttachments[0].pixelFormat = .bgra8Unorm
            signs.depthAttachmentPixelFormat = .depth32Float
            signs.rasterSampleCount = samples
            // Decision 2388: their atlas with the scene (``useSigns(of:)``).
            view.signPipeline = try? device.makeRenderPipelineState(descriptor: signs)
        }
        // Decision 617: the glows, added.
        if let glowVertex = library.makeFunction(name: "map3dGlowVertex"), let glowFragment = library.makeFunction(name: "map3dGlowFragment") {
            let glows = MTLRenderPipelineDescriptor()
            glows.vertexFunction = glowVertex
            glows.fragmentFunction = glowFragment
            glows.colorAttachments[0].pixelFormat = .bgra8Unorm
            glows.colorAttachments[0].isBlendingEnabled = true
            glows.colorAttachments[0].rgbBlendOperation = .add
            glows.colorAttachments[0].alphaBlendOperation = .add
            glows.colorAttachments[0].sourceRGBBlendFactor = .one
            glows.colorAttachments[0].destinationRGBBlendFactor = .one
            glows.colorAttachments[0].sourceAlphaBlendFactor = .zero
            glows.colorAttachments[0].destinationAlphaBlendFactor = .one
            glows.depthAttachmentPixelFormat = .depth32Float
            glows.rasterSampleCount = samples
            let depth = MTLDepthStencilDescriptor()
            depth.depthCompareFunction = .greater
            depth.isDepthWriteEnabled = false
            if let spots = try? device.makeRenderPipelineState(descriptor: glows), let state = device.makeDepthStencilState(descriptor: depth) {
                var signs: MTLRenderPipelineState?
                if let signVertex = library.makeFunction(name: "map3dSignGlowVertex"),
                   let signFragment = library.makeFunction(name: "map3dSignGlowFragment") {
                    glows.vertexFunction = signVertex
                    glows.fragmentFunction = signFragment
                    signs = try? device.makeRenderPipelineState(descriptor: glows)
                }
                view.glowDrawing = (spots, signs, state)
            }
        }
        // Decision 672: seeing underground, blended as the shadows are.
        if let xrayVertex = library.makeFunction(name: "map3dXRayVertex"), let xrayFragment = library.makeFunction(name: "map3dXRayFragment") {
            descriptor.vertexFunction = xrayVertex
            descriptor.fragmentFunction = xrayFragment
            descriptor.vertexDescriptor = vertexDescriptor
            let depth = MTLDepthStencilDescriptor()
            depth.depthCompareFunction = .always
            depth.isDepthWriteEnabled = false
            if let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor), let state = device.makeDepthStencilState(descriptor: depth) {
                view.xrayDrawing = (pipeline, state)
            }
        }
        // Decision 357: the city's depth from the sun, no colour.
        if let compactSunVertex = library.makeFunction(name: "map3dCompactSunDepthVertex"),
           let sunInstanced = library.makeFunction(name: "map3dSunDepthInstancedVertex"),
           let sunBoxes = library.makeFunction(name: "map3dSunDepthBoxVertex") {
            let sun = MTLRenderPipelineDescriptor()
            sun.vertexFunction = compactSunVertex
            sun.vertexDescriptor = compactVertexDescriptor
            sun.depthAttachmentPixelFormat = .depth16Unorm
            let sunDepth = MTLDepthStencilDescriptor()
            sunDepth.depthCompareFunction = .less
            sunDepth.isDepthWriteEnabled = true
            if let chunks = try? device.makeRenderPipelineState(descriptor: sun),
               let depth = device.makeDepthStencilState(descriptor: sunDepth) {
                sun.vertexFunction = sunInstanced
                sun.vertexDescriptor = packedVertexDescriptor
                let instanced = try? device.makeRenderPipelineState(descriptor: sun)
                sun.vertexFunction = sunBoxes
                sun.vertexDescriptor = nil
                if let instanced, let boxes = try? device.makeRenderPipelineState(descriptor: sun) { view.sunDrawing = (chunks, instanced, boxes, depth) }
            }
        }
        // PERF_3D_RAIN (2026-10-30): decision 320's rain streaks and the
        // storm's lightning, blended over everything as the ground shadows
        // are, not writing the depth. Decision 1285: tested against it, each
        // streak at a place of its own a few metres from the eye, so none
        // shows over a wall nearer than it (the lightning is nearest of all).
        if let rainVertex = library.makeFunction(name: "map3dRainVertex"), let rainFragment = library.makeFunction(name: "map3dRainFragment") {
            descriptor.vertexFunction = rainVertex
            descriptor.fragmentFunction = rainFragment
            descriptor.vertexDescriptor = nil
            let rainDepth = MTLDepthStencilDescriptor()
            rainDepth.depthCompareFunction = .greaterEqual
            rainDepth.isDepthWriteEnabled = false
            if let rainPipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
               let depth = device.makeDepthStencilState(descriptor: rainDepth) {
                view.rainPipeline = (rainPipeline, depth)
            }
        }
        // Decision 1971: the air past the picture's edges, blended over
        // whatever is there; and the marker posts, drawn as the track is.
        if let airFragment = library.makeFunction(name: "map3dAirFragment") {
            descriptor.vertexFunction = skyVertex
            descriptor.fragmentFunction = airFragment
            descriptor.vertexDescriptor = nil
            let airDepth = MTLDepthStencilDescriptor()
            airDepth.depthCompareFunction = .always
            airDepth.isDepthWriteEnabled = false
            if let airPipeline = try? device.makeRenderPipelineState(descriptor: descriptor), let depth = device.makeDepthStencilState(descriptor: airDepth) {
                view.airDrawing = (airPipeline, depth)
            }
        }
        if let postVertex = library.makeFunction(name: "map3dFlowPostVertex") {
            func posts(shadowed: Bool) -> MTLRenderPipelineState? {
                makeSpecializedPipeline(
                    vertex: postVertex, fragmentName: "map3dOpaqueFragment",
                    constants: Map3DShaderConstants(enableSunShadow: shadowed, shadowSingleTap: true, enableReflections: false,
                                                    enableDetailTex: false, enableSurfaceArray: true, enableAlphaDiscard: false),
                    vertexLayout: nil
                )
            }
            if let shadowed = posts(shadowed: true), let plain = posts(shadowed: false) { view.flowPostDrawing = (shadowed, plain) }
        }
        view.cabDrawing = Map3DCabDrawing.make(device: device, library: library, vertexDescriptor: vertexDescriptor,
                                               opaqueDepth: depthState, samples: samples)
        // Decision 1189: cross-platform steam locomotive exhaust puffs
        // (straight alpha blending, reversed-Z depth test, no depth write).
        if let steamVertex = library.makeFunction(name: "map3dSteamPuffVertex"),
           let steamFragment = library.makeFunction(name: "map3dSteamPuffFragment") {
            let steam = MTLRenderPipelineDescriptor()
            steam.vertexFunction = steamVertex
            steam.fragmentFunction = steamFragment
            steam.colorAttachments[0].pixelFormat = .bgra8Unorm
            steam.colorAttachments[0].isBlendingEnabled = true
            steam.colorAttachments[0].rgbBlendOperation = .add
            steam.colorAttachments[0].alphaBlendOperation = .add
            steam.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            steam.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            steam.colorAttachments[0].sourceAlphaBlendFactor = .one
            steam.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            steam.depthAttachmentPixelFormat = .depth32Float
            steam.rasterSampleCount = samples
            let steamDepth = MTLDepthStencilDescriptor()
            steamDepth.depthCompareFunction = .greater
            steamDepth.isDepthWriteEnabled = false
            if let steamPipeline = try? device.makeRenderPipelineState(descriptor: steam),
               let depth = device.makeDepthStencilState(descriptor: steamDepth) {
                view.steamPuffDrawing = (steamPipeline, depth)
            }
        }
        // Decision 2013: the New Year's fireworks, laid over the picture.
        if let starVertex = library.makeFunction(name: "map3dFireworkVertex"), let starFragment = library.makeFunction(name: "map3dFireworkFragment") {
            let stars = MTLRenderPipelineDescriptor()
            stars.vertexFunction = starVertex
            stars.fragmentFunction = starFragment
            stars.colorAttachments[0].pixelFormat = .bgra8Unorm
            stars.colorAttachments[0].isBlendingEnabled = true
            stars.colorAttachments[0].rgbBlendOperation = .add
            stars.colorAttachments[0].alphaBlendOperation = .add
            stars.colorAttachments[0].sourceRGBBlendFactor = .one
            stars.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            stars.colorAttachments[0].sourceAlphaBlendFactor = .zero
            stars.colorAttachments[0].destinationAlphaBlendFactor = .one
            stars.depthAttachmentPixelFormat = .depth32Float
            stars.rasterSampleCount = samples
            let starDepth = MTLDepthStencilDescriptor()
            starDepth.depthCompareFunction = .greater
            starDepth.isDepthWriteEnabled = false
            if let starPipeline = try? device.makeRenderPipelineState(descriptor: stars), let depth = device.makeDepthStencilState(descriptor: starDepth) {
                view.fireworkDrawing = (starPipeline, depth)
            }
        }
        // Decision 2375: the trains' destination signs, their colour already
        // times how much of them shows.
        if let boardVertex = library.makeFunction(name: "map3dTrainBoardVertex"),
           let boardFragment = library.makeFunction(name: "map3dTrainBoardFragment") {
            let boards = MTLRenderPipelineDescriptor()
            boards.vertexFunction = boardVertex
            boards.fragmentFunction = boardFragment
            boards.colorAttachments[0].pixelFormat = .bgra8Unorm
            boards.colorAttachments[0].isBlendingEnabled = true
            boards.colorAttachments[0].rgbBlendOperation = .add
            boards.colorAttachments[0].alphaBlendOperation = .add
            boards.colorAttachments[0].sourceRGBBlendFactor = .one
            boards.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            boards.colorAttachments[0].sourceAlphaBlendFactor = .zero
            boards.colorAttachments[0].destinationAlphaBlendFactor = .one
            boards.depthAttachmentPixelFormat = .depth32Float
            boards.rasterSampleCount = samples
            view.trainBoardPipeline = try? device.makeRenderPipelineState(descriptor: boards)
        }
        return view
    }

    private init(
        device: MTLDevice, queue: MTLCommandQueue, specialized: SpecializedPipelines,
        instancedPipeline: MTLRenderPipelineState, seeThroughPipeline: MTLRenderPipelineState,
        boxSeeThroughPipeline: MTLRenderPipelineState, boxIndices: MTLBuffer,
        chunkShadowPipeline: MTLRenderPipelineState, dynamicShadowPipeline: MTLRenderPipelineState,
        shadowDepthState: MTLDepthStencilState, depthState: MTLDepthStencilState, skyPipeline: MTLRenderPipelineState,
        skyDepthState: MTLDepthStencilState, surfaces: MTLTexture,
        paintLUT: Map3DPaintLUT, paintLUTBuffer: MTLBuffer, samples: Int
    ) {
        self.queue = queue
        self.specialized = specialized
        self.instancedPipeline = instancedPipeline
        self.seeThroughPipeline = seeThroughPipeline
        self.boxSeeThroughPipeline = boxSeeThroughPipeline
        self.boxIndices = boxIndices
        self.chunkShadowPipeline = chunkShadowPipeline
        self.dynamicShadowPipeline = dynamicShadowPipeline
        self.shadowDepthState = shadowDepthState
        self.depthState = depthState
        self.skyPipeline = skyPipeline
        self.skyDepthState = skyDepthState
        self.surfaces = surfaces
        self.paintLUT = paintLUT
        self.paintLUTBuffer = paintLUTBuffer
        super.init(frame: .zero, device: device)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .depth32Float
        // Decision 1690: the frame's depth lives only in the GPU's tile
        // memory. It is tested within the frame's one pass and never kept
        // (MTKView stores it as don't-care), read back or loaded by a
        // later pass, so on a device it takes no memory of its own: the
        // full-screen depth (with its samples) was some 125–250 MB. The
        // Simulator keeps the default storage.
        #if !targetEnvironment(simulator)
        depthStencilStorageMode = .memoryless
        #endif
        sampleCount = samples
        // Decision 342: reversed depth, 0 the farthest.
        clearDepth = 0
        preferredFramesPerSecond = 60
        deviceTier = Self.tier(of: device)
        keepsFinestShadows = Map3DSunShadow.keepsFinest(gpuName: device.name)
        // Decision 417: memory running short steps down on any look.
        NotificationCenter.default.addObserver(self, selector: #selector(memoryRunsShort), name: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil)
        // Decision 1893 & 2598: stop GPU commits as soon as the app resigns
        // active, and drain in-flight GPU work before entering background.
        isAppAway = UIApplication.shared.applicationState == .background
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appLeft), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appReturned), name: UIApplication.willEnterForegroundNotification, object: nil)
        noSunMap = makeSunMap(device: device, side: 1)
        registerForTraitChanges([UITraitDisplayScale.self]) { [weak self] (_: Map3DMetalView, _) in
            self?.updateScaleAndViewport()
            self?.setNeedsLayout()
        }
        ride = Map3DRideAdaptiveQuality(base: .base(device: deviceTier, isPad: UIDevice.current.userInterfaceIdiom == .pad), quality: quality,
                                        stored: UserDefaults.standard.string(forKey: Map3DRideAdaptiveQuality.key),
                                        system: UIDevice.current.systemVersion)
        startClimbing()
        applyQuality()
    }

    /// Decision 2001: keeps the ride's tier on the device (not in the save).
    private func rememberRide() {
        UserDefaults.standard.set(ride.stored(system: UIDevice.current.systemVersion), forKey: Map3DRideAdaptiveQuality.key)
    }

    /// Decision 2001: what the camera follows is on its way, stands at a
    /// station, or nothing is followed (``Map3DFollow/rideMotion(_:in:)``).
    /// Called at every game tick; only a change does anything.
    func setRideMotion(_ motion: Map3DRideAdaptiveQuality.Motion) {
        let kept = ride.kept
        guard ride.move(motion, at: Date().timeIntervalSince1970) else { return }
        if ride.kept != kept { rememberRide() }
        applyQuality()
    }

    /// Decision 417: the device keeps the rung it climbed to, for the 3D
    /// look and the system it climbed on (not in the save). Decision 1451:
    /// `.v2` drops the rung 0.7.0 (172) kept after stepping down while the
    /// scene was still loading, so those devices climb again.
    nonisolated static let rungKey = "map3DLoadRung.v2"

    /// Decision 417: starts on the rung the 3D look and this device start
    /// on (``Map3DLoadGovernor/start(for:device:remembered:memory:)``,
    /// decision 460: lower with little memory).
    private func startClimbing() {
        let system = UIDevice.current.systemVersion
        let remembered = Map3DLoadGovernor.remembered(UserDefaults.standard.string(forKey: Self.rungKey), quality: quality, system: system)
        let top = quality.tier(device: deviceTier).map(Map3DLoadLevel.top(of:)) ?? 0
        load = Map3DLoadGovernor(top: top, start: Map3DLoadGovernor.start(for: quality, device: deviceTier, remembered: remembered,
                                                                          memory: FrameTimeRecorder.memoryTier))
        rememberRung()
    }

    private func rememberRung() {
        UserDefaults.standard.set(Map3DLoadGovernor.remembering(load.rung, quality: quality, system: UIDevice.current.systemVersion),
                                  forKey: Self.rungKey)
    }

    /// Decision 357: a depth texture `side` texels square for the sun's
    /// shadow map, cleared to the farthest (nothing in the sun's way).
    private func makeSunMap(device: MTLDevice, side: Int) -> MTLTexture? {
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth16Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = texture
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1
        if let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) {
            encoder.endEncoding()
            commitTracked(commands)
        }
        return texture
    }

    /// Decision 357: the region the sun's shadow map holds this frame, and
    /// the region to draw it for first when it is out of date (the sun
    /// turned, the target moved on, the camera pulled out a step, the
    /// scene changed), not sooner than the plan's interval after the last
    /// drawing unless the square itself changed. None at night, on
    /// Saving, or out past ``Map3DSunShadow/farthestCamera``.
    /// Decision 1285: while the rain or the snow falls and until the
    /// ground has dried, the map is drawn from straight above instead, by
    /// night too, and is the rain's shelter (``Map3DShelter``).
    private func wantedSunRegion(at now: CFTimeInterval) -> (drawn: Map3DSunShadow.Region?, redraw: Map3DSunShadow.Region?) {
        let down = surfaceWeather.shelter.looksDown
        guard sunDrawing != nil, let plan = sunPlan, down || Map3DSunShadow.strength(shown) > 0, let device,
              let wanted = Map3DSunShadow.region(camera: camera, sun: down ? Map3DShelter.overhead : shown.sunDirection, size: plan.size)
        else { return (nil, nil) }
        if let drawn = sunDrawn {
            if !sunSceneChanged, !drawn.isStale(for: wanted), Map3DShelter.looksDown(drawn) == down { return (drawn, nil) }
            // Decision 1893: nor while the sun, high up, has turned less than two degrees.
            if !sunSceneChanged, Map3DThermalPacer.keepsSunMap(drawn, for: wanted) { return (drawn, nil) }
            // Decision 1400: at once when the map changes hands or the shelter's square jumps.
            let redrawInterval = Map3DShelter.redrawsAtOnce(drawn: drawn, wanted: wanted)
                ? 0 : Map3DShelter.redrawInterval(planInterval: plan.interval, looksDown: down, sunStrength: Map3DSunShadow.strength(shown))
            if drawn.size == wanted.size, drawn.extent == wanted.extent, now - sunDrawnAt < redrawInterval { return (drawn, nil) }
        }
        if sunMap?.width != plan.size {
            sunMap = makeSunMap(device: device, side: plan.size)
            sunDrawn = nil
        }
        guard sunMap != nil else { return (nil, nil) }
        sunDrawn = wanted
        sunDrawnAt = now
        sunSceneChanged = false
        return (wanted, wanted)
    }

    /// Decision 1400: whether a chunk with a raised deck reaches into the
    /// square the shelter's map would hold now; `false` when no map can be
    /// drawn. Asked only after dark, and only `chunks`' flags first.
    private func raisedDeckInShelterView() -> Bool {
        guard sunDrawing != nil, let plan = sunPlan,
              let square = Map3DSunShadow.region(camera: camera, sun: Map3DShelter.overhead, size: plan.size) else { return false }
        return chunks.contains { $0.raisedDeck && Map3DRoadPresentation.reaches(square, minimum: $0.minimum, maximum: $0.maximum) }
    }

    /// Decision 357: draws the city's depth from the sun into its map for
    /// `region`: the chunks the sun sees there, in full where the camera
    /// draws them in full (and their street furniture), simplified afar.
    private func drawSunMap(_ region: Map3DSunShadow.Region, commands: MTLCommandBuffer, drawCalls: inout Int, triangles: inout Int) {
        guard let sunDrawing, let sunMap else { return }
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = sunMap
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            sunDrawn = nil
            return
        }
        encoder.setRenderPipelineState(sunDrawing.chunks)
        encoder.setDepthStencilState(sunDrawing.depth)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.none)
        encoder.setDepthBias(0, slopeScale: Map3DSunShadow.slopeScale, clamp: Map3DSunShadow.slopeClampDepth)
        let matrix = region.matrix
        matrix.columns.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            encoder.setVertexBytes(base, length: bytes.count, index: 1)
        }
        // Decision 2364: by their places in `chunks`, none copied.
        for at in chunks.indices where chunks[at].share != .nothing
            && Map3DCamera.sees(minimum: chunks[at].minimum, maximum: chunks[at].maximum, through: matrix) {
            scratch.sunSeen.append(at)
        }
        // Map3D phone performance, step 5 (2026-12-03): afar, the
        // simplified city's things under 16 m cast nothing
        // (Map3DSunShadow.farLevel), unless the plan is fine (the highest
        // device tier).
        let fine = sunPlan?.fine == true
        for at in scratch.sunSeen {
            let detailed = chunks[at].detailed, share = chunks[at].share
            // Decision 709: from afar, what is too small to see casts
            // nothing; decision 1244: at the chunk's own level.
            let level = chunks[at].farLevel
            let afar = Map3DFarDetail.drawn(chunks[at].farLevels[level], distance: camera.distance)
            let sunAfar = chunks[at].farLevels[Map3DSunShadow.farLevel(level, fine: fine)]
            let range = detailed ? 0..<chunks[at].indexCount : afar.baseRange
            // Decision 2348: and its simple ground from afar, as in the frame.
            let farGround = detailed ? 0 : afar.farGround
            for (first, count) in [(range.lowerBound, range.count), (chunks[at].farGroundStart, farGround)] where count > 0 {
                encoder.setVertexBuffer(chunks[at].vertices, offset: 0, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: chunks[at].indexType, indexBuffer: chunks[at].indices,
                                              indexBufferOffset: first * chunks[at].indexStride)
                drawCalls += 1
                triangles += count / 3
            }
            if detailed, let standIn = chunks[at].standIn {
                encoder.setVertexBuffer(standIn.vertices, offset: 0, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: standIn.indexCount, indexType: standIn.indexType, indexBuffer: standIn.indices,
                                              indexBufferOffset: 0)
                drawCalls += 1
                triangles += standIn.indexCount / 3
            }
            if !detailed, share < .ground, let far = chunks[at].far, sunAfar.far > 0 {
                encoder.setVertexBuffer(far.vertices, offset: 0, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: sunAfar.far, indexType: far.indexType, indexBuffer: far.indices, indexBufferOffset: 0)
                drawCalls += 1
                triangles += sunAfar.far / 3
            }
            if !detailed, share < .ground, let boxes = chunks[at].farBoxes, sunAfar.boxes > 0 {
                let source = scratch.sunBoxSources.count
                scratch.sunBoxSources.append(boxes.instances)
                scratch.sunBoxes.append(Map3DFarBoxBatch.Entry(source: source, count: sunAfar.boxes, triangles: sunAfar.boxTriangles))
            }
        }
        // Decision 455 + Decision 1212: merge the simplified city's boxes into
        // one ring buffer (1 DC) with outward CCW backface culling.
        let shadowBoxGroup = Map3DFarBoxBatch.shadowGroup(scratch.sunBoxes)
        if !shadowBoxGroup.isEmpty, let device,
           let shadowBoxBuffer = frameBuffers.buffer(.farBoxShadow, bytes: shadowBoxGroup.byteCount,
                                                     make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
            Self.copyFarBoxGroup(shadowBoxGroup, from: scratch.sunBoxSources, into: shadowBoxBuffer)
            encoder.setRenderPipelineState(sunDrawing.boxes)
            encoder.setCullMode(.back)
            encoder.setVertexBuffer(shadowBoxBuffer, offset: 0, index: 2)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: Map3DBoxInstance.indices.count, indexType: .uint16, indexBuffer: boxIndices,
                                          indexBufferOffset: 0, instanceCount: shadowBoxGroup.instanceCount)
            encoder.setCullMode(.none)
            drawCalls += 1
            triangles += shadowBoxGroup.triangleCount
        }
        if let models {
            let leftOut = Map3DProp.modelsLeftOut(quality, in: models.pack)
            let shelters = Map3DShelter.looksDown(region)
            for at in scratch.sunSeen where chunks[at].detailed {
                guard let props = chunks[at].props else { continue }
                let chunkDistance = Map3DStreaming.distance(of: Map3DStreaming.Key(column: chunks[at].column, row: chunks[at].row), to: camera.eye)
                let source = scratch.sunPropSources.count
                var used = false
                // Decision 445: the pedestrian signals, small and close up,
                // cast none. Map3D phone performance, step 5: nor the
                // small street furniture (Map3DSunShadow.propsCastingNone), but
                // on a fine plan. Decision 1212: apply propLOD distance culling
                // and -far LOD swaps, then merge into .propShadowBatch (1 DC/model).
                for run in props.shapes where run.model < models.buffers.count && !leftOut.contains(run.model) && (fine || !sunCastingNone.contains(run.model))
                    && walkModels?.places(run.model) != true {
                    // Decision 1285: a tree is no roof: under it the ground
                    // is as wet as beside it.
                    if shelters, Map3DFoliage.models[run.model] != nil { continue }
                    var drawnModel = run.model
                    if let propLOD {
                        guard let lod = propLOD.drawn(model: run.model, chunkDistance: chunkDistance, tier: ride.tier) else { continue }
                        drawnModel = lod
                    }
                    guard drawnModel < models.buffers.count, models.buffers[drawnModel] != nil else { continue }
                    scratch.sunPropRuns.append(Map3DPropBatch.Run(source: source, model: drawnModel, first: run.first, count: run.count))
                    used = true
                }
                if used { scratch.sunPropSources.append(props.instances) }
            }
            let shadowRuns = scratch.sunPropRuns
            if !shadowRuns.isEmpty, let device {
                let shadowBatch = Map3DPropBatch(shadowRuns)
                if shadowBatch.instanceCount > 0,
                   let shadowPropBuffer = frameBuffers.buffer(.propShadowBatch, bytes: shadowBatch.instanceCount * Self.instanceStride,
                                                              make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
                    Self.copyPropBatch(shadowBatch, from: scratch.sunPropSources, into: shadowPropBuffer)
                    encoder.setRenderPipelineState(sunDrawing.instanced)
                    for draw in shadowBatch.draws {
                        guard let vertices = models.buffers[draw.model] else { continue }
                        encoder.setCullMode(closedCCWModels.contains(draw.model) ? .back : .none)
                        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
                        encoder.setVertexBuffer(shadowPropBuffer, offset: draw.first * Self.instanceStride, index: 2)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: models.pack.models[draw.model].vertexCount,
                                               instanceCount: draw.count)
                        drawCalls += 1
                        triangles += models.pack.models[draw.model].triangleCount * draw.count
                    }
                    encoder.setCullMode(.none)
                }
            }
        }
        // Decision 1437: the kit layouts of the chunks close up cast their
        // models' shadows, as the street furniture's (.propShadowBatch), a
        // draw a prototype.
        for at in scratch.sunSeen where chunks[at].detailed && chunks[at].closeUp {
            guard let kits = chunks[at].cityKits else { continue }
            let source = scratch.sunKitSources.count
            var used = false
            for run in kits.runs where cityKitPrototype(run.prototype) != nil {
                scratch.sunKitRuns.append(Map3DPropBatch.Run(source: source, model: run.prototype, first: run.first, count: run.count))
                used = true
            }
            if used { scratch.sunKitSources.append(kits.instances) }
        }
        if !scratch.sunKitRuns.isEmpty, let device {
            let kitBatch = Map3DPropBatch(scratch.sunKitRuns)
            if kitBatch.instanceCount > 0,
               let kitShadowBuffer = frameBuffers.buffer(.cityKitShadowBatch, bytes: kitBatch.instanceCount * Self.instanceStride,
                                                         make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
                Self.copyPropBatch(kitBatch, from: scratch.sunKitSources, into: kitShadowBuffer)
                encoder.setRenderPipelineState(sunDrawing.instanced)
                for draw in kitBatch.draws {
                    guard let prototype = cityKitPrototypes[draw.model] else { continue }
                    encoder.setVertexBuffer(prototype.vertices, offset: 0, index: 0)
                    encoder.setVertexBuffer(kitShadowBuffer, offset: draw.first * Self.instanceStride, index: 2)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: prototype.indexCount, indexType: prototype.indexType,
                                                  indexBuffer: prototype.indices, indexBufferOffset: 0, instanceCount: draw.count)
                    drawCalls += 1
                    triangles += prototype.indexCount / 3 * draw.count
                }
            }
        }
        // Decision 1989: and the landmarks made of a shared mesh, in full
        // or from afar as their chunk's city; decision 2364: every chunk's
        // together, a draw a mesh.
        for at in scratch.sunSeen where chunks[at].detailed || chunks[at].share < .ground {
            gatherLandmarks(at: at, near: chunks[at].detailed, into: &scratch.sunLandmarks)
        }
        let landmarkBatch = Map3DLandmarkBatch(scratch.sunLandmarks.entries)
        if !landmarkBatch.draws.isEmpty, let buffer = landmarkBuffer(.landmarkShadowBatch, landmarkBatch, from: scratch.sunLandmarks.sources) {
            encoder.setRenderPipelineState(sunDrawing.instanced)
            for draw in landmarkBatch.draws {
                drawLandmarks(draw.prototype, near: draw.near, from: buffer, first: draw.first, count: draw.count,
                              encoder: encoder, drawCalls: &drawCalls, triangles: &triangles)
            }
        }
        encoder.endEncoding()
    }

    /// Decision 1989: landmark prototype `index`'s buffers, near and far
    /// (``Map3DLandmarkPrototypes/all``), made the first time it is asked
    /// for; `nil` for none, or with no device.
    private func landmarkPrototype(_ index: Int) -> (near: IndexedMesh, far: IndexedMesh)? {
        if let made = landmarkPrototypes[index] { return made }
        guard let device, Map3DLandmarkPrototypes.all.indices.contains(index),
              let near = Self.makeInstancedMesh(Map3DLandmarkPrototypes.all[index].near, device: device),
              let far = Self.makeInstancedMesh(Map3DLandmarkPrototypes.all[index].far, device: device) else { return nil }
        landmarkPrototypes[index] = (near, far)
        return (near, far)
    }

    /// Decision 2364: adds the landmarks made of a shared mesh of the chunk
    /// at `at` to the frame's `list`, `near` where it is drawn in full.
    private func gatherLandmarks(at: Int, near: Bool, seen: Bool = false, reveal: Float = 1,
                                 into list: inout FrameScratch.LandmarkList) {
        guard let landmarks = chunks[at].landmarks else { return }
        let source = list.sources.count
        list.sources.append(landmarks.instances)
        for run in landmarks.runs where landmarkPrototype(run.prototype) != nil {
            list.entries.append(Map3DLandmarkBatch.Entry(source: source, prototype: run.prototype, near: near,
                                                         first: run.first, count: run.count, seen: seen, reveal: reveal))
        }
    }

    /// `batch`'s instances copied from `sources` into this frame's buffer for
    /// `use`.
    private func landmarkBuffer(_ use: Map3DFrameBuffers<MTLBuffer>.Use, _ batch: Map3DLandmarkBatch, from sources: [MTLBuffer]) -> MTLBuffer? {
        guard let device, let buffer = frameBuffers.buffer(use, bytes: batch.batch.instanceCount * Self.instanceStride,
                                                           make: { device.makeBuffer(length: $0, options: .storageModeShared) }) else { return nil }
        Self.copyPropBatch(batch.batch, from: sources, into: buffer)
        return buffer
    }

    /// Decision 1989: draws `count` landmarks of one shared mesh from
    /// `first` of `instances`, under the instanced pipeline `encoder` holds
    /// (its instances at buffer 2).
    private func drawLandmarks(_ prototype: Int, near: Bool, from instances: MTLBuffer, first: Int, count: Int,
                               encoder: MTLRenderCommandEncoder, drawCalls: inout Int, triangles: inout Int) {
        guard let made = landmarkPrototypes[prototype] else { return }
        let mesh = near ? made.near : made.far
        encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
        encoder.setVertexBuffer(instances, offset: first * Self.instanceStride, index: 2)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: mesh.indexType,
                                      indexBuffer: mesh.indices, indexBufferOffset: 0, instanceCount: count)
        drawCalls += 1
        triangles += mesh.indexCount / 3 * count
    }

    /// Decision 1437: prototype `index`'s buffers (``Map3DCityKitPrototypes/all``),
    /// made the first time it is asked for; `nil` for none, or with no device.
    private func cityKitPrototype(_ index: Int) -> IndexedMesh? {
        if let made = cityKitPrototypes[index] { return made }
        guard let device, Map3DCityKitPrototypes.all.indices.contains(index),
              let made = Self.makeInstancedMesh(Map3DCityKitPrototypes.all[index].mesh, device: device) else { return nil }
        cityKitPrototypes[index] = made
        return made
    }

    /// Decision 1666: Wave B1 street vehicle prototype `index`'s vertex buffer
    /// (``Map3DStreetVehiclesWaveB1/prototypeModel(at:)``), made lazily on first draw.
    private func waveB1VehiclePrototype(_ index: Int) -> (vertices: MTLBuffer, vertexCount: Int)? {
        if let made = waveB1VehiclePrototypes[index] { return made }
        guard let device, let model = Map3DStreetVehiclesWaveB1.prototypeModel(at: index),
              let vertices = Self.makeBuffer(Map3DPackedVertex.pack(model.vertices), device: device) else { return nil }
        let made = (vertices, model.vertexCount)
        waveB1VehiclePrototypes[index] = made
        return made
    }

    /// The frames a second and the pixels a point that ``quality``, Low
    /// Power Mode, the phone's heat and the GPU's budget ask for.
    /// Decision 417: two steps down when the system warns of memory.
    @objc private func memoryRunsShort() {
        relieveMemory()
        // Decision 2598: drop cached colour/depth drawables under system memory
        // pressure; MetalKit recreates them lazily on the next active frame.
        releaseDrawables()
    }

    /// Decision 1678: what the view lets go of when memory runs short, the
    /// same whether the system warns (``memoryRunsShort()``) or the view's
    /// own watch does first (decision 460, ``record(cpu:wait:drawCalls:triangles:scene:rest:)``):
    /// the early warning used to step the look down and shed the chunks
    /// but keep the street fronts, the per-frame buffers and the batches.
    private func relieveMemory() {
        load.relieve()
        rememberRung()
        applyQuality()
        // Decision 610: the street fronts' buffers let go (all of them, by
        // applyQuality, when the step down stops drawing them). Decision
        // 610 續 (review L12-2): those drawn this frame are kept, since
        // the next frame would make them again at once.
        releaseFacades(keepingDrawn: true)
        // Decision 661 (review L13-4): and the per-frame buffers, grown to
        // the largest frame drawn; the next frames make them again at
        // what they need (a frame in flight keeps those it reads).
        frameBuffers.release()
        propBatchCache.release()
        propBatchSources = Array(repeating: [], count: Map3DFrameBuffers<MTLBuffer>.sets)
        cityKitBatchCache.release()
        cityKitBatchSources = Array(repeating: [], count: Map3DFrameBuffers<MTLBuffer>.sets)
        // Decision 2364: and the shared meshes, each made again the next time
        // one is drawn, the cabs but the one looked out of, and the room the
        // frame's lists had grown to.
        cityKitPrototypes = [:]
        landmarkPrototypes = [:]
        waveB1VehiclePrototypes = [:]
        cabDrawing?.release(keeping: following?.view == .cab ? followedCabVariant : nil)
        scratch = FrameScratch()
        drawFrame.letGo()
        // Decision 2365: and the mountains, with the heights read for them.
        mountains.letGo()
        letGoOfMountains()
        // Decision 2375: and the signs' picture, written anew when one shows.
        letGoOfTrainBoards()
        // Decision 711: and the chunks out of the camera's reach.
        Map3DSceneCache.shared.memoryRunsShort()
        onMemoryShort?()
    }

    private func letGoOfTrainBoards() {
        trainBoardDots = nil
        trainBoardDrawing = Map3DTrainBoardDrawing()
    }

    /// Decision 2375: the signs' picture with `uploads` written on it: the
    /// texts new to it, each its own place alone; `nil` where it cannot be
    /// made. A place given up is the one unseen longest, out of more than a
    /// frame's signs take, so no frame the GPU still draws reads it.
    private func trainBoardPicture(writing uploads: [Map3DTrainBoardDrawing.Upload]) -> MTLTexture? {
        if trainBoardDots == nil, let device {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Map3DTrainBoardSlots.width,
                                                                      height: Map3DTrainBoardSlots.height, mipmapped: false)
            descriptor.usage = .shaderRead
            trainBoardDots = device.makeTexture(descriptor: descriptor)
        }
        guard let trainBoardDots else {
            letGoOfTrainBoards()
            return nil
        }
        for upload in uploads {
            trainBoardDots.replace(region: MTLRegionMake2D(upload.x, upload.y, Map3DTrainBoardText.columns, Map3DTrainBoardText.rows), mipmapLevel: 0,
                                   withBytes: upload.bytes, bytesPerRow: Map3DTrainBoardText.columns)
        }
        return trainBoardDots
    }

    /// Decision 610: lets go of every chunk's street fronts' buffers, or
    /// with `keepingDrawn` of those not drawn last frame.
    private func releaseFacades(keepingDrawn: Bool = false) {
        for index in chunks.indices where chunks[index].facade != nil && !(keepingDrawn && chunks[index].frontsUp) {
            chunks[index].facade = nil
            chunks[index].frontsUp = false
        }
    }

    /// Decision 1062: whether High Quality steps down under load now, for
    /// Low Power Mode.
    private var loweredInLowPower = false
    /// Decision 1893: what the frame rate depends on (a sheet over the map,
    /// the game paused, a resting camera, the phone's heat), and the pacer
    /// that turns it into one.
    private var pacing = Map3DThermalPacer.Conditions()
    private var pacer = Map3DThermalPacer()
    private var framePacingPaused: Bool { pacing.isGamePaused }
    private var idleCameraTracker = Map3DIdleCameraTracker()
    /// What ``Map3DLoadGovernor`` judges the frames against (``Map3DThermalPacer/Pace/governorAim``).
    private var governorAim: Int?
    private var isCoveredWhole = false
    private var isAppAway = false
    /// When the last frame began, for the time between two, and the last
    /// GPU time known, in seconds.
    private var lastFrameBegan: CFTimeInterval?
    private var lastGPUTime = 0.0

    /// Playable 3D (Step 1): updates sheet-coverage and pause flags so the
    /// Metal view can throttle FPS cleanly without triggering the load governor.
    /// Decision 1893: called at every game tick, so only a change wakes the
    /// full rate. `hidden`: nothing of the map can be seen.
    func setFramePacing(coveredBySheet: Bool, hidden: Bool, isPaused: Bool, isDriving: Bool) {
        guard pacing.isCovered != coveredBySheet || isCoveredWhole != hidden || pacing.isGamePaused != isPaused
                || pacing.isDriving != isDriving else { return }
        let becameHidden = hidden && !isCoveredWhole
        pacing.isCovered = coveredBySheet
        isCoveredWhole = hidden
        pacing.isGamePaused = isPaused
        pacing.isDriving = isDriving
        idleCameraTracker.noteActivity(at: CACurrentMediaTime())
        pacing.isCameraStill = false
        updatePace()
        // Decision 2598: release the main 3D drawables when fully covered
        // (e.g. full-screen station cutaway) so two MTKViews do not stack
        // colour/depth memory simultaneously.
        if becameHidden && captures.isEmpty {
            releaseDrawables()
        }
    }

    /// Playable 3D (Step 1): wakes full FPS immediately on any camera gesture.
    func noteCameraInteraction() {
        let now = CACurrentMediaTime()
        pacer.noteTouch(at: now)
        idleCameraTracker.noteActivity(at: now)
        pacing.isCameraStill = false
        updatePace()
    }

    /// Decision 1893: once a frame, with the camera as it is drawn.
    private func updateIdleFramePacing(at time: Double) {
        pacing.isCameraStill = idleCameraTracker.isStill(camera: camera, at: time, idleDelay: Map3DThermalPacer.restSeconds)
        pacing.isFollowing = following != nil
        pacing.isFlying = flying != nil || flightAsked != nil
        updatePace()
    }

    /// Decision 2598: records the latest submitted command buffer on `queue`
    /// and clears it from Metal's completion thread without retaining `self`.
    private func commitTracked(_ commands: MTLCommandBuffer) {
        let tracker = lastSubmittedCommands
        let ref = CommandBufferRef(buffer: commands)
        let token = tracker.withLock { box -> UInt64 in
            box.id &+= 1
            box.command = ref
            return box.id
        }
        commands.addCompletedHandler { @Sendable _ in
            tracker.withLock { box in
                if box.id == token { box.command = nil }
            }
        }
        commands.commit()
    }

    /// Decision 2598: drains in-flight GPU work submitted to `queue` before
    /// the app finishes entering the background, preventing
    /// `gpus_ReturnNotPermittedKillClient`.
    private func drainSubmittedCommands() {
        let pending = lastSubmittedCommands.withLock { box -> CommandBufferRef? in
            let command = box.command
            box.command = nil
            return command
        }
        pending?.buffer.waitUntilCompleted()
    }

    /// Completes any setup GPU uploads deferred while inactive or backgrounded.
    private func restoreDeferredGPUWork() {
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return }
        if needsSurfaceMipmaps,
           let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: surfaces)
            blit.endEncoding()
            commitTracked(commands)
            needsSurfaceMipmaps = false
        }
        if noSunMap == nil, let device {
            noSunMap = makeSunMap(device: device, side: 1)
        }
        if pendingSignPicture != signPicture {
            applySignPicture(pendingSignPicture)
        }
    }

    @objc private func appWillResignActive() {
        isAppAway = true
        updatePace()
    }

    @objc private func appDidBecomeActive() {
        isAppAway = false
        updatePace()
        restoreDeferredGPUWork()
        if window != nil { warmUpPipelines() }
    }

    @objc private func appLeft() {
        isAppAway = true
        updatePace()
        drainSubmittedCommands()
        releaseDrawables()
    }

    @objc private func appReturned() {
        isAppAway = false
        updatePace()
        restoreDeferredGPUWork()
        if window != nil { warmUpPipelines() }
    }

    /// Decision 1893 & 2598: the frame rate the pacer asks for now, or none
    /// while the app is away (even if a capture is waiting) or while the map
    /// cannot be seen and nobody waits for a picture of it.
    private func updatePace() {
        pacing.isHidden = isAppAway || ((window == nil || isCoveredWhole) && captures.isEmpty)
        let pace = pacer.pace(pacing, at: CACurrentMediaTime())
        governorAim = pace.governorAim
        let ratesDiffer = !pace.isPaused && preferredFramesPerSecond != pace.framesPerSecond
        guard isPaused != pace.isPaused || ratesDiffer else { return }
        if ratesDiffer { preferredFramesPerSecond = pace.framesPerSecond }
        if isPaused != pace.isPaused { isPaused = pace.isPaused }
        lastFrameBegan = nil
        // A half second at two rates would read as frames that cannot keep up.
        startMeasuring(at: CACurrentMediaTime())
    }

    private func applyQuality() {
        let process = ProcessInfo.processInfo
        let heat = Map3DQuality.Heat(rawValue: process.thermalState.rawValue) ?? .critical
        let plan = quality.plan(lowPower: process.isLowPowerModeEnabled, heat: heat)
        // Decision 1062: High Quality stepped down for Low Power Mode is
        // back at its top as soon as the mode is off.
        let lowersInLowPower = quality == .high && plan.lowersWhenOver
        if loweredInLowPower, !lowersInLowPower, quality == .high { startClimbing() }
        loweredInLowPower = lowersInLowPower
        let powerSaver = SettingsCache.shared.bool(forKey: Map3DThermalPacer.powerSaverKey, default: false)
        let scaleChanged = pacing.heat != heat || pacing.powerSaver != powerSaver
        pacing.base = plan.framesPerSecond
        pacing.heat = heat
        pacing.powerSaver = powerSaver
        updatePace()
        load.deepest = Map3DLoadGovernor.deepest(lowersWhenOver: plan.lowersWhenOver)
        load.stepsDownForLoad = plan.lowersWhenOver
        // Decision 2311: High Quality keeps its pixels, as decision 417
        // has it. The Simulator's times say nothing of a phone's GPU.
        #if targetEnvironment(simulator)
        adaptiveScale.isOn = false
        #else
        adaptiveScale.isOn = plan.lowersWhenOver
        #endif
        load.highest = Map3DLoadGovernor.highest(heat: heat)
        let fewer = plan.fewerPixels || load.level.drawing.fewerPixels
        let facades = Map3DRealFacade.draws(quality: quality, lowPower: process.isLowPowerModeEnabled, heat: heat, tier: level?.tier)
        // Decision 2001: what changes the light of the whole picture waits,
        // while a train is followed, until it stands at a station.
        let lighting = ride.settle(Map3DRideAdaptiveQuality.Lighting(
            sun: Map3DSunShadow.plan(quality, lowPower: process.isLowPowerModeEnabled, heat: heat, overBudget: load.level.drawing.fewerPixels,
                                     finest: keepsFinestShadows),
            drawsGlows: Map3DGlow.draws(quality: quality, lowPower: process.isLowPowerModeEnabled, heat: heat, tier: level?.tier,
                                        overBudget: load.level.drawing.fewerPixels),
            trainMaterials: Map3DReflection.trainStrength(quality, lowPower: process.isLowPowerModeEnabled, heat: heat)
        ), heat: heat)
        sunPlan = lighting.sun
        drawsGlows = lighting.drawsGlows
        trainMaterials = lighting.trainMaterials
        microAnimBudget = Map3DMicroAnim.budget(quality: quality, lowPower: process.isLowPowerModeEnabled, heat: heat, tier: level?.tier,
                                                overBudget: load.level.drawing.fewerPixels,
                                                reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled)
        if facades != drawsFacades {
            drawsFacades = facades
            if !facades { releaseFacades() }
        }
        if fewer != drawsFewerPixels || scaleChanged || rideScale != ride.tier?.mostScale {
            drawsFewerPixels = fewer
            rideScale = ride.tier?.mostScale
            setNeedsLayout()
        }
    }

    /// The newest Apple GPU family `device` belongs to, as a number (9 for
    /// `.apple9`), 0 for none.
    /// Decision 417: `device`'s tier.
    nonisolated static func tier(of device: MTLDevice) -> Map3DDeviceTier? {
        #if DEBUG
        // Decision 596: the Simulator's GPU (Apple2, decision 580) has no
        // tier, so its streets draw nothing; a screenshot of the street's
        // traffic asks for one (`-screenshot-device-tier 0…2`).
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-screenshot-device-tier"), arguments.indices.contains(index + 1),
           let asked = Int(arguments[index + 1]).flatMap(Map3DDeviceTier.init(rawValue:)) {
            return asked
        }
        #endif
        return Map3DDeviceTier.forGPU(family: appleFamily(of: device), name: device.name)
    }

    /// The newest Apple GPU family of `device`, 0 for none known. Decision
    /// 2403: 10 (A19, M5) and 11 (M6), which Metal names for every iOS.
    nonisolated static func appleFamily(of device: MTLDevice) -> Int {
        let families: [(MTLGPUFamily, Int)] = [(.apple11, 11), (.apple10, 10), (.apple9, 9), (.apple8, 8), (.apple7, 7), (.apple6, 6), (.apple5, 5), (.apple4, 4)]
        return families.first { device.supportsFamily($0.0) }?.1 ?? 0
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Decision 231: `Map3DSurfaces.png` as one array of layers with their
    /// mipmaps. The file is RGB, since Xcode premultiplies a PNG's alpha
    /// when it copies it: each layer's colour on the left and its tint mask
    /// on the right, put together here. Without the file every layer is
    /// mid grey and tints fully, so every face shows its colour alone.
    private static func makeSurfaces(device: MTLDevice, queue: MTLCommandQueue) -> (texture: MTLTexture, mipmapsGenerated: Bool)? {
        let side = Map3DSurface.side, count = Map3DSurface.allCases.count
        var levels = 1
        while side >> levels > 0 { levels += 1 }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .rgba8Unorm
        descriptor.width = side
        descriptor.height = side
        descriptor.arrayLength = count
        descriptor.mipmapLevelCount = levels
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let layerBytes = side * side * 4
        let pixels = surfacePixels(side: side, count: count)
            ?? [UInt8]((0..<(side * side * count)).flatMap { _ in [UInt8(128), 128, 128, 255] })
        pixels.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            for layer in 0..<count {
                texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: layer,
                                withBytes: base + layer * layerBytes, bytesPerRow: side * 4, bytesPerImage: layerBytes)
            }
        }
        var mipmapsGenerated = false
        if UIApplication.shared.applicationState != .background,
           let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
            mipmapsGenerated = true
        }
        return (texture, mipmapsGenerated)
    }

    /// Decision 2388: draws `scene`'s signs from its own country's atlas.
    /// The one before goes first, so the two never stand in memory together
    /// (each some 22 MB); the same one stays.
    private func useSigns(of scene: Map3DScene) {
        let picture = scene.signSheet?.picture
        pendingSignPicture = picture
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return }
        applySignPicture(picture)
    }

    private func applySignPicture(_ picture: String?) {
        guard picture != signPicture, let signPipeline, let device else { return }
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return }
        signDrawing = nil
        signPicture = picture
        guard let picture, let atlas = makeSignAtlas(picture, device: device) else { return }
        signDrawing = (signPipeline, atlas)
    }

    /// Decision 352: the signs' atlas `picture` (``Map3DSignSheet/picture``)
    /// with its first few mipmaps (to 128 pixels, a word's strip still 4
    /// pixels high: smaller, the words beside it would bleed in), or `nil`
    /// without the file.
    private func makeSignAtlas(_ picture: String, device: MTLDevice) -> MTLTexture? {
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return nil }
        let side = Map3DSignAtlas.side
        guard let url = Bundle.main.url(forResource: picture, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == side, image.height == side,
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: side, height: side, mipmapped: true)
        descriptor.mipmapLevelCount = 5
        descriptor.usage = .shaderRead
        guard drawn, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: pixels, bytesPerRow: side * 4)
        if let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commitTracked(commands)
        }
        return texture
    }

    /// The layers of `Map3DSurfaces.png`, RGBA, one after another, or
    /// `nil` when the file is missing or not `count` layers of `side`.
    private static func surfacePixels(side: Int, count: Int) -> [UInt8]? {
        guard let url = Bundle.main.url(forResource: "Map3DSurfaces", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == 2 * side, image.height == side * count,
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let width = image.width, height = image.height
        var strip = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = strip.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // Each layer's colour, with its mask's red as the alpha.
        var layers = [UInt8](repeating: 0, count: side * side * 4 * count)
        for row in 0..<(side * count) {
            for x in 0..<side {
                let colour = (row * width + x) * 4, mask = (row * width + side + x) * 4, to = (row * side + x) * 4
                layers[to] = strip[colour]
                layers[to + 1] = strip[colour + 1]
                layers[to + 2] = strip[colour + 2]
                layers[to + 3] = strip[mask]
            }
        }
        return layers
    }

    /// An instance's bytes (`Map3DInstance` in `Map3DShaders.metal`): a
    /// matrix and a colour.
    /// Track 4a: packed GPU instance stride (56 bytes, down from 80 bytes, -30%).
    private static let instanceStride = MemoryLayout<Map3DPackedInstance>.stride
    private static let boxInstanceStride = MemoryLayout<Map3DBoxInstance>.stride

    private static func copyPropBatch(_ batch: Map3DPropBatch, from sources: [MTLBuffer], into destination: MTLBuffer) {
        var at = 0
        for piece in batch.pieces {
            let bytes = piece.count * instanceStride
            (destination.contents() + at).copyMemory(from: sources[piece.source].contents() + piece.first * instanceStride, byteCount: bytes)
            at += bytes
        }
    }

    private static func copyFarBoxGroup(_ group: Map3DFarBoxBatch.Group, from sources: [MTLBuffer], into destination: MTLBuffer) {
        var at = 0
        for piece in group.pieces {
            let bytes = piece.count * boxInstanceStride
            (destination.contents() + at).copyMemory(from: sources[piece.source].contents() + piece.first * boxInstanceStride, byteCount: bytes)
            at += bytes
        }
    }

    private static func copySignPlan(_ plan: Map3DSignBatch.Plan, from sources: [MTLBuffer], into destination: MTLBuffer) {
        var at = 0
        for piece in plan.pieces {
            let bytes = piece.count * Map3DSign.stride
            (destination.contents() + at).copyMemory(from: sources[piece.source].contents(), byteCount: bytes)
            at += bytes
        }
    }
    /// Decision 617: one instance that leaves the scene as it is, for the
    /// trains' lamps' glows, already placed.
    private static let sceneInstance: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 1, 1, 1, 1]

    private func updateScaleAndViewport() {
        // 2026-10-21 (decision 238's later note): fewer pixels once the GPU
        // keeps over its budget. Decision 1194: update scale before MTKView
        // resizes its drawable so folded/unfolded screen switches keep exact
        // displayScale without stale drawables.
        let displayScale = Double(traitCollection.displayScale)
        if displayScale > 0 {
            let own = Map3DDrawScale.scale(display: displayScale, lowered: drawsFewerPixels, points: Double(bounds.width * bounds.height))
            // Decision 1893: at most two by two, fewer on a hot phone; a
            // picture asked for keeps the pixels it had.
            let paced = Map3DThermalPacer.effectiveContentScale(nativeScale: displayScale, thermalState: pacing.heat, powerSaver: pacing.powerSaver,
                                                                sharpest: quality == .high, ride: ride.tier)
            // Decision 2311: and no more than the GPU keeps up with.
            adaptiveScale.bound(ceiling: displayScale, cap: min(own, paced), heat: pacing.heat)
            let most = adaptiveScale.scale
            let scale = CGFloat(captures.isEmpty ? min(own, most) : own)
            if scale > 0, contentScaleFactor != scale { contentScaleFactor = scale }
        }
        if bounds.width >= 1, bounds.height >= 1 {
            camera.viewport = (Float(bounds.width), Float(bounds.height))
        }
    }

    override func layoutSubviews() {
        updateScaleAndViewport()
        super.layoutSubviews()
        updateScaleAndViewport()
    }

    /// Decision 333: follows `follow`'s train from now, flying there over
    /// ``MotionRule/cameraFlight`` (at once with Reduce Motion) when the
    /// train or the view changed; `nil` stops following, flying back to
    /// the map's own tilt over the same place. A pinch's distance
    /// (``Map3DFollow/scale``) stays while the same train is followed.
    func follow(_ follow: Map3DFollow?, reduceMotion: Bool) {
        let rule = MotionRule.cameraFlight.running(reduceMotion: reduceMotion)
        guard let follow else {
            guard following != nil else { return }
            following = nil
            lastFollowStep = nil
            var free = camera
            free.pitch = nil
            free.lens = nil
            flying = (Map3DFlight(from: camera, began: CACurrentMediaTime(), rule: rule), free)
            return
        }
        guard let current = following, current.subject == follow.subject else {
            following = follow
            ringed = nil
            flightAsked = nil
            flying = (Map3DFlight(from: camera, began: CACurrentMediaTime(), rule: rule), nil)
            return
        }
        // Decision 1142: the window view turned to the other side flies
        // there as a change of view does.
        if current.view == follow.view, current.lookScale == follow.lookScale, current.windowSide == follow.windowSide,
           current.windowSeat == follow.windowSeat, current.lowCab == follow.lowCab {
            // Decision 403 (續): from the station, flying on to the next
            // stop's platform; staying on the one it left until it is
            // well past, and on one the train is still running to while
            // it is the same.
            guard follow.view == .station, current.lookout != follow.lookout else { return }
            if let old = current.lookout, let new = follow.lookout, old.station == new.station, new.left || old.eye == new.eye { return }
            following?.lookout = follow.lookout
            flying = (Map3DFlight(from: camera, began: CACurrentMediaTime(), rule: rule), nil)
            return
        }
        following?.view = follow.view
        following?.lookout = follow.lookout
        following?.lookScale = follow.lookScale
        following?.windowSide = follow.windowSide
        following?.lowCab = follow.lowCab
        following?.windowSeat = follow.windowSeat
        flying = (Map3DFlight(from: camera, began: CACurrentMediaTime(), rule: rule), nil)
    }

    /// Decision 2583: turns the view from the train followed to `point` from
    /// now on, or `nil` back, over ``MotionRule/cameraFlight``; at once with
    /// Reduce Motion, and where the same landmark is only placed anew.
    func look(at point: Map3DPoint?, turns: Bool, reduceMotion: Bool) {
        sight = point
        guard turns, following != nil else { return }
        flying = (Map3DFlight(from: camera, began: CACurrentMediaTime(), rule: MotionRule.cameraFlight.running(reduceMotion: reduceMotion)), nil)
    }

    /// Decision 2583: `camera`, riding in `view`, turned to ``sight``.
    private func turnedToSight(_ camera: Map3DCamera, from view: Map3DFollow.View) -> Map3DCamera {
        guard let sight, Map3DWindowSights.allows(view: view) else { return camera }
        return Map3DWindowSights.looking(camera, at: sight, from: view)
    }

    /// Decision 334: flies to `goal` (worked out from the camera at the
    /// next frame; `nil` stays) over ``MotionRule/cameraFlight``, at once
    /// with Reduce Motion, and stays there, the map's own view.
    /// Decision 1348: exits any active trackside camera steering so the
    /// explicit flight is never overwritten on the next frame.
    func fly(reduceMotion: Bool, to goal: @escaping (Map3DCamera) -> Map3DCamera?) {
        clearSteering()
        following = nil
        lastFollowStep = nil
        flightAsked = (reduceMotion, goal)
    }

    private func clearSteering() {
        guard steerCamera != nil || onSteerCameraCleared != nil else { return }
        steerCamera = nil
        let cleared = onSteerCameraCleared
        onSteerCameraCleared = nil
        cleared?()
    }

    /// Decision 333: a finger on the map stops the flight back to the
    /// map's own view where it is, and the camera tilts as the map's own
    /// from there.
    func stopFlyingBack() {
        guard following == nil else { return }
        flightAsked = nil
        guard let flying, let still = flying.to else { return }
        camera.pitch = still.pitch
        camera.lens = still.lens
        self.flying = nil
    }

    /// Decision 1263: the picture's move aside this frame, eased from the
    /// last one toward ``framingShiftGoal``, set on the camera after its
    /// flight or follow step made it, so neither puts it back in the
    /// middle.
    private func easeFramingShift(at now: CFTimeInterval) {
        let elapsed = lastFramingStep.map { now - $0 } ?? 0
        lastFramingStep = now
        let still = reduceMotion || UIAccessibility.isReduceMotionEnabled
        camera.framingShift = camera.framingShift.eased(toward: framingShiftGoal, elapsed: elapsed, reduceMotion: still)
    }

    /// Decision 333: a pinch while following moves the camera in or out.
    func zoomFollow(by factor: Float) {
        following = following?.zoomed(by: factor)
    }

    /// Decision 333: the camera this frame: on its flight, or after the
    /// followed train, whose front is among `heads`. A train not drawn
    /// this frame leaves the camera where it is.
    private func moveCamera(heads: [Map3DTrains.Head], at now: CFTimeInterval) {
        if let asked = flightAsked {
            flightAsked = nil
            if let goal = asked.goal(camera) {
                let rule = MotionRule.cameraFlight.running(reduceMotion: asked.reduceMotion)
                flying = (Map3DFlight(from: camera, began: now, rule: rule), goal)
            }
        }
        if let flying, let still = flying.to {
            // The view as it is laid out now, turned or not.
            let viewport = camera.viewport
            camera = flying.flight.camera(toward: still, at: now)
            camera.viewport = viewport
            if flying.flight.isOver(at: now) {
                self.flying = nil
                landed?()
            }
            return
        }
        guard var following else {
            followedForward = nil
            followedCabVariant = nil
            followOpen = nil
            followEnclosure = nil
            speedSense = Map3DSpeedSenseState()
            // Decision 714: free, the target stays over the map.
            if flying == nil, let ground { camera = camera.held(over: ground) }
            return
        }
        let pose: Map3DFollow.Pose
        followedSeeThrough = nil
        // One switch over a local copy of the subject, and no closure that
        // captures `following`: chained `if let following.bus/.cabin/...`
        // here crashed Xcode 26.6's Release optimizer (CopyPropagation,
        // "Found outside of lifetime use?!"). Do not change it back.
        let subject = following.subject
        switch subject {
        case .bus(let bus):
            guard let found = busPose?(bus) else { return }
            pose = found
        case .cabin(let cabin):
            guard let found = cabinPose?(cabin) else { return }
            pose = found
            followedSeeThrough = Map3DSeeThrough.point(of: found)
        case .ferry(let ferry):
            guard let found = ferryPose?(ferry) else { return }
            pose = found
        case .realTrain(let real):
            guard let found = realTrainPose?(real) else { return }
            pose = found
        case .aircraft(let flight):
            guard let found = aircraftPose?(flight) else { return }
            pose = found
        case .train(let train):
            guard let head = heads.first(where: { $0.train == train }) else { return }
            pose = head.pose
        }
        followedForward = SIMD2(pose.forward.x, pose.forward.z)
        followedCabVariant = pose.cabVariant
        // Decision 578: no jump to a platform with nothing built round it.
        if following.view == .station, let lookout = following.lookout {
            let built = lookoutBuilt?(lookout.eye) ?? true
            if built != lookoutWasBuilt {
                lookoutWasBuilt = built
                flying = (Map3DFlight(from: camera, began: now, rule: MotionRule.cameraFlight.running(reduceMotion: reduceMotion)), nil)
            }
            if !built { following.lookout = nil }
        } else {
            lookoutWasBuilt = true
        }
        // Decision 1160: no speed feel with Reduce Motion.
        let stillCamera = reduceMotion || UIAccessibility.isReduceMotionEnabled
        let elapsed = lastFollowStep.map { now - $0 } ?? 0
        lastFollowStep = now
        // Decision 1966: the cab's push, tremble and knocks, laid on the
        // camera last and never read back into the next frame's.
        let sense = speedSense.advance(pose, follow: following, elapsed: elapsed, reduceMotion: stillCamera)
        // Decision 1976: a timetabled train's speed is read once a second,
        // so the cab's lens takes the eased one and does not step with it.
        // One driven by hand (`pacing.isDriving`: a drive is on, and the
        // train driven is the one followed) is read at every frame: its
        // lens answers the handle at once.
        let lensSpeed: Float? = pacing.isDriving ? nil : speedSense.speed
        // Decision 1233: by a tunnel the eye is drawn into the bore, by how
        // near a portal the train's front is; a flight lands there at once.
        let wanted = following.guardsTunnels ? Map3DFollow.enclosure(head: pose, openings: openings) : 0
        if let flight = flying?.flight {
            let open = following.camera(following: pose, from: camera, elapsed: 0, turnsAtOnce: true, reduceMotion: stillCamera, lensSpeed: lensSpeed)
            followOpen = open
            followEnclosure = wanted
            let seen = turnedToSight(following.guarded(open, head: pose, enclosure: wanted), from: following.view)
            camera = flight.camera(toward: following.sensed(seen, motion: sense), at: now)
            if flight.isOver(at: now) { flying = nil }
        } else {
            let share = Map3DFollow.enclosure(followEnclosure, toward: wanted, elapsed: elapsed)
            // Turned on from the open camera, not from the one drawn in,
            // nor (decision 2583) from the one turned to a landmark.
            var from = camera
            if let followOpen, let followEnclosure, followEnclosure > 0 || sight != nil {
                from = followOpen
                from.viewport = camera.viewport
            } else if following.view == .cab, let followOpen {
                from.roll = followOpen.roll
            }
            let open = following.camera(following: pose, from: from, elapsed: elapsed, reduceMotion: stillCamera, lensSpeed: lensSpeed)
            followOpen = open
            followEnclosure = share
            let seen = turnedToSight(following.guarded(open, head: pose, enclosure: share), from: following.view)
            camera = following.sensed(seen, motion: sense)
        }
    }

    /// Decision 230: draws the trains near the eye with `uploaded`'s
    /// models; decision 608: their buffers made once, off the main thread,
    /// and shared, so this only takes them.
    func useModels(_ uploaded: Map3DUploadedModels) {
        guard let device, uploaded.buffers.device === device else { return }
        let pack = uploaded.pack
        models = (pack, uploaded.buffers)
        sunCastingNone = Map3DSunShadow.propsCastingNone(in: pack)
        closedCCWModels = uploaded.closedCCWModels
        propLOD = Map3DPropLOD.Table(pack: pack)
        glowSpots = uploaded.glowBuffer.map { (table: uploaded.glows, buffer: $0) }
        transparentGlass = uploaded.glass
        signalModels = Map3DSignalTiming.Models(pack: pack)
        walkModels = Map3DPedestrianSignal.Models(pack: pack)
    }

    /// Draws `scene` from now on; decision 358: but for the chunks at
    /// `kept`, built ahead before it, which it does not hold whole.
    /// Playable 3D (Step 2): when `ready` was already uploaded off the main
    /// thread (`Map3DChunkMaker`), swaps the buffers in without blocking UI.
    /// Decision 1863: a scene whose meshes were set aside and has no `ready`
    /// buffers (the first scene on a device of little memory, one built
    /// ahead over the 2D map) goes a few chunks a frame, the nearest first.
    func show(_ scene: Map3DScene, ready: Map3DReadyChunks? = nil, keeping kept: Set<Map3DStreaming.Key> = []) {
        if ready == nil, scene.hasMeshesAside {
            showStaged(scene, keeping: kept)
            return
        }
        useSigns(of: scene)
        withoutMeshes = []
        sunSceneChanged = true
        openings = scene.trackCover.openings
        // Decision 1678: what an earlier scene still had to hand over.
        staged.removeAll()
        stagingNow = []
        placing {
            let old = chunks.filter { kept.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
            let held = Set(old.map { Map3DStreaming.Key(column: $0.column, row: $0.row) })
            // The scene's own guides are its own; only the kept chunks' stay.
            streamedPlatforms.keep(only: held)
            for chunk in chunks where !held.contains(Map3DStreaming.Key(column: chunk.column, row: chunk.row)) {
                retiredBuffers.append(contentsOf: chunk.allBuffers)
            }
            if let ready {
                chunks = ready.chunks.filter { !held.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) } + old
            } else {
                chunks = scene.chunks.filter { !held.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }.compactMap(makeChunk) + old
            }
        }
    }

    /// Decision 1678: draws `scene` from now on as ``show(_:ready:keeping:)``
    /// does, but a few chunks a frame (``Map3DWeeklyRebuild/stagedBatch``),
    /// each in place of the one drawn there, whose buffers go once the
    /// GPU is done with them: for a scene built with memory short, whose
    /// buffers were not made ahead, so the old scene's and the new one's
    /// never stand whole side by side, nor are 600 chunks' made in one
    /// turn of the main thread. Until a chunk's turn the old one is drawn.
    func showStaged(_ scene: Map3DScene, keeping kept: Set<Map3DStreaming.Key> = []) {
        useSigns(of: scene)
        sunSceneChanged = true
        openings = scene.trackCover.openings
        staged.removeAll()
        stagingNow = []
        let wanted = scene.chunksWithMeshes().filter { !kept.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
        // Decision 1863: from here only the queue holds their meshes, and
        // lets go of each chunk's as it is placed. One whose meshes are
        // gone stays as it is drawn, if it is, until built again.
        withoutMeshes = scene.chunksWithoutMeshes().subtracting(kept)
        scene.letGoOfMeshesOnTheGPU()
        let coming = Set(wanted.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }).union(withoutMeshes)
        // What the new scene has nothing at, and is not kept, goes now.
        let gone = chunks.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }.filter { !coming.contains($0) && !kept.contains($0) }
        if !gone.isEmpty { remove(gone) }
        stage(wanted)
    }

    /// Decision 1678: ``replace(_:from:)`` a few chunks a frame, for many
    /// chunks built again with memory short.
    func replaceStaged(_ keys: Set<Map3DStreaming.Key>, from scene: Map3DScene) {
        openings = scene.trackCover.openings
        let matching = takeMeshes(of: scene, at: keys)
        // A key the scene has no chunk at is empty ground, at once.
        let empty = keys.subtracting(matching.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }).subtracting(withoutMeshes)
        if !empty.isEmpty { place([Map3DScene.Chunk](), at: empty.sorted()) }
        stage(matching)
    }

    /// Queues `built` to be placed a few a frame; one already queued at a
    /// key gives way to the newer.
    private func stage(_ built: [Map3DScene.Chunk]) {
        guard !built.isEmpty else { return }
        unstage(Set(built.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }))
        staged.append(contentsOf: built)
        guard !staging else { return }
        staging = true
        Task { @MainActor [weak self] in
            // Decision 1863: what the camera looks at first (it is placed
            // after the first scene is shown, before this runs).
            self?.stageNearestFirst()
            while let view = self, !view.staged.isEmpty, let maker = view.chunkMaker {
                let batch = Array(view.staged.prefix(Map3DWeeklyRebuild.stagedBatch))
                view.staged.removeFirst(batch.count)
                let keys = batch.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }
                view.stagingNow = Set(keys)
                // Decision 2454: their buffers made off the main thread, which
                // only swaps them in, as a streamed block's are (decision
                // 1027): hundreds of chunks go this way when a line is bought.
                let ready = await Task.detached(priority: .userInitiated) {
                    var chunks = batch
                    return maker.make(consuming: &chunks)
                }.value
                // What was placed, let go or queued anew there meanwhile is newer.
                let still = view.stagingNow
                view.stagingNow = []
                if !still.isEmpty { view.place(still.count == keys.count ? ready : ready.only(still), at: keys.filter(still.contains)) }
                // A frame or two, so the buffers just replaced are let go.
                try? await Task.sleep(for: .milliseconds(34))
            }
            self?.staging = false
        }
    }

    private func stageNearestFirst() {
        let order = Map3DWeeklyRebuild.nearestFirst(staged.map { Map3DStreaming.Key(column: $0.column, row: $0.row) }, to: camera.target)
        staged = order.map { staged[$0] }
    }

    /// Decision 1863: `scene`'s chunks at `keys` with their meshes, which
    /// no copy of the scene holds from now on; those whose meshes are gone
    /// are noted (``withoutMeshes``).
    private func takeMeshes(of scene: Map3DScene, at keys: Set<Map3DStreaming.Key>) -> [Map3DScene.Chunk] {
        let taken = scene.chunksWithMeshes(at: keys)
        withoutMeshes = scene.chunksWithoutMeshes(at: keys)
        scene.letGoOfMeshesOnTheGPU()
        return taken
    }

    /// Decision 1863: the chunks the scene last shown wanted drawn and had
    /// no meshes for, told once.
    func takeWithoutMeshes() -> Set<Map3DStreaming.Key> {
        defer { withoutMeshes = [] }
        return withoutMeshes
    }

    /// Decision 1678: whatever is placed or let go at `keys` by someone
    /// else is newer than a chunk still queued there.
    private func unstage(_ keys: Set<Map3DStreaming.Key>) {
        stagingNow.subtract(keys)
        guard !staged.isEmpty else { return }
        staged.removeAll { keys.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
    }

    /// Decision 517 續 (PR 3b): draws `scene`'s chunks at `keys` in place
    /// of what was there, and its tunnels' openings; the other chunks
    /// drawn stay (`scene` was built again from the scene drawn, only at
    /// `keys`).
    func replace(_ keys: Set<Map3DStreaming.Key>, from scene: Map3DScene) {
        openings = scene.trackCover.openings
        let taken = takeMeshes(of: scene, at: keys)
        place(taken, at: keys.subtracting(withoutMeshes).sorted())
    }

    /// Playable 3D (Step 2): same incremental replacement as ``replace(_:from:)``
    /// using pre-uploaded ``Map3DReadyChunks`` built off the main thread so
    /// laying long elevated/tunnel tracks or stations never stalls the UI.
    func replace(_ keys: Set<Map3DStreaming.Key>, ready: Map3DReadyChunks, openings newOpenings: [Map3DPoint]) {
        withoutMeshes = []
        openings = newOpenings
        place(ready, at: keys.sorted())
    }

    /// Decision 358: draws `built` at `keys` (in place of what was there;
    /// a key with no chunk is empty ground).
    func place(_ built: [Map3DScene.Chunk], at keys: [Map3DStreaming.Key]) {
        sunSceneChanged = true
        placing {
            let replaced = Set(keys)
            unstage(replaced)
            let now = CACurrentMediaTime()
            var existed = Set<Map3DStreaming.Key>()
            for chunk in chunks {
                let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
                if replaced.contains(key) {
                    existed.insert(key)
                    retiredBuffers.append(contentsOf: chunk.allBuffers)
                }
            }
            chunks.removeAll { replaced.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
            streamedPlatforms.place(Map3DTrainDoors.StreamedPlatforms(built), at: keys)
            var added = built.compactMap(makeChunk)
            if !reduceMotion {
                for index in added.indices {
                    let key = Map3DStreaming.Key(column: added[index].column, row: added[index].row)
                    if !existed.contains(key) { added[index].revealedAt = now }
                }
            }
            chunks += added
        }
    }

    /// WURI-FPS (decision 1027): the same with `ready`'s chunks, made
    /// ready to draw off the main thread; the main thread only swaps them in.
    func place(_ ready: Map3DReadyChunks, at keys: [Map3DStreaming.Key]) {
        sunSceneChanged = true
        placing {
            let replaced = Set(keys)
            unstage(replaced)
            let now = CACurrentMediaTime()
            var existed = Set<Map3DStreaming.Key>()
            for chunk in chunks {
                let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
                if replaced.contains(key) {
                    existed.insert(key)
                    retiredBuffers.append(contentsOf: chunk.allBuffers)
                }
            }
            chunks.removeAll { replaced.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
            streamedPlatforms.place(ready.platforms, at: keys)
            var added = ready.chunks
            if !reduceMotion {
                for index in added.indices {
                    let key = Map3DStreaming.Key(column: added[index].column, row: added[index].row)
                    if !existed.contains(key) { added[index].revealedAt = now }
                }
            }
            chunks += added
        }
    }

    /// WURI-FPS (decision 1027): what makes a streamed block's chunks off
    /// the main thread: this view's device (Metal makes buffers on any thread).
    var chunkMaker: Map3DChunkMaker? { device.map(Map3DChunkMaker.init(device:)) }

    /// Decision 358: lets go of the chunks at `keys`.
    func remove(_ keys: [Map3DStreaming.Key]) {
        let gone = Set(keys)
        unstage(gone)
        placing {
            for chunk in chunks where gone.contains(Map3DStreaming.Key(column: chunk.column, row: chunk.row)) {
                retiredBuffers.append(contentsOf: chunk.allBuffers)
            }
            chunks.removeAll { gone.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) }
            streamedPlatforms.remove(keys)
        }
        sunSceneChanged = true
    }

    /// Decision 2357: a landmark of the skyline on the GPU, as its chunk
    /// draws it from afar. Made off the main thread and handed over whole,
    /// as ``Map3DReadyChunks``: nothing writes its buffers after that.
    struct SkylineBeacon: @unchecked Sendable {
        let placed: Map3DSkylineBeacons.Placed
        let mesh: IndexedMesh
    }

    /// The skyline of `scene`'s map (``Map3DSkylineBeacons/placed(in:scene:)``),
    /// made off the main thread; the one drawn until then goes when the
    /// scene is another's.
    func showSkyline(of world: GameWorld, scene: Map3DScene) {
        skylineTask?.cancel()
        let origin = SIMD2(scene.originX, scene.originY)
        if skylineOrigin != origin {
            letGoOfSkyline()
            skylineLeftOut = []
            skylineOrigin = origin
        }
        guard let device else { return }
        skylineTask = Task { [weak self] in
            let making = Task.detached(priority: .utility) { () -> [SkylineBeacon] in
                Map3DSkylineBeacons.placed(in: world, scene: scene).compactMap { placed in
                    guard !Task.isCancelled else { return nil }
                    return Map3DMetalView.makeIndexedMesh(placed.mesh, device: device).map { SkylineBeacon(placed: placed.withoutMesh, mesh: $0) }
                }
            }
            let made = await withTaskCancellationHandler { await making.value } onCancel: { making.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.letGoOfSkyline()
            self.skylineBeacons = made
        }
    }

    private func letGoOfSkyline() {
        retiredBuffers.append(contentsOf: skylineBeacons.flatMap { [$0.mesh.vertices, $0.mesh.indices] })
        skylineBeacons = []
    }

    private var skylineVisibility: Float { Map3DSkylineBeacons.visibility(fogFar: shown.fogScale.far) }

    /// `camera` reaching out to the skyline when any of it may show, else `nil`.
    private func skylineCamera(_ camera: Map3DCamera) -> Map3DCamera? {
        guard !skylineBeacons.isEmpty else { return nil }
        var reaching = camera
        reaching.skylineReach = Map3DSkylineBeacons.drawsTo
        let any = Map3DSkylineBeacons.drawn(of: skylineBeacons.map(\.placed), eye: camera.eye, visibility: skylineVisibility,
                                            through: reaching.viewProjection) { _ in false }
        return any.isEmpty ? nil : reaching
    }

    /// Which of ``skylineBeacons`` no chunk of `drawn` (those this frame
    /// draws) has: one is drawn by its chunk or here, never by both, and by
    /// neither only where the scene leaves it out (track runs through it).
    private func skylineDrawn(by camera: Map3DCamera, beside drawn: [DrawnChunk]) -> [Int] {
        var held = Set<Map3DStreaming.Key>()
        let keys = Set(skylineBeacons.map(\.placed.key))
        for chunk in drawn where chunk.holdsSkyline && (chunk.detailed || chunk.share < .ground) {
            held.insert(Map3DStreaming.Key(column: chunk.column, row: chunk.row))
        }
        for at in chunks.indices {
            let key = Map3DStreaming.Key(column: chunks[at].column, row: chunks[at].row)
            guard keys.contains(key) else { continue }
            if chunks[at].holdsSkyline { skylineLeftOut.remove(key) } else { skylineLeftOut.insert(key) }
        }
        let leftOut = skylineLeftOut
        return Map3DSkylineBeacons.drawn(of: skylineBeacons.map(\.placed), eye: camera.eye, visibility: skylineVisibility,
                                         through: camera.viewProjection) { held.contains($0.key) || leftOut.contains($0.key) }
    }

    /// Decision 2365: one of the two buffers of the mountains' vertices, and
    /// how many frames the GPU has still to draw with it: filled again only
    /// once that is none.
    private final class MountainBuffer: @unchecked Sendable {
        let vertices: MTLBuffer
        let frames = OSAllocatedUnfairLock(initialState: 0)

        init(_ vertices: MTLBuffer) { self.vertices = vertices }
    }

    /// The mountains of `land` round the map from now on, `nil` for none (a
    /// made-up map, one without its heights file); another map's go at once.
    func showMountains(of land: Map3DHorizonLand?) {
        if mountains.show(land) { letGoOfMountains() }
    }

    private func letGoOfMountains() {
        retiredBuffers.append(contentsOf: mountainBuffers.map(\.vertices))
        mountainBuffers = []
        mountainsShown = nil
        mountainsWaiting = nil
    }

    /// The mountains as this frame draws them, `nil` for none: `camera`
    /// looks down, or they are not made yet. What the keeper finds out of
    /// date is made off the main thread, the last ones drawn until then.
    private func mountainsDrawn(by camera: Map3DCamera, at seconds: CFTimeInterval) -> MountainBuffer? {
        let view = Map3DHorizonView(camera: camera, forward: followedForward)
        guard let land = mountains.land, view.showsMountains else { return nil }
        let job = mountains.job(for: view, at: seconds) {
            Map3DHorizonLook(lighting: shown, region: land.region, landmarks: skylineBeacons.map(\.placed), camera: camera)
        }
        if let job {
            Task { [weak self] in
                let made = await Task.detached(priority: .utility) { job.run() }.value
                guard let self, let vertices = self.mountains.finished(made) else { return }
                self.mountainsWaiting = vertices
            }
        }
        fillMountains()
        return mountainsShown
    }

    /// Copies the vertices waiting, if any, into the buffer no frame reads;
    /// they wait for the next frame while the GPU still has it.
    private func fillMountains() {
        guard let vertices = mountainsWaiting, let device else { return }
        guard !vertices.isEmpty else {
            mountainsShown = nil
            mountainsWaiting = nil
            return
        }
        let bytes = Map3DHorizonRings.vertexCount * MemoryLayout<Map3DCompactVertex>.stride
        if mountainBuffers.isEmpty {
            mountainBuffers = (0..<2).compactMap { _ in device.makeBuffer(length: bytes, options: .storageModeShared).map(MountainBuffer.init) }
        }
        if mountainIndices == nil { mountainIndices = Self.makeBuffer(Map3DHorizonRings.indices, device: device) }
        guard let free = mountainBuffers.first(where: { $0 !== mountainsShown && $0.frames.withLock { $0 } == 0 }) else { return }
        vertices.withUnsafeBytes { source in
            guard let base = source.baseAddress else { return }
            free.vertices.contents().copyMemory(from: base, byteCount: min(source.count, bytes))
        }
        mountainsShown = free
        mountainsWaiting = nil
    }

    private func makeChunk(_ chunk: Map3DScene.Chunk) -> Chunk? {
        device.flatMap { Self.makeChunk(chunk, device: $0) }
    }

    /// `mesh`'s buffers on `device`, `nil` for an empty one. Decision 2267:
    /// each vertex once; decision 2530: at 20 bytes, its place on a texture
    /// apart (``Map3DCompactMesh``, which the landmarks' budget counts by).
    nonisolated static func makeIndexedMesh(_ mesh: Map3DMesh, device: MTLDevice) -> IndexedMesh? {
        guard !mesh.isEmpty else { return nil }
        let compact = Map3DCompactMesh(mesh)
        guard let vertices = device.makeBuffer(length: compact.vertexBytes, options: .storageModeShared) else { return nil }
        compact.writeVertices(to: vertices.contents())
        return makeIndexedMesh(vertices, placesOffset: compact.placesOffset, indices: compact.indices,
                               short: compact.usesUInt16Indices, device: device)
    }

    /// The same for a mesh drawn as instances (decisions 1437 and 1989),
    /// whose vertex stage is the trains': 32 bytes a vertex
    /// (``Map3DPackedMesh``).
    nonisolated static func makeInstancedMesh(_ mesh: Map3DMesh, device: MTLDevice) -> IndexedMesh? {
        guard !mesh.isEmpty else { return nil }
        let packed = Map3DPackedMesh(mesh)
        guard let vertices = makeBuffer(packed.vertices, device: device) else { return nil }
        return makeIndexedMesh(vertices, placesOffset: 0, indices: packed.indices, short: packed.usesUInt16Indices, device: device)
    }

    nonisolated private static func makeIndexedMesh(_ vertices: MTLBuffer, placesOffset: Int, indices: [UInt32], short: Bool,
                                                    device: MTLDevice) -> IndexedMesh? {
        guard let buffer = short ? makeBuffer(Map3DPackedVertex.packUInt16Indices(indices), device: device) : makeBuffer(indices, device: device)
        else { return nil }
        return IndexedMesh(vertices: vertices, placesOffset: placesOffset, indices: buffer, indexCount: indices.count, indexType: short ? .uint16 : .uint32)
    }

    /// Decision 2302: a chunk mesh's vertices for `map3dCompactVertex`, and
    /// the table of their places on a texture (none of which a vertex reads
    /// when there is no table, but the slot must hold a buffer).
    private static func bindVertices(_ vertices: MTLBuffer, placesOffset: Int, to encoder: MTLRenderCommandEncoder) {
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.setVertexBuffer(vertices, offset: placesOffset, index: 4)
    }

    /// `chunk` made ready to draw on `device`: its props sorted into runs,
    /// every instance's floats, and its buffers. WURI-FPS (decision 1027):
    /// off the main thread for a streamed block (``Map3DReadyChunks``):
    /// a block of a city's chunks round a station took the main thread
    /// some 250–520 ms at a time, the frames waiting on it.
    nonisolated static func makeChunk(_ chunk: Map3DScene.Chunk, device: MTLDevice) -> Chunk? {
        func buffer<Element>(_ array: [Element]) -> MTLBuffer? { Map3DMetalView.makeBuffer(array, device: device) }
        // Decision 2348: its simple ground after it, in the same buffers.
        guard let main = makeIndexedMesh(chunk.meshWithFarGround, device: device) else { return nil }
        let shadows = makeIndexedMesh(chunk.shadows, device: device)
        let shadowKinds = Map3DShadowKinds(mesh: chunk.shadows)
        let far = makeIndexedMesh(chunk.far, device: device)
        // Decision 455: its boxes as they are, 88 bytes each, for the
        // shader to make into vertices.
        // Decision 1418: then the tree clumps, after the city's.
        let boxInstances = chunk.farBoxInstances
        let farBoxes = buffer(boxInstances).map {
            (instances: $0, count: boxInstances.count, triangles: boxInstances.reduce(0) { $0 + $1.triangleCount })
        }
        let close = makeIndexedMesh(chunk.close, device: device)
        // Decision 1437: the kit layouts' instances, sorted by prototype.
        let kitRuns = Map3DCityKitRuns(chunk.cityKits)
        let cityKits = buffer(kitRuns.instances).map { (instances: $0, runs: kitRuns.runs) }
        // Decision 1989: and the repeated landmarks'.
        let landmarkRuns = Map3DLandmarkRuns(chunk.landmarks)
        let landmarks = buffer(landmarkRuns.instances).map {
            (instances: $0, runs: landmarkRuns.runs, near: landmarkRuns.nearTriangles, far: landmarkRuns.farTriangles)
        }
        let standIn = makeIndexedMesh(chunk.standIn, device: device)
        var props: (instances: MTLBuffer, runs: [Map3DPropRuns.Run], shapes: [Map3DPropRuns.Run])?
        let sorted = Map3DPropRuns(chunk.props)
        if let instances = buffer(Map3DPackedInstance.pack(sorted.instances)) {
            props = (instances, sorted.runs, sorted.shapes)
        }
        let signs = buffer(chunk.signs.flatMap(\.floats)).map { (instances: $0, count: chunk.signs.count) }
        var made = Chunk(vertices: main.vertices, placesOffset: main.placesOffset, indices: main.indices, indexCount: chunk.mesh.indices.count, indexType: main.indexType, baseIndexCount: chunk.baseIndexCount,
                     far: far, farBoxes: farBoxes, farLevels: chunk.farLevels, close: close, cityKits: cityKits, standIn: standIn, shadows: shadows,
                     shadowsHasDarkShadow: shadowKinds.hasDarkShadow, shadowsHasLightPool: shadowKinds.hasLightPool,
                     props: props, signs: signs, minimum: chunk.minimum, maximum: chunk.maximum,
                     column: chunk.column, row: chunk.row, cityTops: chunk.cityTops, coarse: chunk.coarse, facadeMesh: chunk.facade)
        let buffers: [MTLBuffer?] = [main.vertices, main.indices, far?.vertices, far?.indices, farBoxes?.instances, close?.vertices, close?.indices,
                                     cityKits?.instances, landmarks?.instances, standIn?.vertices, standIn?.indices, shadows?.vertices, shadows?.indices, props?.instances, signs?.instances]
        made.bytes = buffers.reduce(0) { $0 + ($1?.length ?? 0) }
        made.landmarks = landmarks
        made.raisedDeck = chunk.raisedDeck
        made.holdsSkyline = Map3DSkylineBeacons.isMarked(chunk.far)
        made.stationNearRange = chunk.stationNearRange
        made.stationFarRange = chunk.stationFarRange
        return made
    }

    /// Decision 259: the most figures and vehicles a frame draws (the
    /// fullest detail's); their buffer is the frame's set's
    /// (``Map3DFrameBuffers``).
    /// Decision 417: the most a higher tier draws, the player's buses (at
    /// most its buses) besides its vehicles.
    private static let lifeCapacity = {
        let most = Map3DDeviceTier.higher.streetLimits
        return most.people + most.vehicles + most.buses
    }()

    /// Decision 608, second continuation: the current set's buffer for
    /// `use` with `array`'s bytes copied in (made larger first when too
    /// small); the frame has taken its set.
    private func fill<Element>(_ use: Map3DFrameBuffers<MTLBuffer>.Use, _ array: [Element]) -> MTLBuffer? {
        guard !array.isEmpty, let device else { return nil }
        return array.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress,
                  let buffer = frameBuffers.buffer(use, bytes: bytes.count,
                                                   make: { device.makeBuffer(length: $0, options: .storageModeShared) })
            else { return nil }
            buffer.contents().copyMemory(from: base, byteCount: bytes.count)
            return buffer
        }
    }

    private func makeBuffer<Element>(_ array: [Element]) -> MTLBuffer? {
        device.flatMap { Self.makeBuffer(array, device: $0) }
    }

    /// `array`'s bytes in a new buffer on `device`, `nil` when empty.
    nonisolated static func makeBuffer<Element>(_ array: [Element], device: MTLDevice) -> MTLBuffer? {
        guard !array.isEmpty else { return nil }
        return array.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
    }

    /// 2026-10-21 (the far view's CPU: the owner's iPhone 17 Pro read 16.6
    /// ms on Taipei seen whole, one 60 Hz frame to the tenth): the frame's
    /// CPU work comes first (which chunks show and how, the trains, the
    /// street life and their buffers), and only then the drawable, as
    /// Apple advises: held as briefly as possible. The time spent waiting
    /// for it, and for a set of buffers the GPU still reads, is
    /// counted apart (``Stats/waitMilliseconds``): the CPU's time was
    /// measured from before the drawable, so a wait for the screen read
    /// as work.
    override func draw(_ rect: CGRect) {
        // Decision 2598: never submit Metal work while inactive or backgrounded;
        // guard runs before `frameInFlight.wait()` so the semaphore never leaks.
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return }
        guard bounds.width >= 1, bounds.height >= 1, drawableSize.width >= 1, drawableSize.height >= 1 else { return }
        restoreDeferredGPUWork()
        let start = CACurrentMediaTime()
        // Decision 2364: whichever way the frame ends, its lists hold no
        // buffer after it.
        defer { scratch.letGo() }
        defer { drawFrame.letGo() }

        @inline(never) func prepareFrame(at start: CFTimeInterval) {
            shown = lighting
            shown.weather = weatherChange?.weather(at: start) ?? .clear
            // Decision 1285: the ground wets and dries, the snow settles and
            // melts, the depth map changes hands and the trees' sway eases, by
            // the frame's clock and the game's (still while it is paused).
            let stillTrees = reduceMotion || UIAccessibility.isReduceMotionEnabled
            // Decision 1400: on a clear night only with a raised deck where the map would look.
            let nightOverhead = Map3DRoadPresentation.wantsNightOverhead(lights: shown.lights, sunStrength: Map3DSunShadow.strength(shown)) { raisedDeckInShelterView() }
            // Decision 2419 & 2582: Rovaniemi's map is not dimmed as far by night while snow lies on the ground (Oct–May).
            surfaceWeather.liesUnderSnow = signalClock.map { Map3DSnowGround.hasSnow(region: $0.region, gameSecond: $0.second) } ?? false
            surfaceWeather.advance(to: start, rain: rain, gameSecond: signalClock?.second, paused: signalClock?.paused ?? framePacingPaused,
                                   reduceMotion: stillTrees, drawnLooksDown: sunDrawn.map { Map3DShelter.looksDown($0) }, nightOverhead: nightOverhead)
            Map3DFoliage.updateTable(&foliageRows, wind: surfaceWeather.wind.shown * rain.wind, seconds: start,
                                     season: Map3DSeason(gameSecond: signalClock?.second ?? 0),
                                     region: signalClock?.region ?? .taiwan, snow: rain.snow)
            let sky = shown.background
            clearColor = MTLClearColor(red: Double(sky.x), green: Double(sky.y), blue: Double(sky.z), alpha: 1)
            // Decision 333: the trains first, so the camera following one
            // looks at where it is this frame.
            var frame = trains?(camera.eye, level?.reach ?? .standard)
            // Resolve once per opening model, before night panes are split.
            // On allocation failure the closed model keeps its ordinary panes.
            if let models, frame?.hasOpenDoors == true {
                for i in frame!.instances.indices where frame!.instances[i].doorOpening > 0.001 {
                    let index = frame!.instances[i].model
                    if drawFrame.doorBuffers[index] == nil {
                        drawFrame.doorBuffers[index] = models.buffers.doorBuffer(index)
                        if drawFrame.doorBuffers[index] == nil {
                            frame!.instances[i].doorOpening = 0
                            frame!.instances[i].doorSides = []
                        }
                    }
                }
            }
            // Decision 449: their lamps and windows as the city's lights come on.
            if let pack = models?.pack, frame != nil { Map3DTrainLights.add(to: &frame!, pack: pack, lights: shown.lights) }
            moveCamera(heads: frame?.heads ?? [], at: start)
            // Decision 1340: the trackside camera, from its spot by the track.
            if following == nil, let steerCamera, let drawn = frame {
                flying = nil
                camera = steerCamera(drawn, camera, start)
            }
            easeFramingShift(at: start)
            updateIdleFramePacing(at: start)
            onCamera?(camera, start)
            // Decision 394: deep in a tunnel, the cab sees nothing on the
            // ground, so none of it is drawn (nor let go: it is all there the
            // frame it is seen again).
            // A local copy of the subject, not `following?.train` in the
            // closure (Xcode 26.6 Release optimizer crash, see moveCamera).
            let followedSubject = following?.subject
            let followedTrain: TrainID? = if case .train(let id)? = followedSubject { id } else { nil }
            underground.update(view: following?.view, head: frame?.heads.first(where: { $0.train == followedTrain }), flying: flying != nil,
                               camera: camera, openings: openings)
            let below = underground.isUnderground
            let camera = camera
            // Decision 1186 (`TRAIN-SIM-3D-CAB`): when the cab interior is active in `.cab` mode,
            // keep world geometry and rain streaks inside `[0.0, 0.990]` so `[0.991, 1.0]` remains
            // dedicated to the close-range cab, windshield glass and animated wipers.
            // Decision 1966: not round an eye low over the rails, which would
            // look out from inside the desk.
            let cabVariant: Map3DCabVariant? = (showsCabInterior && following?.view == .cab && following?.standsLow != true && (flying == nil || camera.tilt > 1.35))
                ? followedCabVariant : nil
            let matrix = cabVariant != nil
                ? camera.scaledProjection(depthScale: Map3DCabViewMode.worldDepthScale) * camera.view
                : camera.viewProjection
            // Decision 357: the sun's shadow map, drawn again when it is out
            // of date (before the frame's own pass, in the same command buffer).
            let sunRegion: (drawn: Map3DSunShadow.Region?, redraw: Map3DSunShadow.Region?) = below ? (nil, nil) : wantedSunRegion(at: start)
            // Decision 1233: drawn counted from the eye; `matrix` above stays
            // the scene's own, for what this frame works out here (what is in
            // view, what is seen through).
            // Decision 2357: the far plane out to the skyline's landmarks while
            // one may be in view; `camera`'s own stays for all else.
            let skylineCamera = below ? nil : skylineCamera(camera)
            // Decision 2365: and to the mountains, in a frame that draws them.
            let mountainsDrawn = below ? nil : mountainsDrawn(by: camera, at: start)
            var reaching = skylineCamera ?? camera
            if mountainsDrawn != nil { reaching.ringReach = Float(Map3DHorizonRings.farPlane) }
            let relative = reaching.relative(depthScale: cabVariant != nil ? Map3DCabViewMode.worldDepthScale : nil)
            let uniforms = uniformValues(relative, seconds: start, sun: sunRegion.drawn, skyline: below ? 0 : skylineVisibility)
            drawFrame.stillTrees = stillTrees
            drawFrame.frame = frame
            drawFrame.followedSubject = followedSubject
            drawFrame.below = below
            drawFrame.camera = camera
            drawFrame.cabVariant = cabVariant
            drawFrame.matrix = matrix
            drawFrame.sunRegion = sunRegion
            drawFrame.skylineCamera = skylineCamera
            drawFrame.mountainsDrawn = mountainsDrawn
            drawFrame.uniforms = uniforms
        }

        @inline(never) func updateChunkDetail(_ index: Int, camera: Map3DCamera) -> Map3DSceneBudget.Share? {
            let shareWas = chunks[index].shareWas
            chunks[index].shareWas = nil
            chunks[index].share = .whole
            // Decision 238: in full near the camera, whether in view or not,
            // so the margin holds.
            chunks[index].detailed = !chunks[index].coarse
                && camera.wantsDetail(minimum: chunks[index].minimum, maximum: chunks[index].maximum, wasDetailed: chunks[index].detailed)
            // Decision 267: and its closest detail, only close up; decision
            // 380: a coarse chunk's too, which holds only the overhead line.
            // Decision 1437: or its kit layouts, drawn with it.
            chunks[index].closeUp = (chunks[index].close != nil || chunks[index].cityKits != nil)
                && camera.drawsClose(minimum: chunks[index].minimum, maximum: chunks[index].maximum, detailed: chunks[index].detailed,
                                     coarse: chunks[index].coarse, wasClose: chunks[index].closeUp)
            chunks[index].walksClose = camera.drawsClose(minimum: chunks[index].minimum, maximum: chunks[index].maximum,
                                                         detailed: chunks[index].detailed, coarse: false, wasClose: chunks[index].walksClose)
            return shareWas
        }

        @inline(never) func updateChunkFacades(_ index: Int, camera: Map3DCamera, at start: CFTimeInterval, facadeUploads: inout Int) {
            // Decision 610: and the real buildings' street fronts, made into
            // buffers the first time.
            let frontsWereUp = chunks[index].frontsUp
            chunks[index].frontsUp = drawsFacades && !chunks[index].facadeMesh.isEmpty
                && camera.drawsClose(minimum: chunks[index].minimum, maximum: chunks[index].maximum, detailed: chunks[index].detailed,
                                     coarse: chunks[index].coarse, wasClose: chunks[index].frontsUp)
            // Decision 661 (review L13-6): a chunk leaving the close-up
            // lets go of its street fronts' buffers, as decision 610 meant
            // ("let go when not drawn"): kept, every chunk once close in a
            // dense city held them (up to some 0.9 MB each). The close-up's
            // own margin keeps a chunk at its edge from letting go and
            // making them again frame after frame.
            if frontsWereUp, !chunks[index].frontsUp {
                if let facade = chunks[index].facade {
                    retiredBuffers.append(facade.vertices)
                    retiredBuffers.append(facade.indices)
                }
                chunks[index].facade = nil
            }
            if let revealedAt = chunks[index].revealedAt, start - revealedAt >= Map3DChunkReveal.duration {
                chunks[index].revealedAt = nil
            }
            // Decision 610 續 (review L12-2): at most a few a frame, so a
            // city's close-up opening (or the frame after a memory
            // warning) does not copy them all in one frame; the rest show
            // in the frames after.
            if chunks[index].frontsUp, chunks[index].facade == nil, facadeUploads < Map3DRealFacade.uploadsAFrame,
               let device, let facade = Self.makeIndexedMesh(chunks[index].facadeMesh, device: device) {
                chunks[index].facade = facade
                facadeUploads += 1
            }
        }

        @inline(never) func recordVisibleChunk(_ index: Int, camera: Map3DCamera, matrix: Map3DMatrix, shareWas: Map3DSceneBudget.Share?) {
            if Map3DCamera.sees(minimum: chunks[index].minimum, maximum: chunks[index].maximum, through: matrix) {
                // Decisions 709 and 1244: what it draws from afar, by how
                // small this camera shows it, held at a step. A chunk out
                // of view keeps the level it had (the sun's map draws it
                // at that).
                chunks[index].farLevel = Map3DFarDetail.level(
                    distance: Map3DFarDetail.distance(minimum: chunks[index].minimum, maximum: chunks[index].maximum, from: camera),
                    was: chunks[index].farLevel)
                scratch.visible.append(DrawnChunk(
                    at: index, column: chunks[index].column, row: chunks[index].row, holdsSkyline: chunks[index].holdsSkyline,
                    walksClose: chunks[index].walksClose, farLevel: chunks[index].farLevel, shareWas: shareWas,
                    detailed: chunks[index].detailed, closeUp: chunks[index].closeUp, frontsUp: chunks[index].frontsUp))
            }
        }

        @inline(never) func cullAndBudgetChunks(at start: CFTimeInterval) {
            let camera = drawFrame.camera
            let matrix = drawFrame.matrix
            var facadeUploads = 0
            for index in chunks.indices {
                let shareWas = updateChunkDetail(index, camera: camera)
                updateChunkFacades(index, camera: camera, at: start, facadeUploads: &facadeUploads)
                recordVisibleChunk(index, camera: camera, matrix: matrix, shareWas: shareWas)
            }
            // Decision 711: the still scene within its budget, shared out from
        // the chunk nearest what the camera looks at: past it, a chunk is
        // drawn simplified, then as its ground alone, then not at all. The
        // sun's map draws them the same.
        for place in scratch.visible.indices {
            let key = Map3DStreaming.Key(column: scratch.visible[place].column, row: scratch.visible[place].row)
            scratch.nearestFirst.append((place, Map3DStreaming.distance(of: key, to: camera.target)))
        }
        scratch.nearestFirst.sort { $0.distance < $1.distance }
        for entry in scratch.nearestFirst {
            let at = scratch.visible[entry.place].at
            scratch.costs.append(chunks[at].cost(pack: models?.pack, level: chunks[at].farLevel, distance: camera.distance, quality: quality))
            scratch.sharesWere.append(scratch.visible[entry.place].shareWas)
        }
        let shares = Map3DSceneBudget.shares(of: scratch.costs, within: Map3DSceneBudget.triangles(tier: level?.tier), were: scratch.sharesWere)
        // Decision 1244: the still scene's part of this frame, for the
        // debug numbers and the frame time record.
        let sceneTriangles = Map3DSceneBudget.triangles(of: scratch.costs, shares: shares)
        for (entry, share) in zip(scratch.nearestFirst, shares) {
            let at = scratch.visible[entry.place].at
            chunks[at].shareWas = share
            guard share != .whole else { continue }
            scratch.visible[entry.place].share = share
            scratch.visible[entry.place].detailed = false
            scratch.visible[entry.place].closeUp = false
            scratch.visible[entry.place].frontsUp = false
            chunks[at].share = share
            chunks[at].detailed = false
        }
        // Phase 2b: reuse nearestFirst for front-to-back opaque chunk & farBoxes
        // submission (maximizing Early-Z / HSR / LRZ), while keeping `visible`
        // in stable chunk order so `propBatch` retains its buffer cache hits.
        for entry in scratch.nearestFirst where scratch.visible[entry.place].share != .nothing {
            scratch.visibleNearest.append(scratch.visible[entry.place])
        }
        if shares.contains(.nothing) { scratch.visible.removeAll { $0.share == .nothing } }
        // Decision 2357: the skyline's landmarks no chunk of this frame draws.
        drawFrame.sceneTriangles = sceneTriangles
        drawFrame.skyline = drawFrame.skylineCamera.map { skylineDrawn(by: $0, beside: visibleNearest) } ?? []
        trainHeads?(drawFrame.frame?.heads ?? [], camera)
        // Decision 342: the cars the city in front of is seen through.
        // Supplement: and the cabin followed, as one point. 續 2: following,
        // only the followed train's cars.
        drawFrame.seeThrough = Map3DSeeThrough(eye: camera.eye, cars: drawFrame.frame?.carsSeenThrough(following: following?.subject) ?? [], matrix: matrix,
                                               followed: followedSeeThrough)
        }

        @inline(never) func gatherMovingAndEffects(at start: CFTimeInterval) -> Bool {
            let camera = drawFrame.camera
            let below = drawFrame.below
            let stillTrees = drawFrame.stillTrees
            let frame = drawFrame.frame
            let followedSubject = drawFrame.followedSubject
        // Decision 230: the cars near the eye, one draw call a model, every
        // car of it an instance.
        if let instances = frame?.instances, !instances.isEmpty, models != nil {
            // Decision 795 + Decision 1214 (PR 2A): batch cars strictly by
            // `(model, livery)`; line paint customisation runs per-instance on
            // the GPU via `paintLUT` so N liveries merge into 1 draw call.
            if frame?.hasOpenDoors == true {
                for car in instances {
                    if car.doorOpening > 0.001 { scratch.openCars.append(car) } else { scratch.cars.append(car) }
                }
                Map3DInstance.sortByModelAndLivery(&scratch.openCars)
            } else {
                scratch.cars.append(contentsOf: instances)
            }
            Map3DInstance.sortByModelAndLivery(&scratch.cars)
        }
        // Decision 259: the people and vehicles near the target.
        // Decision 417: in what the trains leave of the budget.
        // Decision 1208: halve decorative street crowds at 60× and above.
        var budget = Map3DMotionBudget(tier: level?.tier, step: level?.streets ?? .full,
                                       trainTriangles: frame?.triangles(in: models?.pack) ?? 0,
                                       simulationSpeed: simulationSpeed)
        // Decision 445: and the pedestrian signals close up, while the
        // streets' people are drawn.
        let drawsWalks = !below && budget.drawsPedestrianSignals
        if drawsWalks, let walkModels, let pack = models?.pack {
            budget.signalTriangles = scratch.visible.reduce(0) { sum, chunk in
                chunk.detailed && chunk.walksClose ? sum + (chunks[chunk.at].props.map { walkModels.triangles($0.runs, in: pack) } ?? 0) : sum
            }
        }
        let life = below ? nil : streetLife?(camera, shown.lights, budget)
        drawFrame.lifePeople = life?.people ?? 0
        drawFrame.lifeVehicles = life?.vehicles ?? 0
        if let instances = life?.instances, !instances.isEmpty, models != nil {
            scratch.life.append(contentsOf: instances)
            scratch.life.sort { $0.model < $1.model }
            scratch.life.removeLast(max(0, scratch.life.count - Self.lifeCapacity))
        }
        if let instances = life?.waveB1Vehicles, !instances.isEmpty, models != nil {
            scratch.waveB1.append(contentsOf: instances)
            scratch.waveB1.sort { $0.model < $1.model }
            scratch.waveB1.removeLast(max(0, scratch.waveB1.count - Self.lifeCapacity))
            for instance in scratch.waveB1 { _ = waveB1VehiclePrototype(instance.model) }
        }
        // Build one globally sorted scene-space glass batch for the selected
        // native model instances. Ordinary model packs fill no batch.
        var glassVertices: [Map3DVertex] = []
        if !transparentGlass.isEmpty, glassDrawing != nil {
            glassVertices = transparentGlass.vertices(instances: scratch.cars + scratch.life, eye: camera.eye, toward: camera.target)
        }
        // Decision 608, second continuation: this frame's buffers are the
        // next of three sets, once the GPU is done with it, none made anew
        // unless a set is too small for this frame.
        let boxMesh = frame.flatMap { $0.boxes.isEmpty ? nil : $0.boxes }
        let shadowMesh = frame.flatMap { $0.shadows.isEmpty ? nil : $0.shadows }
        // Decision 617: the glows round the trains' lamps, placed this frame.
        let glows = glowsNow
        // Decision 702: and the aircraft's lamps.
        let trainGlowFloats = glows && models != nil && frame != nil
            ? (Map3DGlow.trainSpots(of: frame!, pack: models!.pack,
                                    festive: Map3DChristmasLivery.twinkle(seconds: CACurrentMediaTime(), reduceMotion: reduceMotion))
                + frame!.lamps).flatMap(\.floats) : []
        // Decision 1189: cross-platform steam exhaust puffs placed this frame.
        let steamPuffFloats = !below && steamPuffDrawing != nil ? (frame?.steamPuffs.flatMap(\.floats) ?? []) : []
        // Decision 2013: the New Year's fireworks this frame, over the lit
        // night only; not in the clay overview. Decision 2173: the opening's
        // ten seconds of them by day too.
        let fireworkFloats = !below && !stillTrees && !showsClayOverview && fireworkDrawing != nil
            ? (fireworks?(camera, shown, Map3DNewYearFireworks.isLight(ride: ride.tier, tier: level?.tier, fewerPixels: drawsFewerPixels)) ?? []) : []
        // Decision 2375: the trains' signs nearest the camera as it now stands,
        // but for the ends of the train whose cab this is.
        // Their new dots are written at once: a frame may yet end undrawn.
        var boards = Map3DTrainBoardDrawing.Frame(), boardDots: MTLTexture?
        if trainBoardPipeline != nil, let frame, !frame.boardCars.isEmpty, let near = trainBoards?(frame) {
            boards = trainBoardDrawing.frame(near, eye: camera.eye, view: following?.view, following: followedSubject, seconds: start,
                                             lights: shown.lights, reduceMotion: stillTrees)
            if !boards.signs.isEmpty { boardDots = trainBoardPicture(writing: boards.uploads) }
        }
        // Decision 672: seeing underground, over the map only; the cars in
        // the tunnels this frame.
        let drawsXRay = xrayDrawing != nil && Map3DXRay.draws(switchOn: xray != nil, following: following != nil)
        var xrayCarMesh: Map3DMesh?
        if drawsXRay, let buried = frame?.buried, !buried.isEmpty {
            var mesh = Map3DMesh()
            Map3DXRay.addCars(buried, to: &mesh)
            xrayCarMesh = mesh.isEmpty ? nil : mesh
        }
        drawFrame.glassVertices = glassVertices
        drawFrame.boxMesh = boxMesh
        drawFrame.shadowMesh = shadowMesh
        drawFrame.glows = glows
        drawFrame.trainGlowFloats = trainGlowFloats
        drawFrame.steamPuffFloats = steamPuffFloats
        drawFrame.fireworkFloats = fireworkFloats
        drawFrame.boards = boards
        drawFrame.boardDots = boardDots
        drawFrame.drawsXRay = drawsXRay
        drawFrame.xrayCarMesh = xrayCarMesh
        return drawsWalks
        }

        @inline(never) func gatherChunkBatches(at start: CFTimeInterval, drawsWalks: Bool) {
            let camera = drawFrame.camera
            let below = drawFrame.below
            let sunRegion = drawFrame.sunRegion
            guard let seeThrough = drawFrame.seeThrough else { return }
        // Decision 1212: pre-plan cross-chunk batches (farBoxes, propBatch, signs)
        // and dynamic shadow visibility before taking a ring slot so `fills`
        // guarantees `frameBuffers.advance()` whenever any slot buffer is used.
        for chunk in visibleNearest {
            let at = chunk.at
            let afar = chunks[at].farLevels[chunk.farLevel]
            let seen = !below && seeThrough.cuts(column: chunk.column, row: chunk.row, tops: chunks[at].cityTops)
            let reveal: Float = chunks[at].revealedAt.map { Map3DChunkReveal.factor(elapsed: start - $0, reduceMotion: reduceMotion) } ?? 1
            scratch.visibleNearestMeta.append((seen, reveal))
            if !below, !chunk.detailed, chunk.share < .ground, let boxes = chunks[at].farBoxes, afar.boxes > 0 {
                let source = scratch.farBoxSources.count
                scratch.farBoxSources.append(boxes.instances)
                scratch.farBoxes.append(Map3DFarBoxBatch.Entry(source: source, count: afar.boxes, triangles: afar.boxTriangles,
                                                               seen: seen, reveal: reveal))
            }
            // Decision 1418: the tree clumps, in the same batches; never in the sun's.
            if !below, let boxes = chunks[at].farBoxes,
               let canopy = Map3DFarCanopy.entry(source: scratch.farBoxSources.count, counts: afar, detailed: chunk.detailed, share: chunk.share,
                                                 seen: seen, reveal: reveal, quality: quality) {
                scratch.farBoxSources.append(boxes.instances)
                scratch.farBoxes.append(canopy)
            }
            // Decision 1989: the landmarks made of a shared mesh, solid, seen
            // through or being revealed as their chunk's city is.
            if !below, chunk.detailed || chunk.share < .ground {
                gatherLandmarks(at: at, near: chunk.detailed, seen: seen, reveal: reveal, into: &scratch.landmarks)
            }
        }
        let farBoxPlan = Map3DFarBoxBatch.mainPlan(farBoxes, allowsReveal: boxRevealPipeline != nil)
        let landmarkPlan = Map3DLandmarkBatch(scratch.landmarks.entries, seesThrough: landmarkSeeThroughPipeline != nil,
                                              reveals: landmarkRevealPipeline != nil)

        walkPace.advance(to: start, clock: signalClock, reduceMotion: reduceMotion)
        if let models, !below {
            let leftOut = Map3DProp.modelsLeftOut(quality, in: models.pack)
            for chunk in scratch.visible where chunk.detailed {
                guard let props = chunks[chunk.at].props else { continue }
                let chunkDistance = Map3DStreaming.distance(of: Map3DStreaming.Key(column: chunk.column, row: chunk.row), to: camera.eye)
                let source = scratch.propSources.count
                var used = false
                for run in props.runs where run.model < models.buffers.count && !leftOut.contains(run.model) {
                    let drawn: Int
                    if let walkModels, walkModels.places(run.model) {
                        // Decision 445: a pedestrian signal only close up,
                        // its face and countdown as the clock shows (a
                        // blank digit not at all).
                        guard drawsWalks, chunk.walksClose,
                              let shown = walkModels.model(run.model, group: run.group, clock: signalClock, time: start, pace: walkPace,
                                                                reduceMotion: reduceMotion)
                        else { continue }
                        drawn = shown
                    } else {
                        drawn = signalModels?.model(run.model, group: run.group, clock: signalClock) ?? run.model
                    }
                    // Track 4b + decision 1204: skip sub-pixel small/medium street props beyond their LOD
                    // reach and swap detailed studio species trees/shrubs to closed low-poly far LODs at range.
                    var drawnModel = drawn
                    if let propLOD {
                        guard let lod = propLOD.drawn(model: drawn, chunkDistance: chunkDistance, tier: ride.tier) else { continue }
                        drawnModel = lod
                    }
                    guard drawnModel < models.buffers.count, models.buffers[drawnModel] != nil else { continue }
                    scratch.propRuns.append(Map3DPropBatch.Run(source: source, model: drawnModel, first: run.first, count: run.count))
                    used = true
                }
                if used { scratch.propSources.append(props.instances) }
            }
        }
        // Decision 1437: the kit layouts of every chunk close up, a draw a
        // prototype (its buffers made the first time one is drawn).
        if !below {
            for chunk in scratch.visible where chunk.closeUp {
                guard let kits = chunks[chunk.at].cityKits else { continue }
                let source = scratch.kitSources.count
                var used = false
                for run in kits.runs where cityKitPrototype(run.prototype) != nil {
                    scratch.kitRuns.append(Map3DPropBatch.Run(source: source, model: run.prototype, first: run.first, count: run.count))
                    used = true
                }
                if used { scratch.kitSources.append(kits.instances) }
            }
        }

        if !below, signDrawing != nil {
            for chunk in scratch.visible where chunk.detailed {
                guard let signs = chunks[chunk.at].signs, signs.count > 0 else { continue }
                let source = scratch.signSources.count
                scratch.signSources.append(signs.instances)
                scratch.signs.append(Map3DSignBatch.Entry(source: source, count: signs.count))
            }
        }
        let signPlan = Map3DSignBatch.Plan(scratch.signs)

        let hasDarkShadowsActive = Map3DSunShadow.blobStrength(shown, drawn: sunRegion.drawn != nil) > 0
        let hasLightPoolsActive = shown.lights > 0
        let drawsDynamicShadows = drawFrame.shadowMesh.map {
            Map3DShadowKinds(mesh: $0).draws(darkShadowsActive: hasDarkShadowsActive, lightPoolsActive: hasLightPoolsActive)
        } ?? false

        let hasMainFarBoxBatch = !farBoxPlan.solid.isEmpty || !farBoxPlan.seeThrough.isEmpty
        let fills = drawFrame.boxMesh != nil || drawsDynamicShadows || !scratch.cars.isEmpty || !scratch.life.isEmpty || !drawFrame.glassVertices.isEmpty
            || !drawFrame.trainGlowFloats.isEmpty || !drawFrame.steamPuffFloats.isEmpty || !drawFrame.fireworkFloats.isEmpty || drawFrame.xrayCarMesh != nil
            || sunRegion.redraw != nil || !scratch.propRuns.isEmpty || hasMainFarBoxBatch || !signPlan.isEmpty || !scratch.kitRuns.isEmpty
            || !landmarkPlan.draws.isEmpty
        drawFrame.farBoxPlan = farBoxPlan
        drawFrame.landmarkPlan = landmarkPlan
        drawFrame.signPlan = signPlan
        drawFrame.hasDarkShadowsActive = hasDarkShadowsActive
        drawFrame.hasLightPoolsActive = hasLightPoolsActive
        drawFrame.drawsDynamicShadows = drawsDynamicShadows
        drawFrame.fills = fills
        }

        @inline(never) func fillFrameBuffers() {
            let fills = drawFrame.fills
            let boxMesh = drawFrame.boxMesh
            let drawsDynamicShadows = drawFrame.drawsDynamicShadows
            let shadowMesh = drawFrame.shadowMesh
            let xrayCarMesh = drawFrame.xrayCarMesh
            guard let farBoxPlan = drawFrame.farBoxPlan, let landmarkPlan = drawFrame.landmarkPlan, let signPlan = drawFrame.signPlan else { return }
        if fills {
            let waiting = CACurrentMediaTime()
            frameInFlight.wait()
            drawFrame.waited += CACurrentMediaTime() - waiting
            frameBuffers.advance()
        }
        var trainBoxes: (mesh: IndexedMesh, triangles: Int)?
        // Drawn under the chunks' pipeline, so laid out as they are
        // (decision 2302), but its vertices not looked through for doubles.
        if let boxMesh, !boxMesh.isEmpty, let device {
            let mesh = Map3DCompactMesh(boxMesh, welding: false)
            if let vertices = frameBuffers.buffer(.boxVertices, bytes: mesh.vertexBytes,
                                                  make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
                mesh.writeVertices(to: vertices.contents())
                let short = mesh.usesUInt16Indices
                if let indices = short ? fill(.boxIndices, Map3DPackedVertex.packUInt16Indices(mesh.indices)) : fill(.boxIndices, mesh.indices) {
                    trainBoxes = (IndexedMesh(vertices: vertices, placesOffset: mesh.placesOffset, indices: indices, indexCount: mesh.indices.count,
                                              indexType: short ? .uint16 : .uint32), boxMesh.triangleCount)
                }
            }
        }
        var trainShadows: (mesh: IndexedMesh, triangles: Int)?
        if drawsDynamicShadows, let mesh = shadowMesh, let vertices = fill(.shadowVertices, mesh.vertices) {
            if Map3DPackedVertex.canUseUInt16Indices(vertexCount: mesh.vertices.count),
               let indices = fill(.shadowIndices, Map3DPackedVertex.packUInt16Indices(mesh.indices)) {
                trainShadows = (IndexedMesh(vertices: vertices, indices: indices, indexCount: mesh.indices.count, indexType: .uint16), mesh.triangleCount)
            } else if let indices = fill(.shadowIndices, mesh.indices) {
                trainShadows = (IndexedMesh(vertices: vertices, indices: indices, indexCount: mesh.indices.count, indexType: .uint32), mesh.triangleCount)
            }
        }
        var farBoxSolidBuffer: MTLBuffer?
        if !farBoxPlan.solid.isEmpty, let device,
           let buffer = frameBuffers.buffer(.farBoxSolid, bytes: farBoxPlan.solid.byteCount,
                                            make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
            Self.copyFarBoxGroup(farBoxPlan.solid, from: scratch.farBoxSources, into: buffer)
            farBoxSolidBuffer = buffer
        }
        var farBoxSeeThroughBuffer: MTLBuffer?
        if !farBoxPlan.seeThrough.isEmpty, let device,
           let buffer = frameBuffers.buffer(.farBoxSeeThrough, bytes: farBoxPlan.seeThrough.byteCount,
                                            make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
            Self.copyFarBoxGroup(farBoxPlan.seeThrough, from: scratch.farBoxSources, into: buffer)
            farBoxSeeThroughBuffer = buffer
        }
        var signBatchBuffer: MTLBuffer?
        if !signPlan.isEmpty, let device,
           let buffer = frameBuffers.buffer(.signBatch, bytes: signPlan.byteCount,
                                            make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
            Self.copySignPlan(signPlan, from: scratch.signSources, into: buffer)
            signBatchBuffer = buffer
        }
        var activePropBatch: (batch: Map3DPropBatch, buffer: MTLBuffer)?
        if fills, let slot = frameBuffers.current {
            scratch.sourceIDs.removeAll(keepingCapacity: true)
            for source in scratch.propSources { scratch.sourceIDs.append(ObjectIdentifier(source)) }
            if let batch = propBatchCache.batch(for: scratch.propRuns, sourceIDs: scratch.sourceIDs, slot: slot), let device,
               let buffer = frameBuffers.buffer(.propBatch, bytes: batch.instanceCount * Self.instanceStride,
                                                make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
                let generation = frameBuffers.generation(.propBatch)
                if propBatchCache.needsCopy(slot: slot, runs: scratch.propRuns, sourceIDs: scratch.sourceIDs, generation: generation) {
                    Self.copyPropBatch(batch, from: scratch.propSources, into: buffer)
                    propBatchCache.record(slot: slot, runs: scratch.propRuns, sourceIDs: scratch.sourceIDs, batch: batch, generation: generation)
                    propBatchSources[slot] = scratch.propSources
                }
                activePropBatch = (batch, buffer)
            } else {
                propBatchCache.clear(slot: slot)
                propBatchSources[slot] = []
            }
        }
        // Decision 1437: the kit layouts' instances, merged as the street
        // furniture's (decision 1212's ring cache).
        var activeKitBatch: (batch: Map3DPropBatch, buffer: MTLBuffer)?
        if fills, let slot = frameBuffers.current {
            scratch.sourceIDs.removeAll(keepingCapacity: true)
            for source in scratch.kitSources { scratch.sourceIDs.append(ObjectIdentifier(source)) }
            if let batch = cityKitBatchCache.batch(for: scratch.kitRuns, sourceIDs: scratch.sourceIDs, slot: slot), let device,
               let buffer = frameBuffers.buffer(.cityKitBatch, bytes: batch.instanceCount * Self.instanceStride,
                                                make: { device.makeBuffer(length: $0, options: .storageModeShared) }) {
                let generation = frameBuffers.generation(.cityKitBatch)
                if cityKitBatchCache.needsCopy(slot: slot, runs: scratch.kitRuns, sourceIDs: scratch.sourceIDs, generation: generation) {
                    Self.copyPropBatch(batch, from: scratch.kitSources, into: buffer)
                    cityKitBatchCache.record(slot: slot, runs: scratch.kitRuns, sourceIDs: scratch.sourceIDs, batch: batch, generation: generation)
                    cityKitBatchSources[slot] = scratch.kitSources
                }
                activeKitBatch = (batch, buffer)
            } else {
                cityKitBatchCache.clear(slot: slot)
                cityKitBatchSources[slot] = []
            }
        }
        var landmarkInstances: MTLBuffer?
        if !landmarkPlan.draws.isEmpty { landmarkInstances = landmarkBuffer(.landmarkBatch, landmarkPlan, from: scratch.landmarks.sources) }
        var xrayCars: (vertices: MTLBuffer, indices: MTLBuffer, indexCount: Int)?
        if let mesh = xrayCarMesh, let vertices = fill(.xrayVertices, mesh.vertices), let indices = fill(.xrayIndices, mesh.indices) {
            xrayCars = (vertices, indices, mesh.indices.count)
        }
        let cars = fill(.cars, Map3DPackedInstance.pack(scratch.cars, paintLUT: paintLUT, in: models?.pack))
        let lifeDraw = fill(.life, Map3DPackedInstance.pack(scratch.life, paintLUT: paintLUT, in: models?.pack))
        let waveB1Draw = fill(.waveB1Vehicles, Map3DPackedInstance.pack(scratch.waveB1))
        var glassBuffer: (buffer: MTLBuffer, vertices: Int)?
        if let buffer = fill(.glass, drawFrame.glassVertices) { glassBuffer = (buffer, drawFrame.glassVertices.count) }
        let trainGlows = fill(.glows, drawFrame.trainGlowFloats)
        let steamPuffsBuffer = fill(.steamPuffs, drawFrame.steamPuffFloats)
        let fireworksBuffer = fill(.fireworks, drawFrame.fireworkFloats)
        drawFrame.trainBoxes = trainBoxes
        drawFrame.trainShadows = trainShadows
        drawFrame.farBoxSolidBuffer = farBoxSolidBuffer
        drawFrame.farBoxSeeThroughBuffer = farBoxSeeThroughBuffer
        drawFrame.signBatchBuffer = signBatchBuffer
        drawFrame.activePropBatch = activePropBatch
        drawFrame.activeKitBatch = activeKitBatch
        drawFrame.landmarkInstances = landmarkInstances
        drawFrame.xrayCars = xrayCars
        drawFrame.cars = cars
        drawFrame.lifeDraw = lifeDraw
        drawFrame.waveB1Draw = waveB1Draw
        drawFrame.glassBuffer = glassBuffer
        drawFrame.trainGlows = trainGlows
        drawFrame.steamPuffsBuffer = steamPuffsBuffer
        drawFrame.fireworksBuffer = fireworksBuffer
        }

        @inline(never) func encodeChunksAndLandmarks(_ encoder: MTLRenderCommandEncoder) {
            let sunRegion = drawFrame.sunRegion
            let uniforms = drawFrame.uniforms
            let below = drawFrame.below
            let camera = drawFrame.camera
            let skyline = drawFrame.skyline
            let landmarkInstances = drawFrame.landmarkInstances
            guard let seeThrough = drawFrame.seeThrough, let landmarkPlan = drawFrame.landmarkPlan else { return }
            var drawCalls = 0, triangles = 0
        let activeChunkPipeline: MTLRenderPipelineState
        // Decision 1989: and the same fragment stage behind the instanced
        // vertex stage, for the landmarks drawn as instances.
        let activeLandmarkPipeline: MTLRenderPipelineState
        if sunRegion.drawn == nil {
            activeChunkPipeline = sunPlan == nil ? specialized.chunkNoShadowLite : specialized.chunkNoShadow
            activeLandmarkPipeline = sunPlan == nil ? specialized.streetLifeLite : specialized.trainHeroNoShadow
        } else if sunPlan?.taps == 1 {
            activeChunkPipeline = specialized.chunkFull1Tap
            activeLandmarkPipeline = landmarkOneTapPipeline ?? specialized.trainHero
        } else {
            activeChunkPipeline = specialized.chunkFull
            activeLandmarkPipeline = specialized.trainHero
        }
        let activeBoxPipeline = sunRegion.drawn != nil ? specialized.farBoxShadow : specialized.farBoxNoShadow
        drawFrame.activeChunkPipeline = activeChunkPipeline
        drawFrame.activeLandmarkPipeline = activeLandmarkPipeline
        drawFrame.activeBoxPipeline = activeBoxPipeline
        encoder.setRenderPipelineState(activeChunkPipeline)
        encoder.setDepthStencilState(depthState)
        // Phase 2b: Metal defaults to .clockwise; Map3D geometry (including all
        // 5 faces of Map3DBoxInstance) is outward counter-clockwise.
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.none)
        encoder.setFragmentTexture(surfaces, index: 0)
        encoder.setFragmentTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)
        uniforms.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            encoder.setVertexBytes(base, length: bytes.count, index: 1)
            encoder.setFragmentBytes(base, length: bytes.count, index: 1)
        }
        if !seeThrough.cars.isEmpty {
            seeThrough.floats(samples: sampleCount).withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setFragmentBytes(base, length: bytes.count, index: 2)
            }
        }
        // Decision 1651 (`YEO-4`): when Clay Overview Mode is active, station
        // buildings (`ownColourNear` / `ownColourFar`) temporarily clear the
        // fragment `clayOverview` row so station halls remain vivid alongside
        // tracks, trains, platforms and water. Zero overhead when off.
        let clayActive = showsClayOverview && clayOverviewConfig.strength > 0
        var clayFragmentPreserved = false
        func setFragmentClayPreserved(_ preserved: Bool) {
            guard preserved != clayFragmentPreserved else { return }
            clayFragmentPreserved = preserved
            if preserved {
                Map3DClayOverviewConfig.writeUniforms(into: &drawUniformScratch, base: uniforms, clayOverview: .zero)
                drawUniformScratch.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setFragmentBytes(base, length: bytes.count, index: 1)
                }
            } else {
                uniforms.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setFragmentBytes(base, length: bytes.count, index: 1)
                }
            }
        }
        func drawIndexedRange(vertices: MTLBuffer, placesOffset: Int, indices: MTLBuffer, indexType: MTLIndexType, indexStride: Int,
                              start: Int, count: Int, stationRange: Range<Int>) {
            guard count > 0 else { return }
            Self.bindVertices(vertices, placesOffset: placesOffset, to: encoder)
            let end = start + count
            guard clayActive, !stationRange.isEmpty else {
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: indexType, indexBuffer: indices,
                                              indexBufferOffset: start * indexStride)
                drawCalls += 1
                triangles += count / 3
                return
            }
            let keepStart = max(start, stationRange.lowerBound)
            let keepEnd = min(end, stationRange.upperBound)
            guard keepStart < keepEnd else {
                setFragmentClayPreserved(false)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: indexType, indexBuffer: indices,
                                              indexBufferOffset: start * indexStride)
                drawCalls += 1
                triangles += count / 3
                return
            }
            if start < keepStart {
                let beforeCount = keepStart - start
                setFragmentClayPreserved(false)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: beforeCount, indexType: indexType, indexBuffer: indices,
                                              indexBufferOffset: start * indexStride)
                drawCalls += 1
                triangles += beforeCount / 3
            }
            let stationCount = keepEnd - keepStart
            setFragmentClayPreserved(true)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: stationCount, indexType: indexType, indexBuffer: indices,
                                          indexBufferOffset: keepStart * indexStride)
            drawCalls += 1
            triangles += stationCount / 3
            if keepEnd < end {
                let afterCount = end - keepEnd
                setFragmentClayPreserved(false)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: afterCount, indexType: indexType, indexBuffer: indices,
                                              indexBufferOffset: keepEnd * indexStride)
                drawCalls += 1
                triangles += afterCount / 3
            }
        }
        // Decision 709: the farther the camera, the larger the smallest
        // thing a chunk drawn from afar draws (nothing left out up to
        // where chunks are drawn in full); decision 1244: each chunk by
        // how far it is from this camera (`Chunk.farLevel`).
        // A chunk's city past its ground and track (decision 342: seen
        // through, when a cone crosses it), its kit buildings' boxes and,
        // afar, its simplified city.
        func drawCity(_ chunk: DrawnChunk, afar: Map3DFarDetail.Counts, detailed: Bool, seen: Bool) {
            let at = chunk.at
            if detailed, seen, chunks[at].indexCount > chunks[at].baseIndexCount {
                let city = chunks[at].indexCount - chunks[at].baseIndexCount
                drawIndexedRange(vertices: chunks[at].vertices, placesOffset: chunks[at].placesOffset, indices: chunks[at].indices,
                                 indexType: chunks[at].indexType, indexStride: chunks[at].indexStride,
                                 start: chunks[at].baseIndexCount, count: city, stationRange: chunks[at].stationNearRange)
            }
            // The kit buildings' boxes, but not over their models close up.
            if detailed, !chunk.closeUp, let standIn = chunks[at].standIn {
                setFragmentClayPreserved(false)
                Self.bindVertices(standIn.vertices, placesOffset: standIn.placesOffset, to: encoder)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: standIn.indexCount, indexType: standIn.indexType,
                                              indexBuffer: standIn.indices, indexBufferOffset: 0)
                drawCalls += 1
                triangles += standIn.indexCount / 3
            }
            if !detailed, chunk.share < .ground, let far = chunks[at].far, afar.far > 0 {
                drawIndexedRange(vertices: far.vertices, placesOffset: far.placesOffset, indices: far.indices, indexType: far.indexType, indexStride: far.indexStride,
                                 start: 0, count: afar.far, stationRange: chunks[at].stationFarRange)
            }
        }
        // A chunk's shopfronts and balconies, with the pipeline set by the caller.
        func drawFacade(_ chunk: DrawnChunk) {
            guard chunk.frontsUp, let facade = chunks[chunk.at].facade else { return }
            setFragmentClayPreserved(false)
            Self.bindVertices(facade.vertices, placesOffset: facade.placesOffset, to: encoder)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: facade.indexCount, indexType: facade.indexType,
                                          indexBuffer: facade.indices, indexBufferOffset: 0)
            drawCalls += 1
            triangles += facade.indexCount / 3
        }
        var usingRevealPipeline = false
        var nearIndex = 0
        for chunk in visibleNearest {
            let at = chunk.at
            let meta = scratch.visibleNearestMeta[nearIndex]
            nearIndex += 1
            let afar = Map3DFarDetail.drawn(chunks[at].farLevels[chunk.farLevel], distance: camera.distance)
            // Decision 238: the city in full near the camera; afar, the
            // ground and track, then the city simplified.
            let detailed = chunk.detailed
            // Decision 342: a chunk a cone crosses draws its city apart,
            // seen through in front of the trains.
            let seen = meta.seen
            // Track 4b: smoothstep reveal for brand-new streamed chunks (0.28 s).
            let reveal = meta.reveal
            if reveal < 0.999, let revealPipeline {
                if !usingRevealPipeline {
                    encoder.setRenderPipelineState(revealPipeline)
                    usingRevealPipeline = true
                }
                var r = reveal
                encoder.setFragmentBytes(&r, length: MemoryLayout<Float>.stride, index: 3)
            } else if usingRevealPipeline {
                encoder.setRenderPipelineState(activeChunkPipeline)
                usingRevealPipeline = false
            }
            let range = detailed ? 0..<(!seen && !below ? chunks[at].indexCount : chunks[at].baseIndexCount) : afar.baseRange
            drawIndexedRange(vertices: chunks[at].vertices, placesOffset: chunks[at].placesOffset, indices: chunks[at].indices,
                             indexType: chunks[at].indexType, indexStride: chunks[at].indexStride,
                             start: range.lowerBound, count: range.count, stationRange: chunks[at].stationNearRange)
            // Decision 2348: from afar the ground whole, not cut round every
            // road: its own indices after the chunk's, in place of the first.
            if !detailed {
                drawIndexedRange(vertices: chunks[at].vertices, placesOffset: chunks[at].placesOffset, indices: chunks[at].indices,
                                 indexType: chunks[at].indexType, indexStride: chunks[at].indexStride,
                                 start: chunks[at].farGroundStart, count: afar.farGround, stationRange: 0..<0)
            }
            // Decision 394: under the ground, only its ground, track and
            // roads, where the tunnels are.
            if below { continue }
            // Decision 267's closest detail (the overhead line among it)
            // stays solid.
            if chunk.closeUp, let close = chunks[at].close {
                setFragmentClayPreserved(false)
                Self.bindVertices(close.vertices, placesOffset: close.placesOffset, to: encoder)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: close.indexCount, indexType: close.indexType,
                                              indexBuffer: close.indices, indexBufferOffset: 0)
                drawCalls += 1
                triangles += close.indexCount / 3
            }
            // Decision 2419: its shopfronts and balconies with their
            // buildings, solid here or seen through below.
            if !seen { drawFacade(chunk) }
            if seen { scratch.seenChunks.append((chunk, afar)) } else { drawCity(chunk, afar: afar, detailed: detailed, seen: false) }
        }
        if usingRevealPipeline {
            encoder.setRenderPipelineState(activeChunkPipeline)
        }
        // Map3D phone performance, step 3 (2026-12-03): the chunks a cone
        // crosses draw their city seen through after the loop, all under
        // one change of pipeline, not two changes a chunk among the solid
        // ones (the depth test and alpha to coverage keep the picture
        // whatever the order).
        if !scratch.seenChunks.isEmpty {
            encoder.setRenderPipelineState(seeThroughPipeline)
            for (chunk, afar) in scratch.seenChunks {
                drawFacade(chunk)
                drawCity(chunk, afar: afar, detailed: chunk.detailed, seen: true)
            }
            encoder.setRenderPipelineState(activeChunkPipeline)
        }
        setFragmentClayPreserved(false)
        // Decision 1989: the landmarks made of a shared mesh, under the
        // fragment stage the rest of their chunk's city took. Decision 2364:
        // every chunk's together, a draw a mesh, the solid ones first; those
        // of a chunk being revealed apart, each at its own strength.
        if landmarkInstances != nil || !landmarkPlan.revealing.isEmpty {
            encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
            if let landmarkInstances {
                var seeingThrough: Bool?
                for draw in landmarkPlan.draws {
                    if draw.seen != seeingThrough {
                        encoder.setRenderPipelineState(draw.seen ? landmarkSeeThroughPipeline ?? activeLandmarkPipeline : activeLandmarkPipeline)
                        seeingThrough = draw.seen
                    }
                    drawLandmarks(draw.prototype, near: draw.near, from: landmarkInstances, first: draw.first, count: draw.count,
                                  encoder: encoder, drawCalls: &drawCalls, triangles: &triangles)
                }
            }
            if !landmarkPlan.revealing.isEmpty, let landmarkRevealPipeline {
                encoder.setRenderPipelineState(landmarkRevealPipeline)
                for entry in landmarkPlan.revealing {
                    var r = entry.reveal
                    encoder.setFragmentBytes(&r, length: MemoryLayout<Float>.stride, index: 3)
                    drawLandmarks(entry.prototype, near: entry.near, from: scratch.landmarks.sources[entry.source], first: entry.first,
                                  count: entry.count, encoder: encoder, drawCalls: &drawCalls, triangles: &triangles)
                }
            }
            encoder.setRenderPipelineState(activeChunkPipeline)
        }
        // Decision 2357: the skyline past the built ground, as its chunks
        // draw it.
        for index in skyline {
            let mesh = skylineBeacons[index].mesh
            Self.bindVertices(mesh.vertices, placesOffset: mesh.placesOffset, to: encoder)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: mesh.indexType,
                                          indexBuffer: mesh.indices, indexBufferOffset: 0)
            drawCalls += 1
            triangles += mesh.indexCount / 3
        }
        drawFrame.drawCalls += drawCalls
        drawFrame.triangles += triangles
        }

        @inline(never) func encodeFarBoxesAndKits(_ encoder: MTLRenderCommandEncoder) {
            guard let activeChunkPipeline = drawFrame.activeChunkPipeline, let activeBoxPipeline = drawFrame.activeBoxPipeline,
                  let farBoxPlan = drawFrame.farBoxPlan else { return }
            let farBoxSolidBuffer = drawFrame.farBoxSolidBuffer
            let farBoxSeeThroughBuffer = drawFrame.farBoxSeeThroughBuffer
            let activeKitBatch = drawFrame.activeKitBatch
            let sunRegion = drawFrame.sunRegion
            var drawCalls = 0, triangles = 0
        // Decision 455 + Phase 2b + Decision 1212: merge distant city boxes
        // across chunks into `.farBoxSolid` (1 DC) and `.farBoxSeeThrough` (1 DC)
        // with outward CCW backface culling, keeping transient revealing chunks
        // separate until their 0.28 s fade finishes.
        if !farBoxes.isEmpty {
            encoder.setCullMode(.back)
            var currentBoxMode = -1 // 0 = solid, 1 = reveal, 2 = seeThrough
            if !farBoxPlan.solid.isEmpty, let farBoxSolidBuffer {
                encoder.setRenderPipelineState(activeBoxPipeline)
                currentBoxMode = 0
                encoder.setVertexBuffer(farBoxSolidBuffer, offset: 0, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: Map3DBoxInstance.indices.count, indexType: .uint16,
                                              indexBuffer: boxIndices, indexBufferOffset: 0, instanceCount: farBoxPlan.solid.instanceCount)
                drawCalls += 1
                triangles += farBoxPlan.solid.triangleCount
            }
            for entry in farBoxPlan.revealing {
                if let boxRevealPipeline {
                    if currentBoxMode != 1 {
                        encoder.setRenderPipelineState(boxRevealPipeline)
                        currentBoxMode = 1
                    }
                    var r = entry.reveal
                    encoder.setFragmentBytes(&r, length: MemoryLayout<Float>.stride, index: 3)
                } else if currentBoxMode != 0 {
                    encoder.setRenderPipelineState(activeBoxPipeline)
                    currentBoxMode = 0
                }
                encoder.setVertexBuffer(scratch.farBoxSources[entry.source], offset: entry.first * Self.boxInstanceStride, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: Map3DBoxInstance.indices.count, indexType: .uint16,
                                              indexBuffer: boxIndices, indexBufferOffset: 0, instanceCount: entry.count)
                drawCalls += 1
                triangles += entry.triangles
            }
            if !farBoxPlan.seeThrough.isEmpty, let farBoxSeeThroughBuffer {
                if currentBoxMode != 2 {
                    encoder.setRenderPipelineState(boxSeeThroughPipeline)
                    currentBoxMode = 2
                }
                encoder.setVertexBuffer(farBoxSeeThroughBuffer, offset: 0, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: Map3DBoxInstance.indices.count, indexType: .uint16,
                                              indexBuffer: boxIndices, indexBufferOffset: 0, instanceCount: farBoxPlan.seeThrough.instanceCount)
                drawCalls += 1
                triangles += farBoxPlan.seeThrough.triangleCount
            }
            encoder.setCullMode(.none)
            encoder.setRenderPipelineState(activeChunkPipeline)
        }
        // Decision 1437: the kit layouts close up, solid as the rest of the
        // closest detail (decision 342's cones leave it), a draw a
        // prototype by the instanced vertex stage under the fragment
        // stage the chunks take (the sun's map, its taps, reflections),
        // with the frame's own uniforms (no tree's row).
        if let activeKitBatch {
            let kitPipeline: MTLRenderPipelineState
            if sunRegion.drawn != nil {
                kitPipeline = specialized.trainHero
            } else {
                kitPipeline = sunPlan == nil ? specialized.streetLifeLite : specialized.trainHeroNoShadow
            }
            encoder.setRenderPipelineState(kitPipeline)
            encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
            for draw in activeKitBatch.batch.draws {
                guard let prototype = cityKitPrototypes[draw.model] else { continue }
                encoder.setVertexBuffer(prototype.vertices, offset: 0, index: 0)
                encoder.setVertexBuffer(activeKitBatch.buffer, offset: draw.first * Self.instanceStride, index: 2)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: prototype.indexCount, indexType: prototype.indexType,
                                              indexBuffer: prototype.indices, indexBufferOffset: 0, instanceCount: draw.count)
                drawCalls += 1
                triangles += prototype.indexCount / 3 * draw.count
            }
            encoder.setRenderPipelineState(activeChunkPipeline)
        }
        drawFrame.drawCalls += drawCalls
        drawFrame.triangles += triangles
        }

        @inline(never) func encodeMovingItems(_ encoder: MTLRenderCommandEncoder, at start: CFTimeInterval) {
            let sunRegion = drawFrame.sunRegion
            let stillTrees = drawFrame.stillTrees
            let frame = drawFrame.frame
            let uniforms = drawFrame.uniforms
            let glows = drawFrame.glows
            let doorBuffers = drawFrame.doorBuffers
            let trainBoxes = drawFrame.trainBoxes
            let cars = drawFrame.cars
            let lifeDraw = drawFrame.lifeDraw
            let waveB1Draw = drawFrame.waveB1Draw
            let activePropBatch = drawFrame.activePropBatch
            let signBatchBuffer = drawFrame.signBatchBuffer
            guard let signPlan = drawFrame.signPlan else { return }
            var drawCalls = 0, triangles = 0
            // Decision 617: the runs of instances whose models glow, as they
            // are drawn: the instances' buffer and offset, the model, how many.
            func glowRun(_ instances: MTLBuffer, offset: Int, model: Int, count: Int) {
                if glows, let glowSpots, glowSpots.table.spots(of: model) > 0 { scratch.glowRuns.append((instances, offset, model, count)) }
            }
        if let boxes = trainBoxes {
            Self.bindVertices(boxes.mesh.vertices, placesOffset: boxes.mesh.placesOffset, to: encoder)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: boxes.mesh.indexCount, indexType: boxes.mesh.indexType,
                                          indexBuffer: boxes.mesh.indices, indexBufferOffset: 0)
            drawCalls += 1
            triangles += boxes.triangles
        }
        if let models {
            // Decision 230: the cars; decision 259: the people and vehicles.
            let carPipeline: MTLRenderPipelineState
            if transparentGlass.isEmpty {
                if sunRegion.drawn != nil {
                    carPipeline = specialized.trainHero
                } else if trainMaterials > 0 {
                    carPipeline = specialized.trainHeroNoShadow
                } else {
                    carPipeline = specialized.streetLifeLite
                }
            } else {
                carPipeline = instancedPipeline
            }
            let lifePipeline = transparentGlass.isEmpty ? specialized.streetLifeLite : instancedPipeline
            if !scratch.openCars.isEmpty {
                encoder.setRenderPipelineState(carPipeline)
                encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
                encoder.setCullMode(.none)
                for car in scratch.openCars {
                    guard let rig = models.pack.doorRigs[car.model], let vertices = doorBuffers[car.model] else { continue }
                    encoder.setVertexBuffer(vertices, offset: 0, index: 0)
                    rig.draw(car) { range, pose in
                        var record = pose
                        encoder.setVertexBytes(&record, length: Self.instanceStride, index: 2)
                        encoder.drawPrimitives(type: .triangle, vertexStart: range.lowerBound, vertexCount: range.count, instanceCount: 1)
                        drawCalls += 1
                        triangles += range.count / 3
                    }
                }
            }
            func drawInstances(_ sorted: [Map3DInstance], from buffer: MTLBuffer, with modelPipeline: MTLRenderPipelineState) {
                encoder.setRenderPipelineState(modelPipeline)
                encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
                for batch in Map3DInstance.carDrawBatches(inSorted: sorted) {
                    let model = batch.model
                    if model < models.buffers.count {
                        // Decision 806 + Decision 1214 (PR 2A): Christmas livery
                        // builds snow & garland geometry once per model; line paints
                        // run dynamically per-instance via `paintLUT` in `buffer(3)`.
                        // Decision 2173: the opening livery likewise.
                        let dressed = batch.livery == .own ? nil
                            : models.buffers.dressed(model, in: batch.livery, wear: models.pack.christmas[model], model: models.pack.models[model])
                        guard let vertices = dressed ?? models.buffers[model] else { continue }
                        let vertexCount = dressed.map { $0.length / MemoryLayout<Map3DPackedVertex>.stride } ?? models.pack.models[model].vertexCount
                        let cullBack = batch.livery == .own && closedCCWModels.contains(model)
                        encoder.setCullMode(cullBack ? .back : .none)
                        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
                        encoder.setVertexBuffer(buffer, offset: batch.first * Self.instanceStride, index: 2)
                        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertexCount, instanceCount: batch.count)
                        drawCalls += 1
                        triangles += vertexCount / 3 * batch.count
                        glowRun(buffer, offset: batch.first * Self.instanceStride, model: model, count: batch.count)
                    }
                }
            }
            if let cars { drawInstances(scratch.cars, from: cars, with: carPipeline) }
            if let lifeDraw { drawInstances(scratch.life, from: lifeDraw, with: lifePipeline) }
            if let waveB1Draw {
                encoder.setRenderPipelineState(lifePipeline)
                encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
                encoder.setCullMode(.back)
                for batch in Map3DInstance.carDrawBatches(inSorted: scratch.waveB1) {
                    guard let prototype = waveB1VehiclePrototypes[batch.model] else { continue }
                    encoder.setVertexBuffer(prototype.vertices, offset: 0, index: 0)
                    encoder.setVertexBuffer(waveB1Draw, offset: batch.first * Self.instanceStride, index: 2)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: prototype.vertexCount, instanceCount: batch.count)
                    drawCalls += 1
                    triangles += prototype.vertexCount / 3 * batch.count
                }
            }
            encoder.setCullMode(.none)
        }
        // Decision 1971: the marker posts ahead of the train whose cab this is,
        // one draw. Their floats go with the commands: 16 of 32 bytes at most.
        if following?.view == .cab, !stillTrees, !showsClayOverview, let flowPostDrawing, let posts = frame?.flowPosts, !posts.isEmpty {
            encoder.setRenderPipelineState(sunRegion.drawn != nil ? flowPostDrawing.shadowed : flowPostDrawing.plain)
            encoder.setCullMode(.back)
            Map3DSpeedSense.flowPostFloats(posts).withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base, length: bytes.count, index: 2)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Map3DSpeedSense.flowPostVertices, instanceCount: posts.count)
            encoder.setCullMode(.none)
            drawCalls += 1
            triangles += posts.count * Map3DSpeedSense.flowPostVertices / 3
        }
        // Decision 244 + Decision 1212: street furniture drawn 1 DC per model via
        // the three-slot `propBatch` ring buffer (zero allocations after warmup).
        if let models, let activePropBatch {
            let propPipeline = sunRegion.drawn != nil ? specialized.propOpaque : specialized.streetLifeLite
            encoder.setRenderPipelineState(propPipeline)
            encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
            // Decision 1233 (nearTreeClearance): a draw of trees tells the
            // vertex stage so, which draws in the ones right by the eye;
            // the fragment stage's uniforms stay the frame's.
            let clearsTrees = Map3DFollow.clearsNearTrees(from: following?.view)
            var treesTall: Float?
            // Decision 1285: and its sway and season, the same way.
            var treesRow: [Float]?
            func bindVertexUniforms(_ values: [Float]) {
                values.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 1)
                }
            }
            for draw in activePropBatch.batch.draws {
                guard let vertices = models.buffers[draw.model] else { continue }
                let tall = clearsTrees ? Map3DTrackClearance.vegetationModelHeights[draw.model] : nil
                let row = foliageRows[draw.model]
                if tall != treesTall || row != treesRow {
                    Map3DFoliage.writeUniforms(into: &drawUniformScratch, base: uniforms, nearTree: tall.map { Map3DCamera.nearTreeRow(height: $0) }, foliage: row)
                    bindVertexUniforms(drawUniformScratch)
                    treesTall = tall
                    treesRow = row
                }
                encoder.setCullMode(closedCCWModels.contains(draw.model) ? .back : .none)
                encoder.setVertexBuffer(vertices, offset: 0, index: 0)
                encoder.setVertexBuffer(activePropBatch.buffer, offset: draw.first * Self.instanceStride, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: models.pack.models[draw.model].vertexCount,
                                       instanceCount: draw.count)
                drawCalls += 1
                triangles += models.pack.models[draw.model].triangleCount * draw.count
                glowRun(activePropBatch.buffer, offset: draw.first * Self.instanceStride, model: draw.model, count: draw.count)
            }
            if treesTall != nil { bindVertexUniforms(uniforms) } else if treesRow != nil { bindVertexUniforms(uniforms) }
            encoder.setCullMode(.none)
        }
        // Decision 352 + Decision 1212: merge visible detailed chunks' signs
        // into `.signBatch` (1 DC here, reused by `signGlows` below).
        if let signDrawing, let signBatchBuffer, !signPlan.isEmpty {
            encoder.setRenderPipelineState(signDrawing.pipeline)
            encoder.setFragmentTexture(signDrawing.atlas, index: 0)
            Map3DSign.clock(seconds: start, hour: shown.hour, quality: quality, reduceMotion: reduceMotion).withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base, length: bytes.count, index: 3)
                encoder.setFragmentBytes(base, length: bytes.count, index: 3)
            }
            encoder.setVertexBuffer(signBatchBuffer, offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: signPlan.instanceCount)
            drawCalls += 1
            triangles += signPlan.triangleCount
        }
        drawFrame.drawCalls += drawCalls
        drawFrame.triangles += triangles
        }

        @inline(never) func encodeTranslucentAndSky(_ encoder: MTLRenderCommandEncoder, commands: MTLCommandBuffer, at start: CFTimeInterval) {
            guard let activeChunkPipeline = drawFrame.activeChunkPipeline else { return }
            let below = drawFrame.below
            let camera = drawFrame.camera
            let sunRegion = drawFrame.sunRegion
            let mountainsDrawn = drawFrame.mountainsDrawn
            let hasDarkShadowsActive = drawFrame.hasDarkShadowsActive
            let hasLightPoolsActive = drawFrame.hasLightPoolsActive
            let trainShadows = drawFrame.trainShadows
            let drawsXRay = drawFrame.drawsXRay
            let xrayCars = drawFrame.xrayCars
            let glassBuffer = drawFrame.glassBuffer
            let boardDots = drawFrame.boardDots
            let boards = drawFrame.boards
            var drawCalls = 0, triangles = 0
        // Decision 2365: the mountains round the map, after all that may
        // stand before them, so what is hidden of them is never shaded, and
        // before the sky, which then only fills what they leave.
        if let mountainsDrawn, let mountainIndices {
            encoder.setRenderPipelineState(activeChunkPipeline)
            encoder.setDepthStencilState(depthState)
            encoder.setCullMode(.none)
            encoder.setFragmentTexture(surfaces, index: 0)
            Self.bindVertices(mountainsDrawn.vertices, placesOffset: 0, to: encoder)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: Map3DHorizonRings.triangleCount * 3, indexType: .uint16,
                                          indexBuffer: mountainIndices, indexBufferOffset: 0)
            drawCalls += 1
            triangles += Map3DHorizonRings.triangleCount
            mountainsDrawn.frames.withLock { $0 += 1 }
            commands.addCompletedHandler { @Sendable _ in mountainsDrawn.frames.withLock { $0 -= 1 } }
        }
        // Decision 347: the sky where nothing was drawn.
        if !below {
            encoder.setRenderPipelineState(skyPipeline)
            encoder.setDepthStencilState(skyDepthState)
            // Decision 813's later part: the aurora moves on the clock, and
            // stands still under Reduce Motion.
            let skySeconds = reduceMotion ? 0 : Float(start.truncatingRemainder(dividingBy: 100_000))
            Map3DSky(shown).floats(camera: camera, seconds: skySeconds).withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setFragmentBytes(base, length: bytes.count, index: 3)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            drawCalls += 1
            triangles += 1
        }
        // Decision 232 + Decision 1212: ground shadows and street light pools,
        // skipping static chunks whose kind is inactive this frame (e.g., pools
        // by day). Dynamic train/aircraft shadows use `dynamicShadowPipeline`
        // (height guard enabled) while static chunks keep `chunkShadowPipeline`.
        if !below, hasDarkShadowsActive || hasLightPoolsActive {
            for chunk in scratch.visible where chunk.share < .ground {
                let at = chunk.at
                if !hasDarkShadowsActive && !chunks[at].shadowsHasLightPool { continue }
                if !hasLightPoolsActive && !chunks[at].shadowsHasDarkShadow { continue }
                guard let shadows = chunks[at].shadows else { continue }
                // Decision 709: from afar, only the shadows of what is drawn.
                let count = chunk.detailed ? shadows.indexCount : chunks[at].farLevels[chunk.farLevel].shadows
                if count > 0 { scratch.chunkShadows.append((shadows, count)) }
            }
        }
        if !scratch.chunkShadows.isEmpty || trainShadows != nil {
            encoder.setDepthStencilState(shadowDepthState)
            encoder.setFragmentTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)
            if !scratch.chunkShadows.isEmpty {
                encoder.setRenderPipelineState(chunkShadowPipeline)
                for (shadows, count) in scratch.chunkShadows {
                    encoder.setVertexBuffer(shadows.vertices, offset: 0, index: 0)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: count, indexType: shadows.indexType,
                                                  indexBuffer: shadows.indices, indexBufferOffset: 0)
                    drawCalls += 1
                    triangles += count / 3
                }
            }
            if let shadows = trainShadows {
                encoder.setRenderPipelineState(dynamicShadowPipeline)
                encoder.setVertexBuffer(shadows.mesh.vertices, offset: 0, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: shadows.mesh.indexCount, indexType: shadows.mesh.indexType,
                                              indexBuffer: shadows.mesh.indices, indexBufferOffset: 0)
                drawCalls += 1
                triangles += shadows.triangles
            }
        }
        // Decision 672: seeing underground, through everything drawn: the
        // tunnels and platforms, then the cars in them.
        if drawsXRay, let xrayDrawing {
            encoder.setRenderPipelineState(xrayDrawing.pipeline)
            encoder.setDepthStencilState(xrayDrawing.depth)
            for part in [xrayBuffers, xrayCars].compactMap({ $0 }) {
                encoder.setVertexBuffer(part.vertices, offset: 0, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: part.indexCount, indexType: .uint32,
                                              indexBuffer: part.indices, indexBufferOffset: 0)
                drawCalls += 1
                triangles += part.indexCount / 3
            }
        }
        // After opaque geometry, sky and ground shadows: none can paint
        // over a window afterwards. Reversed-Z tests opaque depth; glass
        // never writes it, and closed panes are drawn from either side.
        if let glassDrawing, let glassBuffer {
            encoder.setRenderPipelineState(glassDrawing.pipeline)
            encoder.setDepthStencilState(glassDrawing.depth)
            encoder.setCullMode(.none)
            encoder.setFragmentTexture(surfaces, index: 0)
            encoder.setFragmentTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)
            encoder.setVertexBuffer(glassBuffer.buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: glassBuffer.vertices)
            drawCalls += 1
            triangles += glassBuffer.vertices / 3
        }
        // Decision 2375: the trains' lit destination signs, one draw for all of
        // them and none with none near, after all that is solid and what the
        // ink look draws round it, so none is outlined. Their depth is brought
        // a little nearer, more the farther a windscreen leans back, and is
        // not written. The instances go with the commands: 24 of 64 bytes.
        if let trainBoardPipeline, let boardDots, !boards.signs.isEmpty {
            encoder.setRenderPipelineState(trainBoardPipeline)
            encoder.setDepthStencilState(shadowDepthState)
            encoder.setCullMode(.none)
            let bias = Map3DTrainBoardDrawing.depthBias
            encoder.setDepthBias(bias.constant, slopeScale: bias.slope, clamp: bias.clamp)
            encoder.setFragmentTexture(boardDots, index: 2)
            boards.signs.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base, length: bytes.count, index: 2)
            }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: boards.signs.count)
            encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
            drawCalls += 1
            triangles += 2 * boards.signs.count
        }
        drawFrame.drawCalls += drawCalls
        drawFrame.triangles += triangles
        }

        @inline(never) func encodeOverlaysAndEffects(_ encoder: MTLRenderCommandEncoder, at start: CFTimeInterval) {
            let camera = drawFrame.camera
            let below = drawFrame.below
            let stillTrees = drawFrame.stillTrees
            let sunRegion = drawFrame.sunRegion
            let uniforms = drawFrame.uniforms
            let glows = drawFrame.glows
            let trainGlows = drawFrame.trainGlows
            let trainGlowFloats = drawFrame.trainGlowFloats
            let signBatchBuffer = drawFrame.signBatchBuffer
            let signPlan = drawFrame.signPlan
            let steamPuffsBuffer = drawFrame.steamPuffsBuffer
            let steamPuffFloats = drawFrame.steamPuffFloats
            let fireworksBuffer = drawFrame.fireworksBuffer
            let fireworkFloats = drawFrame.fireworkFloats
            let cabVariant = drawFrame.cabVariant
            var drawCalls = 0, triangles = 0
        // Decision 1080 (SMALLSF-BUILDING-WIREFRAME): crisp 3D wireframe around
        // the tapped building, landmark, station or track-laying demolition
        // preview: first a faint see-through pass for back/occluded edges, then
        // a depth-tested pass for front-facing edges.
        if following == nil, let xrayDrawing, let wireframe = wireframeBuffers, wireframe.vertexCount > 0 {
            encoder.setRenderPipelineState(xrayDrawing.pipeline)
            encoder.setDepthStencilState(xrayDrawing.depth)
            encoder.setVertexBuffer(wireframe.occluded, offset: 0, index: 0)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: wireframe.vertexCount)
            encoder.setDepthStencilState(shadowDepthState)
            encoder.setVertexBuffer(wireframe.visible, offset: 0, index: 0)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: wireframe.vertexCount)
            drawCalls += 2
        }
        // Playable 3D (Step 2): 3D station catchment radius ring and 3D ghost
        // track preview (translucent ribbons + crisp outlines + elevation piers).
        if following == nil, let xrayDrawing, let preview = buildPreviewBuffers {
            encoder.setRenderPipelineState(xrayDrawing.pipeline)
            encoder.setCullMode(.none)
            if let occTri = preview.occludedTri, preview.occludedTriCount > 0 {
                encoder.setDepthStencilState(xrayDrawing.depth)
                encoder.setVertexBuffer(occTri, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: preview.occludedTriCount)
                drawCalls += 1
                triangles += preview.occludedTriCount / 3
            }
            if let visTri = preview.visibleTri, preview.visibleTriCount > 0 {
                encoder.setDepthStencilState(shadowDepthState)
                encoder.setVertexBuffer(visTri, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: preview.visibleTriCount)
                drawCalls += 1
                triangles += preview.visibleTriCount / 3
            }
            if let occLine = preview.occludedLine, preview.occludedLineCount > 0 {
                encoder.setDepthStencilState(xrayDrawing.depth)
                encoder.setVertexBuffer(occLine, offset: 0, index: 0)
                encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: preview.occludedLineCount)
                drawCalls += 1
            }
            if let visLine = preview.visibleLine, preview.visibleLineCount > 0 {
                encoder.setDepthStencilState(shadowDepthState)
                encoder.setVertexBuffer(visLine, offset: 0, index: 0)
                encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: preview.visibleLineCount)
                drawCalls += 1
            }
        }
        // Decision 617: last, the glows round the lights, added: the
        // models' over the instances they were drawn with, the trains'
        // lamps placed this frame, the signs'.
        if glows, let glowDrawing {
            let axes = Map3DGlow.axes(eye: camera.eye, target: camera.target, lights: shown.lights)
            encoder.setRenderPipelineState(glowDrawing.spots)
            encoder.setDepthStencilState(glowDrawing.depth)
            axes.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base, length: bytes.count, index: 3)
            }
            let spotStride = Map3DGlow.floatsASpot * MemoryLayout<Float>.stride
            if let glowSpots {
                encoder.setVertexBuffer(glowSpots.buffer, offset: 0, index: 0)
                for run in scratch.glowRuns {
                    let spots = glowSpots.table.spots(of: run.model)
                    encoder.setVertexBufferOffset(glowSpots.table.first[run.model] * spotStride, index: 0)
                    encoder.setVertexBuffer(run.instances, offset: run.offset, index: 2)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: spots * Map3DGlow.verticesASpot, instanceCount: run.count)
                    drawCalls += 1
                    triangles += 2 * spots * run.count
                }
            }
            if let trainGlows {
                let spots = trainGlowFloats.count / Map3DGlow.floatsASpot
                encoder.setVertexBuffer(trainGlows, offset: 0, index: 0)
                Self.sceneInstance.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 2)
                }
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: spots * Map3DGlow.verticesASpot)
                drawCalls += 1
                triangles += 2 * spots
            }
            if let signs = glowDrawing.signs, let signDrawing, let signBatchBuffer, let signPlan, !signPlan.isEmpty {
                encoder.setRenderPipelineState(signs)
                encoder.setVertexTexture(signDrawing.atlas, index: 0)
                Map3DSign.clock(seconds: start, hour: shown.hour, quality: quality, reduceMotion: reduceMotion).withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 3)
                }
                axes.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 4)
                }
                encoder.setVertexBuffer(signBatchBuffer, offset: 0, index: 2)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: signPlan.instanceCount)
                drawCalls += 1
                triangles += signPlan.triangleCount
            }
        }
        // Decision 1189: cross-platform steam locomotive exhaust puffs, depth-tested
        // against opaque geometry without writing depth.
        if let steamPuffDrawing, let steamPuffsBuffer, !steamPuffFloats.isEmpty {
            let puffs = steamPuffFloats.count / Map3DSteamExhaust.floatsAPuff
            let steamAxes = Map3DSteamExhaust.axes(eye: camera.eye, target: camera.target, lights: shown.lights)
            encoder.setRenderPipelineState(steamPuffDrawing.pipeline)
            encoder.setDepthStencilState(steamPuffDrawing.depth)
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(steamPuffsBuffer, offset: 0, index: 0)
            steamAxes.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setVertexBytes(base, length: bytes.count, index: 3)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: puffs * Map3DSteamExhaust.verticesAPuff)
            drawCalls += 1
            triangles += 2 * puffs
        }
        // Decision 2013: the New Year's fireworks, behind what stands before them.
        if let fireworkDrawing, let fireworksBuffer, !fireworkFloats.isEmpty {
            let stars = fireworkFloats.count / Map3DNewYearFireworks.floatsAStar
            encoder.setRenderPipelineState(fireworkDrawing.pipeline)
            encoder.setDepthStencilState(fireworkDrawing.depth)
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(fireworksBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Map3DNewYearFireworks.verticesAStar, instanceCount: stars)
            drawCalls += 1
            triangles += Map3DNewYearFireworks.verticesAStar / 3 * stars
        }
        // PERF_3D_RAIN (2026-10-30): decision 320's rain over everything,
        // from seeds made once (``Map3DRainDrawing``) and this frame's 16
        // floats; the lightning one more instance over the whole screen.
        if let rainPipeline, rain.drawsStreaks(reduceMotion: reduceMotion, underground: below) {
            if rainSeeds.update(rain, detail: streetDetail) || rainBuffer == nil {
                rainBuffer = makeBuffer(rainSeeds.seeds)
            }
            let flash = rain.flash(at: start)
            let instances = rainSeeds.count + (flash > 0 ? 1 : 0)
            if let rainBuffer, instances > 0, bounds.width > 0, bounds.height > 0 {
                encoder.setRenderPipelineState(rainPipeline.pipeline)
                encoder.setDepthStencilState(rainPipeline.depth)
                encoder.setVertexBuffer(rainBuffer, offset: 0, index: 2)
                // Decision 1285: the frame's uniforms, the camera's rows and
                // the shelter map, for where each streak falls in the scene.
                uniforms.withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 1)
                }
                Map3DRain.cameraRows(camera).withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 4)
                }
                encoder.setVertexTexture(sunRegion.drawn == nil ? noSunMap : sunMap, index: 1)
                rain.uniforms(seconds: start, width: Double(bounds.width), height: Double(bounds.height), night: shown.night, flash: flash,
                              count: rainSeeds.count).withUnsafeBytes { bytes in
                    guard let base = bytes.baseAddress else { return }
                    encoder.setVertexBytes(base, length: bytes.count, index: 3)
                }
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: instances)
                drawCalls += 1
                triangles += 2 * instances
            }
        }
        // Decision 1971: the air past the picture's edges, behind the cab's own
        // window posts; not while the camera is still flying to the cab.
        if flying == nil, !showsClayOverview, let airDrawing,
           let air = Map3DSpeedSense.airRows(strength: Map3DSpeedSense.airStrength(speed: speedSense.speed, follow: following, reduceMotion: stillTrees),
                                             metres: speedSense.metres, camera: camera, pixelsTall: Float(drawableSize.height),
                                             sky: shown.skyLight, night: below ? 1 : shown.night) {
            encoder.setRenderPipelineState(airDrawing.pipeline)
            encoder.setDepthStencilState(airDrawing.depth)
            encoder.setCullMode(.none)
            air.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                encoder.setFragmentBytes(base, length: bytes.count, index: 3)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            drawCalls += 1
            triangles += 1
        }
        if let cabVariant, let cabDrawing {
            let drawnCab = cabDrawing.draw(variant: cabVariant, encoder: encoder, camera: camera, lighting: shown,
                                           rain: rain, underground: below, reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled,
                                           shift: speedSense.cabShift, at: start)
            drawCalls += drawnCab.drawCalls
            triangles += drawnCab.triangles
        }
        drawFrame.drawCalls += drawCalls
        drawFrame.triangles += triangles
        }

        @inline(never) func finishFrame(commands: MTLCommandBuffer, drawable: CAMetalDrawable, at start: CFTimeInterval) {
            let fills = drawFrame.fills
            let waited = drawFrame.waited
            let drawCalls = drawFrame.drawCalls
            let triangles = drawFrame.triangles
            let sceneTriangles = drawFrame.sceneTriangles
            let sunMapNow = drawFrame.sunMapNow
            let redrawsSunMap = drawFrame.redrawsSunMap
            let sunShadowBegan = drawFrame.sunShadowBegan
            let sunShadowDrawCalls = drawFrame.sunShadowDrawCalls
            let opaqueSceneBegan = drawFrame.opaqueSceneBegan
            let opaqueSceneDrawCalls = drawFrame.opaqueSceneDrawCalls
            let movingItemsBegan = drawFrame.movingItemsBegan
            let movingItemsDrawCalls = drawFrame.movingItemsDrawCalls
            let translucentAndLateBegan = drawFrame.translucentAndLateBegan
            let framePassEnded = drawFrame.framePassEnded
            let camera = drawFrame.camera
        let isCapturing = !captures.isEmpty
        if !captures.isEmpty, !drawable.texture.isFramebufferOnly {
            copyForCapture(drawable.texture, commands: commands)
        }
        let gpuTimes = gpuTimes
        if fills {
            let inFlight = frameInFlight
            commands.addCompletedHandler { @Sendable _ in inFlight.signal() }
        }
        // Track 4b: release retired chunk buffers on Metal's background
        // completion thread after the GPU finishes this command buffer, keeping
        // main-thread deallocation cost at zero.
        if !retiredBuffers.isEmpty {
            let releaseAfterGPU = RetiredBuffers(buffers: retiredBuffers)
            retiredBuffers.removeAll(keepingCapacity: true)
            commands.addCompletedHandler { @Sendable _ in _ = releaseAfterGPU }
        }
        // Decision 421: each frame's GPU time and when it reached the screen
        // (0 when it never did), for the frame time record.
        let frameTimes = FrameTimeRecorder.meter
        commands.addCompletedHandler { @Sendable buffer in
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            if seconds > 0 {
                gpuTimes.withLock { $0.append(seconds) }
                frameTimes.gpu(milliseconds: seconds * 1_000)
            }
        }
        #if targetEnvironment(simulator)
        // The Simulator's drawables say nothing of reaching the screen: the
        // time the frame was handed over stands in (its figures are only a
        // reference for the CPU side).
        frameTimes.frame(at: CACurrentMediaTime())
        #else
        drawable.addPresentedHandler { @Sendable presented in frameTimes.frame(at: presented.presentedTime) }
        #endif
        commands.present(drawable)
        commitTracked(commands)
        // Decision 1759: past the device's budget, the models' buffers least
        // recently drawn go (the frame just committed keeps its own).
        models?.buffers.finishFrame(byteLimit: modelBufferLimit)
        lastLife = (drawFrame.lifePeople, drawFrame.lifeVehicles)
        let cpu = CACurrentMediaTime() - start - waited
        // Decision 1893: not while the scene is still being built, slow for
        // the build and not for what is drawn.
        if let began = lastFrameBegan, !chunks.isEmpty {
            lastGPUTime = gpuTimes.withLock { $0.last } ?? lastGPUTime
            pacer.noteFrame(work: max(cpu, lastGPUTime) * 1_000, interval: (start - began) * 1_000, pacing, at: start)
            // Decision 2311: a frame drawn for a picture has other pixels.
            if adaptiveScale.note(frameMilliseconds: (start - began) * 1_000, gpuMilliseconds: lastGPUTime * 1_000,
                                  aim: isCapturing ? nil : governorAim.map(Double.init), at: start) {
                setNeedsLayout()
            }
        }
        lastFrameBegan = start
        // Before `record`, which empties the lists when memory runs short.
        let chunksDrawn = scratch.visible.count
        record(cpu: cpu, wait: waited, drawCalls: drawCalls, triangles: triangles, scene: sceneTriangles,
               rest: max(0, triangles - sunMapNow - sceneTriangles))
        // Decision 1432: the four stages, plain numbers made on the stack;
        // the last one's draw calls are what the other three left of the
        // frame's.
        let passes = FrameTimePasses(
            sunShadow: redrawsSunMap
                ? FrameTimePasses.Pass(milliseconds: (opaqueSceneBegan - sunShadowBegan) * 1_000, drawCalls: sunShadowDrawCalls) : nil,
            opaqueScene: FrameTimePasses.Pass(milliseconds: (movingItemsBegan - opaqueSceneBegan) * 1_000, drawCalls: opaqueSceneDrawCalls),
            movingItems: FrameTimePasses.Pass(milliseconds: (translucentAndLateBegan - movingItemsBegan) * 1_000,
                                              drawCalls: movingItemsDrawCalls),
            translucentAndLate: FrameTimePasses.Pass(
                milliseconds: (framePassEnded - translucentAndLateBegan) * 1_000,
                drawCalls: drawCalls - sunShadowDrawCalls - opaqueSceneDrawCalls - movingItemsDrawCalls
            )
        )
        // Decision 1244: with the frame taken apart, and the rung it was
        // drawn on.
        FrameTimeRecorder.shared.drew3D(following: following != nil, cpuMilliseconds: cpu * 1_000, triangles: triangles,
                                        drawCalls: drawCalls, chunks: chunksDrawn,
                                        peak: FrameTimePeak(scene: sceneTriangles, sunMap: sunMapNow, level: level?.summary,
                                                            camera: camera.distance.isFinite ? Int(camera.distance) : nil,
                                                            passes: passes))
        }

        prepareFrame(at: start)
        cullAndBudgetChunks(at: start)
        let drawsWalks = gatherMovingAndEffects(at: start)
        gatherChunkBatches(at: start, drawsWalks: drawsWalks)
        fillFrameBuffers()
        let waiting = CACurrentMediaTime()
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let commands = queue.makeCommandBuffer()
        else {
            // The frame's set taken goes back unused.
            if drawFrame.fills { frameInFlight.signal() }
            return
        }
        drawFrame.waited += CACurrentMediaTime() - waiting
        // Decision 1432 (MEAS-0): the frame's drawing in four stages, each
        // its CPU encode time and its draw calls: the clock read where one
        // ends and the next begins, and the one count of draw calls read
        // there too, so the four add up to it. The waits (for a set of
        // buffers, for the drawable) are all before the first.
        drawFrame.sunShadowBegan = CACurrentMediaTime()
        drawFrame.redrawsSunMap = drawFrame.sunRegion.redraw != nil
        if let redraw = drawFrame.sunRegion.redraw {
            drawSunMap(redraw, commands: commands, drawCalls: &drawFrame.drawCalls, triangles: &drawFrame.triangles)
            sunMapTriangles = drawFrame.triangles
        }
        // Decision 1244: what the sun's map took of this frame's triangles.
        drawFrame.sunMapNow = drawFrame.triangles
        // Stage 1, the sun's shadow map (its own pass), ends; stage 2, the
        // still scene, begins with the frame's pass.
        drawFrame.sunShadowDrawCalls = drawFrame.drawCalls
        drawFrame.opaqueSceneBegan = CACurrentMediaTime()
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            // The frame's set taken goes back unused, and the sun's map is
            // drawn again next frame.
            if drawFrame.fills { frameInFlight.signal() }
            if drawFrame.sunRegion.redraw != nil { sunDrawn = nil }
            return
        }
        encodeChunksAndLandmarks(encoder)
        encodeFarBoxesAndKits(encoder)
        // Decision 1432: stage 2 (the chunks, far city's boxes and close
        // kit instances) ends; stage 3 begins: the trains, the people
        // and vehicles, the street furniture and the signs.
        drawFrame.opaqueSceneDrawCalls = drawFrame.drawCalls - drawFrame.sunShadowDrawCalls
        drawFrame.movingItemsBegan = CACurrentMediaTime()
        encodeMovingItems(encoder, at: start)
        // Decision 1432: stage 3 ends; stage 4 is the rest of the frame's
        // pass, from the sky to the cab.
        drawFrame.movingItemsDrawCalls = drawFrame.drawCalls - drawFrame.sunShadowDrawCalls - drawFrame.opaqueSceneDrawCalls
        drawFrame.translucentAndLateBegan = CACurrentMediaTime()
        encodeTranslucentAndSky(encoder, commands: commands, at: start)
        encodeOverlaysAndEffects(encoder, at: start)
        encoder.endEncoding()
        // Decision 1432: stage 4 ends with the frame's pass.
        drawFrame.framePassEnded = CACurrentMediaTime()
        finishFrame(commands: commands, drawable: drawable, at: start)
    }

    /// Decision 403 (續二): the next frame drawn, as a picture the size of
    /// the drawable, for `done` (`nil` when it could not be copied), as the
    /// reference's photo journal copies its canvas after the next render
    /// (`commuter_journey` `PhotoJournal.afterRender`). The screen's
    /// drawables are only drawn into, which is quicker; one that can be
    /// read is asked for until the frame is copied.
    func capture(_ done: @escaping @MainActor @Sendable (UIImage?) -> Void) {
        captures.append(done)
        framebufferOnly = false
        // Decision 1893: drawn in all the look's own pixels, even if hidden.
        updatePace()
        updateScaleAndViewport()
        setNeedsLayout()
    }

    /// Copies the frame drawn into `texture` into a buffer as the frame's
    /// commands end, and hands the picture to those waiting.
    private func copyForCapture(_ texture: MTLTexture, commands: MTLCommandBuffer) {
        let waiting = captures
        captures = []
        framebufferOnly = true
        setNeedsLayout()
        let width = texture.width, height = texture.height
        // Rows on 256 bytes, as a copy into a buffer may need.
        let bytesPerRow = (width * 4 + 255) / 256 * 256
        guard let device, let blit = commands.makeBlitCommandEncoder(),
              let buffer = device.makeBuffer(length: bytesPerRow * height, options: .storageModeShared)
        else {
            for done in waiting { done(nil) }
            return
        }
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * height)
        blit.endEncoding()
        let copied = Map3DCapturedFrame(buffer: buffer, width: width, height: height, bytesPerRow: bytesPerRow)
        let scale = contentScaleFactor
        commands.addCompletedHandler { @Sendable _ in
            Task { @MainActor in
                let image = copied.image(scale: scale)
                for done in waiting { done(image) }
            }
        }
    }

    /// The uniforms the shaders read (`Map3DUniforms` in
    /// `Map3DShaders.metal`): the matrix, then the sun's way and light, the
    /// ambient light from the sky and from the ground, the fog's colour,
    /// the eye and where the fog starts and ends (and decision 349's ground
    /// haze, ``Map3DGrade``), and the ground shadows'
    /// strength (decision 232) and how far the city's lights are on, then
    /// the night windows' rules (decision 229 續), then decision 356's
    /// reflections (``Map3DReflection/rows``: off on the saving quality,
    /// the ripples still with Reduce Motion; decision 450's trains' glass
    /// and stainless, ``trainMaterials``), then decision 357's sun
    /// shadow map (``Map3DSunShadow/rows(_:lighting:)``; with it, decision
    /// 232's shadows fainter). The lights are
    /// `Map3DLighting`'s (`sunLight`, `skyLight`, `groundLight`, `lights`,
    /// `nightWindowRows`), worked out in GamePresentation.
    /// Decision 617: whether this frame draws glows: they are drawn, and
    /// the city's lights are on.
    private var glowsNow: Bool { drawsGlows && glowDrawing != nil && Map3DGlow.shows(lights: shown.lights) }
    /// Review L19, P3-3: whether this frame's lamps would be drawn, for
    /// the feed that places the aircraft's.
    var lampsLit: Bool { glowsNow }

    /// Decision 1233: the last three rows are where the positions are
    /// counted from, where that is on the ground's patterns, and the near
    /// trees' row, which only a draw of trees sets (``Map3DFoliage/uniforms(_:nearTree:foliage:)``).
    /// Decision 1285: after the sun's rows (their strength by how much of
    /// the sun's shadows show, ``Map3DShelter``), the surfaces' row and the
    /// two a draw of trees fills (``Map3DSurfaceWeather/rows(mapDrawn:)``).
    /// Decision 2326: before the near trees', the region's street lights on
    /// its roads (``Map3DStreetLight/row(_:surface:warmGlow:)``).
    /// Decision 2357: `skyline`, how far the skyline's landmarks show
    /// (``Map3DSkylineBeacons/visibility(fogFar:)``), 0 for not at all.
    private func uniformValues(_ relative: Map3DCamera.Relative, seconds: Double, sun: Map3DSunShadow.Region?, skyline: Float = 0) -> [Float] {
        // Decision 2364: in the last frame's array, which nothing reads now.
        uniformStore = uniformRows(relative, seconds: seconds, sun: sun, skyline: skyline).floats
        assert(uniformStore.count == Map3DStreetLight.uniformOffset + 8, "as long as the shader's Map3DUniforms")
        return uniformStore
    }

    private func uniformRows(_ relative: Map3DCamera.Relative, seconds: Double, sun: Map3DSunShadow.Region?, skyline: Float) -> Map3DUniformFloats {
        func padded(_ light: SIMD3<Float>) -> [Float] { [light.x, light.y, light.z, 0] }
        let eye = camera.eye
        let far = camera.depthRange.far
        // Decision 277: under rain the fog is greyer and nearer.
        let fog = shown.fogScale
        // Decision 1909: where the ground built round the target ends.
        let edge = Map3DGrade.edgeUniforms(of: camera)
        // Decision 1852: the windows lit as the hour goes (a speed's tenths
        // a tick are how many times real time it runs at).
        let nightWindows: [Float] = Map3DLighting.nightWindowRows(hour: shown.hour, timeScale: Double(simulationSpeed.tenthsPerTick),
                                                                  reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled)
        return relative.viewProjection.columns.asUniforms(reusing: &uniformStore)
            + [shown.sunDirection.x, shown.sunDirection.y, shown.sunDirection.z, 0]
            + padded(shown.sunLight)
            + padded(shown.skyLight)
            + padded(shown.groundLight)
            + padded(shown.fogColour)
            + [eye.x, eye.y, eye.z, 1]
            + [camera.distance * 1.6 * fog.near, far * 0.9 * fog.far, Map3DGrade.hazeDensity, Map3DGrade.hazeHeight]
            + [surfaceWeather.shelter.blobStrength(alone: Map3DSunShadow.blobStrength(shown, drawn: false),
                                                   withSun: Map3DSunShadow.blobStrength(shown, drawn: sun != nil)),
               shown.lights, glowsNow ? Map3DGlow.windowGlow : 0, skyline]
            + nightWindows
            + Map3DReflection.rows(sky: Map3DSky(shown), sunLight: shown.sunLight, quality: quality, seconds: seconds, reduceMotion: reduceMotion,
                                     trains: trainMaterials)
            + surfaceWeather.shelter.sunRows(Map3DSunShadow.rows(sun, lighting: shown, taps: sunPlan?.taps ?? Map3DSunShadow.taps))
            + surfaceWeather.rows(mapDrawn: sun != nil)
            + Map3DNightGlow.grade(for: shown).floats
            + [relative.origin.x, relative.origin.y, relative.origin.z, edge.reach]
            + [relative.wrapped.x, relative.wrapped.z, edge.toTarget.x, edge.toTarget.y]
            + inkUniformValues()
            + clayUniformValues()
            + trackUniformValues()
            + Map3DStreetLight.row(signalClock?.region ?? .taiwan, surface: surfaceWeather.surface.shown, warmGlow: Map3DNightGlow.grade(for: shown).warmGlow)
            + Map3DCamera.nearTreeRow(height: nil)
    }

    private func inkUniformValues() -> [Float] {
        guard photoRenderStyle == .isometricInk else { return [Float](repeating: 0, count: 8) }
        let row = isometricInkConfig.uniformRow()
        let col = isometricInkConfig.inkUniformRow()
        return [row.x, row.y, row.z, row.w, col.x, col.y, col.z, col.w]
    }

    private func clayUniformValues() -> [Float] {
        clayOverviewConfig.uniformFloats(enabled: showsClayOverview)
    }

    /// Decision 1966: the track's rhythm under the followed train.
    private func trackUniformValues() -> [Float] {
        Map3DSpeedSense.trackRow(follow: following, speed: speedSense.speed, clayOverview: showsClayOverview,
                                 reduceMotion: reduceMotion || UIAccessibility.isReduceMotionEnabled)
    }

    /// Decision 485: watches the main run loop while the view is in a
    /// window: first after it wakes, last before it waits.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        for observer in mainObservers { CFRunLoopObserverInvalidate(observer) }
        mainObservers = []
        mainAwake = nil
        updatePace()
        guard window != nil else { return }
        warmUpPipelines()
        let woke = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, CFIndex.min) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.mainAwake = CACurrentMediaTime() }
        }
        let waits = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { [weak self] _, _ in
            MainActor.assumeIsolated {
                guard let self, let awake = self.mainAwake else { return }
                self.mainAwake = nil
                let busy = CACurrentMediaTime() - awake
                self.mainBusy = (self.mainBusy.total + busy, max(self.mainBusy.longest, busy))
            }
        }
        mainObservers = [woke, waits].compactMap { $0 }
        for observer in mainObservers { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
    }

    /// Decision 2311: draws one small square with each of the pipelines a
    /// first scene takes, into a picture of its own nobody sees, while the
    /// scene is still being built; the main thread does not wait for it.
    /// At a set moment (``Map3DWarmUp/step``), and nothing the view draws
    /// later is changed by it. Without a device or any of what it needs,
    /// nothing is drawn, and the map is drawn as before.
    private func warmUpPipelines() {
        guard !isAppAway, UIApplication.shared.applicationState != .background else { return }
        restoreDeferredGPUWork()
        guard warmUp.begins(onScreen: window != nil, hasScene: !chunks.isEmpty, isCapturing: !captures.isEmpty),
              let device, let noSunMap else { return }
        func target(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Map3DWarmUp.side, height: Map3DWarmUp.side,
                                                                      mipmapped: false)
            if sampleCount > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = sampleCount
            }
            descriptor.usage = .renderTarget
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        let square = Map3DWarmUp.mesh(before: camera)
        guard let colour = target(colorPixelFormat), let depth = target(depthStencilPixelFormat),
              let compact = Self.makeIndexedMesh(square, device: device), let packed = Self.makeInstancedMesh(square, device: device),
              let instance = Self.makeBuffer([Map3DWarmUp.instance.packed], device: device),
              let commands = queue.makeCommandBuffer() else { return }
        let uniforms = uniformValues(camera.relative(), seconds: Map3DWarmUp.step, sun: nil)
        let offscreen = MTLRenderPassDescriptor()
        offscreen.colorAttachments[0].texture = colour
        offscreen.colorAttachments[0].loadAction = .clear
        offscreen.colorAttachments[0].storeAction = .dontCare
        offscreen.depthAttachment.texture = depth
        offscreen.depthAttachment.loadAction = .clear
        offscreen.depthAttachment.storeAction = .dontCare
        offscreen.depthAttachment.clearDepth = 0
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: offscreen) else { return }
        encoder.setDepthStencilState(shadowDepthState)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.none)
        encoder.setFragmentTexture(surfaces, index: 0)
        encoder.setFragmentTexture(noSunMap, index: 1)
        uniforms.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            encoder.setVertexBytes(base, length: bytes.count, index: 1)
            encoder.setFragmentBytes(base, length: bytes.count, index: 1)
        }
        func draw(_ mesh: IndexedMesh, with pipelines: [MTLRenderPipelineState]) {
            for pipeline in pipelines {
                encoder.setRenderPipelineState(pipeline)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indexCount, indexType: mesh.indexType, indexBuffer: mesh.indices,
                                              indexBufferOffset: 0)
            }
        }
        // The chunks and their shadows, then what is drawn as instances.
        Self.bindVertices(compact.vertices, placesOffset: compact.placesOffset, to: encoder)
        draw(compact, with: [specialized.chunkFull, specialized.chunkFull1Tap, specialized.chunkNoShadow, specialized.chunkNoShadowLite,
                             chunkShadowPipeline])
        encoder.setVertexBuffer(packed.vertices, offset: 0, index: 0)
        encoder.setVertexBuffer(instance, offset: 0, index: 2)
        encoder.setVertexBuffer(paintLUTBuffer, offset: 0, index: 3)
        draw(packed, with: [specialized.trainHero, specialized.trainHeroNoShadow, specialized.propOpaque, specialized.streetLifeLite])
        encoder.endEncoding()
        commitTracked(commands)
    }

    private func record(cpu: Double, wait: Double, drawCalls: Int, triangles: Int, scene: Int, rest: Int) {
        frames += 1
        cpuTimes.append(cpu)
        waitTimes.append(wait)
        lastCounts = (drawCalls, triangles, scene, rest)
        let now = CACurrentMediaTime()
        guard now - lastStats >= 0.5 else { return }
        let gpu = gpuTimes.withLock { times in
            let taken = times
            times.removeAll()
            return taken
        }
        let stats = Stats(
            framesPerSecond: Double(frames) / (now - lastStats),
            cpuMilliseconds: Self.median(cpuTimes) * 1_000,
            waitMilliseconds: Self.median(waitTimes) * 1_000,
            gpuMilliseconds: Self.median(gpu) * 1_000,
            mainMilliseconds: frames > 0 ? mainBusy.total / Double(frames) * 1_000 : 0,
            mainLongestMilliseconds: mainBusy.longest * 1_000,
            drawCalls: lastCounts.drawCalls,
            triangles: lastCounts.triangles,
            people: lastLife.people,
            vehicles: lastLife.vehicles,
            streetDetail: streetDetail,
            level: level,
            drawScale: Double(contentScaleFactor),
            underground: underground.isUnderground,
            aim: preferredFramesPerSecond,
            drawnHour: shown.hour,
            drawnNight: shown.night,
            drawnLights: shown.lights,
            modelMegabytes: Double(models?.buffers.bytes ?? 0) / 1_048_576,
            modelsMade: models?.buffers.made ?? 0,
            models: models?.buffers.count ?? 0,
            sceneChunks: chunks.count,
            sceneMegabytes: Double(heldBytes) / 1_048_576,
            placingLongestMilliseconds: placingLongest * 1_000,
            sceneTriangles: lastCounts.scene,
            restTriangles: lastCounts.rest,
            sunMapTriangles: sunMapTriangles,
            lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
        // Decision 417: a step down while the device cannot keep up, a
        // step up once it has for a while.
        // Decision 417: the CPU's and the GPU's times say what to step down.
        // Playable 3D (Step 1): skip recording while intentionally frame-paced
        // (sheet covered or paused-idle) so throttling never causes false step-downs.
        // Decision 1451: nor while the scene is still being built (no
        // chunks yet): the frames are slow for the build, not the look.
        // Decision 1893: nor while the map rests, saves power or is hot; while
        // the frames lag, against the rate they lag behind.
        let sample = Map3DLoadGovernor.Sample(framesPerSecond: stats.framesPerSecond, aim: Double(governorAim ?? preferredFramesPerSecond),
                                              cpuMilliseconds: stats.cpuMilliseconds, gpuMilliseconds: stats.gpuMilliseconds,
                                              drawingStreets: lastLife.people + lastLife.vehicles > 0)
        if load.record(sample, chunks: chunks.count, framePacingThrottled: governorAim == nil) {
            rememberRung()
        }
        // Decision 2001: and what lasts, a tier of the views that follow.
        if ride.record(Map3DLoadGovernor.shouldSample(chunks: chunks.count, framePacingThrottled: governorAim == nil) ? sample : nil,
                       heat: pacing.heat, lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, at: Date().timeIntervalSince1970) {
            rememberRide()
        }
        // Decision 460: a step down when little memory is left, before the
        // system's warning.
        if memoryWatch.record(available: UInt64(os_proc_available_memory()), tier: FrameTimeRecorder.memoryTier) {
            relieveMemory()
        }
        // Low Power Mode and the heat change while the map is open.
        applyQuality()
        startMeasuring(at: now)
        onStats?(stats)
    }

    /// The half second of measurements begins anew.
    private func startMeasuring(at now: CFTimeInterval) {
        frames = 0
        gpuTimes.withLock { $0.removeAll() }
        cpuTimes.removeAll()
        waitTimes.removeAll()
        mainBusy = (0, 0)
        placingLongest = 0
        lastStats = now
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[values.count / 2]
    }
}

extension Map3DQuality {
    /// Decision 365: what this device starts with until the player
    /// chooses: Off on a GPU older than the A14's (the Simulator is no old
    /// phone, so it starts on Automatic).
    static let forThisDevice: Map3DQuality = {
        #if targetEnvironment(simulator)
        return .automatic
        #else
        guard let device = MTLCreateSystemDefaultDevice() else { return .off }
        return startingChoice(gpuFamily: Map3DMetalView.appleFamily(of: device))
        #endif
    }()

    /// Decision 610 續 (review L12-1): the tier of the GPU every 3D view
    /// draws with (``Map3DMetalView/tier(of:)``).
    static let systemDeviceTier: Map3DDeviceTier? = MTLCreateSystemDefaultDevice().flatMap(Map3DMetalView.tier(of:))

    /// Decision 610 續 (review L12-1): whether a scene built now keeps the
    /// real buildings' street fronts: only when the 3D look chosen in
    /// Settings may draw them on this device.
    /// Decision 1166: the choice kept until a setting changes
    /// (``SettingsCache``); every scene key asks.
    static var scenesKeepFacades: Bool {
        let chosen = SettingsCache.shared.string(forKey: key).flatMap(Map3DQuality.init(rawValue:)) ?? forThisDevice
        return Map3DRealFacade.mayDraw(quality: chosen.drawn, device: systemDeviceTier)
    }
}

/// Decision 403 (續二): a frame copied out of the 3D map's drawable
/// (``Map3DMetalView/capture(_:)``), read once the GPU has written it.
private final class Map3DCapturedFrame: @unchecked Sendable {
    private let buffer: MTLBuffer
    private let width: Int
    private let height: Int
    private let bytesPerRow: Int

    init(buffer: MTLBuffer, width: Int, height: Int, bytesPerRow: Int) {
        self.buffer = buffer
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
    }

    /// The frame as a picture: the drawable's blue, green, red and an alpha
    /// the opaque layer ignores, in sRGB.
    func image(scale: CGFloat) -> UIImage? {
        let data = Data(bytes: buffer.contents(), count: bytesPerRow * height)
        guard let provider = CGDataProvider(data: data as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }
}

/// Decision 1186 (`TRAIN-SIM-3D-CAB`): lazily uploads and renders the active 3D train cab interior,
/// cross-platform windshield droplet glass, and animated windshield wipers into reversed-Z `[0.991, 1.0]`.
private final class Map3DCabDrawing {
    let device: MTLDevice
    let cabPipeline: MTLRenderPipelineState
    let windshieldPipeline: MTLRenderPipelineState
    let opaqueDepth: MTLDepthStencilState
    let glassDepth: MTLDepthStencilState
    private var buffers: [Map3DCabVariant: (buffer: MTLBuffer, vertexCount: Int)] = [:]
    private var uniformFloats: [Float] = []

    private init(device: MTLDevice, cabPipeline: MTLRenderPipelineState, windshieldPipeline: MTLRenderPipelineState,
                 opaqueDepth: MTLDepthStencilState, glassDepth: MTLDepthStencilState) {
        self.device = device
        self.cabPipeline = cabPipeline
        self.windshieldPipeline = windshieldPipeline
        self.opaqueDepth = opaqueDepth
        self.glassDepth = glassDepth
    }

    static func make(device: MTLDevice, library: MTLLibrary, vertexDescriptor: MTLVertexDescriptor,
                     opaqueDepth: MTLDepthStencilState, samples: Int) -> Map3DCabDrawing? {
        guard let cabVertex = library.makeFunction(name: "map3dCabVertex"),
              let cabFragment = library.makeFunction(name: "map3dCabFragment"),
              let glassVertex = library.makeFunction(name: "map3dWindshieldVertex"),
              let glassFragment = library.makeFunction(name: "map3dWindshieldFragment")
        else { return nil }

        let cabDescriptor = MTLRenderPipelineDescriptor()
        cabDescriptor.vertexFunction = cabVertex
        cabDescriptor.fragmentFunction = cabFragment
        cabDescriptor.vertexDescriptor = vertexDescriptor
        cabDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        cabDescriptor.depthAttachmentPixelFormat = .depth32Float
        cabDescriptor.rasterSampleCount = samples

        let glassDescriptor = MTLRenderPipelineDescriptor()
        glassDescriptor.vertexFunction = glassVertex
        glassDescriptor.fragmentFunction = glassFragment
        glassDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        glassDescriptor.colorAttachments[0].isBlendingEnabled = true
        glassDescriptor.colorAttachments[0].rgbBlendOperation = .add
        glassDescriptor.colorAttachments[0].alphaBlendOperation = .add
        glassDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        glassDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        glassDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .zero
        glassDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
        glassDescriptor.depthAttachmentPixelFormat = .depth32Float
        glassDescriptor.rasterSampleCount = samples

        let glassDepthDescriptor = MTLDepthStencilDescriptor()
        glassDepthDescriptor.depthCompareFunction = .greater
        glassDepthDescriptor.isDepthWriteEnabled = false

        guard let cabPipeline = try? device.makeRenderPipelineState(descriptor: cabDescriptor),
              let windshieldPipeline = try? device.makeRenderPipelineState(descriptor: glassDescriptor),
              let glassDepth = device.makeDepthStencilState(descriptor: glassDepthDescriptor)
        else { return nil }

        return Map3DCabDrawing(device: device, cabPipeline: cabPipeline, windshieldPipeline: windshieldPipeline,
                               opaqueDepth: opaqueDepth, glassDepth: glassDepth)
    }

    /// Decision 2364: lets go of every cab's buffer but `variant`'s, which
    /// the next frame would read from the app's files again.
    func release(keeping variant: Map3DCabVariant?) {
        buffers = buffers.filter { $0.key == variant }
    }

    private func meshBuffer(for variant: Map3DCabVariant) -> (buffer: MTLBuffer, vertexCount: Int)? {
        if let cached = buffers[variant] { return cached }
        // Decision 2311: its vertices go once they are in the buffer.
        guard let model = Map3DCabModels.modelToUpload(for: variant), !model.vertices.isEmpty else { return nil }
        let byteCount = model.vertices.count * MemoryLayout<Map3DVertex>.stride
        guard let buffer = model.vertices.withUnsafeBytes({ bytes -> MTLBuffer? in
            guard let base = bytes.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
        }) else { return nil }
        let entry = (buffer, model.vertices.count)
        buffers[variant] = entry
        return entry
    }

    func draw(variant: Map3DCabVariant, encoder: MTLRenderCommandEncoder, camera: Map3DCamera, lighting: Map3DLighting,
              rain: Map3DRain, underground: Bool, reduceMotion: Bool, shift: Map3DSpeedSense.CabShift, at now: CFTimeInterval) -> (drawCalls: Int, triangles: Int) {
        guard let mesh = meshBuffer(for: variant) else { return (0, 0) }
        let spec = variant.spec
        let state = Map3DCabWindshieldState(
            rainAmount: Float(rain.amount),
            isSnow: rain.snow,
            isUnderground: underground,
            reduceMotion: reduceMotion,
            elapsedSeconds: now
        )
        let packedWipers = Map3DCabWindshieldGeometry.shaderWipers(for: spec, state: state)
        let wiperVertices = Map3DCabWindshieldGeometry.wiperVertices(for: spec, state: state)

        // Decision 1971: the cab a few millimetres off its place round the
        // eye, its glass and wipers with it.
        let heading = camera.heading + shift.turn
        let eye = shift.eye(spec.eyeOffset)
        let forward = SIMD3<Float>(sinf(heading), 0, -cosf(heading))
        let left = SIMD3<Float>(-cosf(heading), 0, -sinf(heading))
        let nightMix = max(lighting.night, underground ? 1.0 : 0.0)
        let frame = spec.windshield
        let topDelta = SIMD3<Float>(frame.topX - frame.bottomX, 0, frame.topZ - frame.bottomZ)

        // Decision 2364: in one array kept from frame to frame.
        uniformFloats.removeAll(keepingCapacity: true)
        uniformFloats += camera.cabViewProjection().columns
        uniformFloats += [forward.x, forward.y, forward.z, nightMix]
        uniformFloats += [left.x, left.y, left.z, state.activeRainIntensity]
        uniformFloats += [eye.x, eye.y, eye.z, Float(now.truncatingRemainder(dividingBy: 3_600.0))]
        uniformFloats += [lighting.sunDirection.x, lighting.sunDirection.y, lighting.sunDirection.z, state.wipersAreActive ? 1.0 : 0.0]
        uniformFloats += [lighting.sunLight.x, lighting.sunLight.y, lighting.sunLight.z, 1.0]
        uniformFloats += [lighting.skyLight.x, lighting.skyLight.y, lighting.skyLight.z, 1.0]
        uniformFloats += [lighting.groundLight.x, lighting.groundLight.y, lighting.groundLight.z, 1.0]
        uniformFloats += Map3DNightGlow.grade(for: lighting).floats
        uniformFloats += [frame.bottomX, frame.rightY, frame.bottomZ, packedWipers.glassSizeMetres.width]
        uniformFloats += [topDelta.x, topDelta.y, topDelta.z, packedWipers.glassSizeMetres.height]
        uniformFloats += [packedWipers.pivot0.xMetres, packedWipers.pivot0.yMetres, packedWipers.pivot0.lengthMetres, packedWipers.pivot0.angle]
        uniformFloats += [packedWipers.pivot1.xMetres, packedWipers.pivot1.yMetres, packedWipers.pivot1.lengthMetres, packedWipers.pivot1.angle]
        uniformFloats += [
            packedWipers.pivot0.topHung,
            packedWipers.pivot1.topHung,
            state.isReturningStroke ? 1.0 : 0.0,
            spec.wipers.first?.maxSweepRadians ?? 0.56,
        ]

        var drawCalls = 0
        var triangles = 0
        uniformFloats.withUnsafeBytes { uniformBytes in
            guard let uniformBase = uniformBytes.baseAddress else { return }

            // 1. Opaque cab interior (console, pillars, brow, gauges) into reversed-Z [0.991, 1.0].
            encoder.setRenderPipelineState(cabPipeline)
            encoder.setDepthStencilState(opaqueDepth)
            encoder.setFrontFacing(.counterClockwise)
            encoder.setCullMode(.none)
            encoder.setVertexBytes(uniformBase, length: uniformBytes.count, index: 1)
            encoder.setFragmentBytes(uniformBase, length: uniformBytes.count, index: 1)
            encoder.setVertexBuffer(mesh.buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.vertexCount)
            drawCalls += 1
            triangles += mesh.vertexCount / 3

            // 2. Windshield glass sheen + procedural raindrops, depth-clipped behind cab frames.
            encoder.setRenderPipelineState(windshieldPipeline)
            encoder.setDepthStencilState(glassDepth)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            drawCalls += 1
            triangles += 2

            // 3. Animated wiper arms & blades cleanly sweeping over the windshield droplets.
            if !wiperVertices.isEmpty {
                encoder.setRenderPipelineState(cabPipeline)
                encoder.setDepthStencilState(opaqueDepth)
                wiperVertices.withUnsafeBytes { wiperBytes in
                    guard let wiperBase = wiperBytes.baseAddress else { return }
                    encoder.setVertexBytes(wiperBase, length: wiperBytes.count, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: wiperVertices.count)
                }
                drawCalls += 1
                triangles += wiperVertices.count / 3
            }
        }
        return (drawCalls, triangles)
    }
}

// BEGIN NATIVE GLASS PIPELINE — the macOS Metal test compiles this exact block.
private struct Map3DGlassPipeline {
    let pipeline: MTLRenderPipelineState
    let depth: MTLDepthStencilState

    static func make(device: MTLDevice, library: MTLLibrary, vertexDescriptor: MTLVertexDescriptor, samples: Int) -> Map3DGlassPipeline? {
        guard let vertex = library.makeFunction(name: "map3dVertex"),
              let fragment = library.makeFunction(name: "map3dTransparentGlassFragment") else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.vertexDescriptor = vertexDescriptor
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.rasterSampleCount = samples
        descriptor.isAlphaToCoverageEnabled = false
        let colour = descriptor.colorAttachments[0]!
        colour.isBlendingEnabled = true
        colour.rgbBlendOperation = .add
        colour.alphaBlendOperation = .add
        colour.sourceRGBBlendFactor = .sourceAlpha
        colour.destinationRGBBlendFactor = .oneMinusSourceAlpha
        colour.sourceAlphaBlendFactor = .one
        colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .greater
        depth.isDepthWriteEnabled = false
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
              let state = device.makeDepthStencilState(descriptor: depth) else { return nil }
        return Map3DGlassPipeline(pipeline: pipeline, depth: state)
    }
}
// END NATIVE GLASS PIPELINE

/// WURI-FPS (decision 1027): makes a streamed block's chunks ready to draw
/// on the thread that built them. A device's buffers are made from any
/// thread (Metal's resource creation is thread-safe), as
/// ``Map3DModelBuffers`` makes the models'.
final class Map3DChunkMaker: @unchecked Sendable {
    private let device: MTLDevice

    init(device: MTLDevice) {
        self.device = device
    }

    func make(_ chunks: [Map3DScene.Chunk]) -> Map3DReadyChunks {
        Map3DReadyChunks(chunks: chunks.compactMap { Map3DMetalView.makeChunk($0, device: self.device) },
                         platforms: Map3DTrainDoors.StreamedPlatforms(chunks))
    }

    /// Decision 1408: the same for a streamed block, whose chunks nothing
    /// else holds: each one's vertices are let go as soon as its buffers
    /// are made (``Map3DStreaming/handOver(_:to:)``), so the block does not
    /// stand twice over, as built and as buffers, while the last are made
    /// and until the main thread takes it. `chunks` is left empty.
    func make(consuming chunks: inout [Map3DScene.Chunk]) -> Map3DReadyChunks {
        // The guides first: read from every chunk while they are all there.
        let platforms = Map3DTrainDoors.StreamedPlatforms(chunks)
        let made = Map3DStreaming.handOver(&chunks) { Map3DMetalView.makeChunk($0, device: self.device) }
        return Map3DReadyChunks(chunks: made, platforms: platforms)
    }
}

/// WURI-FPS (decision 1027): a block's chunks made ready to draw, handed
/// to the main thread once; nothing touches them on the way.
struct Map3DReadyChunks: @unchecked Sendable {
    let chunks: [Map3DMetalView.Chunk]
    /// Decision 1325: the platform guides the chunks carry, worked out
    /// where they were built and placed with them.
    var platforms = Map3DTrainDoors.StreamedPlatforms()

    /// The chunks at `keys` alone, with their guides.
    func only(_ keys: Set<Map3DStreaming.Key>) -> Map3DReadyChunks {
        Map3DReadyChunks(chunks: chunks.filter { keys.contains(Map3DStreaming.Key(column: $0.column, row: $0.row)) },
                         platforms: platforms.restricted(to: keys))
    }
}

private extension Map3DMetalView {
    struct SpecializedPipelines {
        let chunkFull: MTLRenderPipelineState
        let chunkFull1Tap: MTLRenderPipelineState
        let chunkNoShadow: MTLRenderPipelineState
        let chunkNoShadowLite: MTLRenderPipelineState
        let farBoxShadow: MTLRenderPipelineState
        let farBoxNoShadow: MTLRenderPipelineState
        let trainHero: MTLRenderPipelineState
        let trainHeroNoShadow: MTLRenderPipelineState
        let propOpaque: MTLRenderPipelineState
        let streetLifeLite: MTLRenderPipelineState
    }

    struct Map3DShaderConstants {
        var enableSunShadow = true
        var shadowSingleTap = false
        var enableReflections = true
        var enableDetailTex = true
        var enableSurfaceArray = true
        var enableAlphaDiscard = false
        var enableRevealDither = false
        var enableSeeThrough = false
        var enableShadowHeightGuard = false
        var enableBackfaceTint = false

        func makeValues() -> MTLFunctionConstantValues {
            let values = MTLFunctionConstantValues()
            var b0 = enableSunShadow
            var b1 = shadowSingleTap
            var b2 = enableReflections
            var b3 = enableDetailTex
            var b4 = enableSurfaceArray
            var b5 = enableAlphaDiscard
            var b6 = enableRevealDither
            var b7 = enableSeeThrough
            var b8 = enableShadowHeightGuard
            var b9 = enableBackfaceTint
            values.setConstantValue(&b0, type: .bool, index: 0)
            values.setConstantValue(&b1, type: .bool, index: 1)
            values.setConstantValue(&b2, type: .bool, index: 2)
            values.setConstantValue(&b3, type: .bool, index: 3)
            values.setConstantValue(&b4, type: .bool, index: 4)
            values.setConstantValue(&b5, type: .bool, index: 5)
            values.setConstantValue(&b6, type: .bool, index: 6)
            values.setConstantValue(&b7, type: .bool, index: 7)
            values.setConstantValue(&b8, type: .bool, index: 8)
            values.setConstantValue(&b9, type: .bool, index: 9)
            return values
        }
    }

    static func isBackfaceTintEnabled(arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.contains("--backface-tint")
    }

    final class Map3DShaderArchiveBox: @unchecked Sendable {
        static let queue = DispatchQueue(label: "com.railwaygame.map3d.shaderArchive", qos: .utility)

        private let archive: MTLBinaryArchive
        private let descriptors: [MTLRenderPipelineDescriptor]
        private let destinationURL: URL

        init(archive: MTLBinaryArchive, descriptors: [MTLRenderPipelineDescriptor], destinationURL: URL) {
            self.archive = archive
            self.descriptors = descriptors
            self.destinationURL = destinationURL
        }

        func serialize() {
            let fileManager = FileManager.default
            let directory = destinationURL.deletingLastPathComponent()
            guard (try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return }
            let tempPrefix = ".\(destinationURL.lastPathComponent).tmp."
            if let existing = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
                for url in existing {
                    let name = url.lastPathComponent
                    let isOldCache = url.pathExtension == "metallibcache" && name != destinationURL.lastPathComponent
                    let isStaleTemp = name.hasPrefix(tempPrefix) || name.contains(".metallibcache.tmp.")
                    if isOldCache || isStaleTemp {
                        try? fileManager.removeItem(at: url)
                    }
                }
            }
            for descriptor in descriptors {
                try? archive.addRenderPipelineFunctions(descriptor: descriptor)
            }
            let tempURL = directory.appendingPathComponent("\(tempPrefix)\(UUID().uuidString)")
            defer { try? fileManager.removeItem(at: tempURL) }
            do {
                try archive.serialize(to: tempURL)
                _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
            } catch {
                // Keep any valid prior archive untouched; defer removes tempURL.
            }
        }
    }

    static func sanitizedCacheComponent(_ raw: String, fallback: String) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            if scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_") {
                return Character(scalar)
            }
            return "-"
        }
        let joined = String(scalars).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return joined.isEmpty ? fallback : joined
    }

    static func shaderArchiveURL(deviceName: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent("Map3DShaders", isDirectory: true)
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            ?? "dev"
        let buildPart = sanitizedCacheComponent(build, fallback: "dev")
        let gpuPart = sanitizedCacheComponent(deviceName, fallback: "gpu")
        // Decision 1217 (PR 2B): version tag invalidates older cached vertex pipelines
        // built before `map3dInstancedVertex` / `map3dSunDepthInstancedVertex` switched
        // to 32-byte `Map3DPackedVertexIn` and full-pipeline FP16 textures.
        // Decision 2302: and before the chunks' switched to 24 bytes;
        // decision 2530: and to 20.
        return directory.appendingPathComponent("\(buildPart)-p20-\(gpuPart).metallibcache")
    }
}
