import Foundation
import GameCore
import GamePresentation
import UIKit

/// The trains between ticks (decision 182), read once a frame by the Metal
/// view: the last tick's motion and the bodies' heights. Not observed:
/// the view draws every frame anyway.
@MainActor
final class Map3DTrainFeed {
    private var motion = TrainMotion()
    private var heights = Map3DTrains.Heights()
    private var palette: LinePalette = .standard
    /// Decision 2452: the colour each line is drawn in where the palette
    /// gives it another than its own, as the 2D map draws it.
    private var lineColours: [LineID: Int] = [:]
    /// Decision 259: the stations' crowds, as the world's passengers say.
    private var activity = Map3DStreetLife.Activity()
    /// Decision 2330: the streets with the traffic the player chose.
    private let traffic = Map3DStreetLife.DensityLayer()
    /// Decision 314: what the trains' labels say.
    private var labels = Map3DTrainLabels(infos: [:])
    /// Playable 3D (Step 1): the latest player train heads drawn by the Metal
    /// frame, reused for screen-space tap-to-follow hit-testing.
    private var lastHeads: [Map3DTrains.Head] = []
    /// Decision 339: the clock the real trains are drawn at, `nil` while
    /// they are hidden, and whether they glide between ticks.
    private var realClock: RealTrainClock?
    private var realGlides = true
    /// REAL-CAR-LENGTH (decision 399, later): the model pack the real
    /// trains were last drawn with, so the follow camera lays their cars
    /// at the same lengths.
    private var realModels: Map3DModelPack?
    /// Decision 400, 10i-6: the player's bus routes, the clock their buses
    /// are drawn at and the routes laid in the scene, laid again when the
    /// routes or the scene change (off the main actor, decision 424's
    /// second sequel).
    private var busWorld: GameWorld?
    private var busPalette: LinePalette = .standard
    private var busRoads: BusRoads?
    private var busSignature: Map3DBuses.Signature?
    private var busClock: RealTrainClock?
    private var busGlides = true
    private let buses = Map3DBuses.Layer()
    /// Decision 575 續 (CABLEMAP): the player's cable cars laid in the
    /// scene, laid again when the cable cars or the scene change.
    private var cableways: Map3DCableways?
    private var cablewaysScene: (x: Double, y: Double)?
    /// Decision 585 PR-3 (FERRY3): the player's ferries laid in the
    /// scene, laid again when the routes or the scene change.
    private var ferries: Map3DFerries?
    private var ferriesScene: (x: Double, y: Double)?
    /// Decision 696: the railway museum's exhibits laid in the scene, laid
    /// again when they or the scene change.
    private var museum: Map3DRailwayMuseum.Laid?
    private var museumKey: (exhibits: [TrainType], x: Double, y: Double)?
    /// Decision 699: the airfields laid in the scene for their aircraft,
    /// laid again when the scene or the world's airports change, and the
    /// day's flights, counted again each game day.
    /// Decision 713: laid off the main actor, none drawn until they are.
    private let aircraft = Map3DAircraft.Layer()
    private var aircraftSerial = 0
    private var airTraffic: Map3DAircraft.Traffic?
    /// Review L19, P2-3: the day whose flights are being counted off the
    /// main actor (counting them builds the passenger graph), and which
    /// airfields they are for; the last day's are drawn until they are in.
    private var airTrafficAsked: (day: Int64, serial: Int, routes: Int)?
    /// Decision 2585: holds a detached task behind a lock so teardown cancels
    /// it without referencing `@MainActor`-isolated state from `deinit`.
    private final class DetachedTaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?

        func replace(with next: Task<Void, Never>?) {
            let previous: Task<Void, Never>?
            lock.lock()
            previous = task
            task = next
            lock.unlock()
            previous?.cancel()
        }

        func clear() {
            lock.lock()
            task = nil
            lock.unlock()
        }

        func cancel() {
            replace(with: nil)
        }

        deinit {
            task?.cancel()
        }
    }
    private let airTrafficTask = DetachedTaskBox()
    private let measuringTask = DetachedTaskBox()
    /// Decision 733: with the open cities' own. REVIEW-L27 P3-1
    /// (MAP-PACK-ONCE): read again when a map pack download is taken or
    /// forgotten (``MapPackDownloads/changes``), so Hong Kong's airport
    /// comes from the pack downloaded after the first read.
    private static var airfields: RealAirfields? {
        let changes = MapPackDownloads.changes
        if let read = airfieldsRead, read.changes == changes { return read.airfields }
        let airfields = BaseMapFiles.readAirfields(BaseMapFiles.airfields)
        airfieldsRead = (changes, airfields)
        return airfields
    }
    private static var airfieldsRead: (changes: Int, airfields: RealAirfields?)?
    /// Decision 708: the real coaches and the coach stops laid in the
    /// scene (off the main actor), from the routes' file, read once off
    /// the main actor the first time a map with coach stops is drawn.
    private let coaches = Map3DCoaches.Layer()
    private static var coachRoutes: RealCoaches?
    private static var coachRoutesAsked = false
    /// Decision 400 (FOLLOWBUS): the bus the camera follows, always drawn.
    var followedBus: BusID?
    /// Decision 672: the train the camera follows, whose lamps light its
    /// tunnel ahead.
    var followedTrain: TrainID? {
        didSet { if let followedTrain { lastFollowedTrain = followedTrain } }
    }
    /// Decision 1864: the last train followed, always drawn whole: the
    /// photo mode's trackside camera (decision 1340) turns after it once it
    /// is followed no longer.
    private var lastFollowedTrain: TrainID?
    /// Decision 672: whether the cars in tunnels are kept, to be seen
    /// through the ground (``Map3DTrains/Frame/buried``).
    var buried = false
    /// Decision 795: the lines whose trains wear the Christmas livery.
    private var christmas: Set<LineID> = []
    /// Decision 2173: and those in the opening livery.
    private var opening: Set<LineID> = []
    /// Decision 2173: the opening's fireworks going up now.
    private var openingShow: Map3DOpeningShow?
    /// Decision 983: the paint each line's trains wear, by family.
    private var paints: [LineID: [String: String]] = [:]
    /// Decision 1834: the ``GameSession/trainAppearanceRevision`` whose
    /// appearances ``heights`` wears.
    private var appearanceRevision: Int?
    /// Decision 583 (CABLEFOLLOW): the cabin the camera follows, always
    /// drawn whole, its way the cable cars' ahead.
    var followedCabin: CabinID?
    /// Decision 585 PR-4 (FERRYFOLLOW): the boat the camera follows, always
    /// drawn whole, its way the ferries' ahead.
    var followedFerry: FerryBoatID?
    /// Decision 702 (FOLLOW-AIR): the flight whose aircraft the camera
    /// follows, always drawn whole; and who is told what it is doing each
    /// time that changes, `nil` once it can no longer be followed.
    var followedAircraft: Map3DAircraft.FlightID?
    var aircraftChanged: (@MainActor (Map3DAircraft.State?, Map3DAircraft.FlightID) -> Void)?
    private var aircraftTold: (flight: Map3DAircraft.FlightID, state: Map3DAircraft.State?)?
    /// Decision 686: steps the run the player drives by hand to the
    /// frame's time and says where its train is drawn; `nil` for none.
    var manualDrive: (@MainActor (Double) -> (track: ManualDriveTrack, metres: Double, length: Double, stop: Double)?)?
    /// Decision 437: told the evening garbage truck's tune as heard from
    /// the camera each frame (``GameAudio/setGarbageTruck(_:)``, which
    /// acts only on a change), `nil` when there is none near.
    var garbageTruckSound: ((Map3DGarbageTruck.Sound?) -> Void)?
    /// Decision 831: Santa's sleigh over the map on Christmas Eve, the one
    /// drawn last frame, and who is told its bells as heard from the camera
    /// (``GameAudio/setSleighBells(_:)``).
    private var santaSky = SantaFlight.Sky()
    private var santaDrawn: Map3DAircraft.Drawn?
    /// Decision 1954 (SANTA-DRONE): the sleigh the player flies; and the
    /// pass flying meanwhile, which is not drawn again after it.
    let santaDrone = Map3DSantaDroneControl()
    private var santaPassed: Map3DAircraft.FlightID?
    /// Decision 2016: the event's dates, read once a second as it flies.
    private var santaEvent = SantaSleighDrone.Event()
    var sleighBells: ((SantaFlight.Sound?) -> Void)?
    /// Decision 1180: triggers when an opposing train sweeps past the followed train at speed.
    var onPassingTrain: (@MainActor () -> Void)?
    /// Decision 1180: spatial station crowd murmur near platform geometry in 3D view.
    var nearbyStationAmbience: (@MainActor (PlatformAmbienceSound?) -> Void)?
    private var passingDetector = TrainPassingDetector()
    /// Decision 1189: smooth cumulative travel distance per steam locomotive
    /// so CT273 rods and 4-chuff exhaust advance continuously across frames.
    private var steamTravelTracker = Map3DSteamRods.TravelTracker()
    private var lastSteamTravel: [Int: Double] = [:]
    private var allowsTrainSimAudio = false
    private var manualDriveSpeedMPS: Float?
    /// Decision 2500: the headlights and doors of the train driven by hand,
    /// as its driver's keys leave them.
    var cab = CabSwitches()
    /// Decision 1966: the followed train's top speed, m/s, and at 1× its
    /// speed by its own running curve, read with the tick.
    /// Decision 2258: and its seats.
    private var followedReading: (train: TrainID, maxSpeed: Float, speed: Float?, seats: Map3DWindowSeatConsist?)?
    /// Decision 1971: the marker posts beside the followed train's track.
    private var opticalFlow = Map3DOpticalFlow()
    /// Decision 2375: what the trains' lit destination signs say and where
    /// on each car they are, and the set whose cars are being measured now.
    private var boards = Map3DTrainBoardKeeper()
    private var measuring: String?
    private var isCabAudio = false
    private var cachedPlatformCount: Int?
    private var cachedFirstPlatformPoint: Map3DPoint?
    private var cachedLastPlatformPoint: Map3DPoint?
    private var cachedPlatformPoints: [Map3DPoint] = []
    /// Decision 1615: how far open the cutaway buildings beside the depots
    /// are, 0 closed to 1 open, at a display time (the photo mode's
    /// ``Map3DPhotoModeState/cutawayProgress(at:reduceMotion:)``); `nil`:
    /// closed.
    var cutawayProgress: (@MainActor (CFTimeInterval) -> Float)?
    /// Track and line edits can leave the train glide unchanged, especially
    /// while paused. Read the live command revision even between glide updates.
    private weak var cutawaySession: GameSession?
    private var cutawayMinute: Int64?
    private var cutawayReading: (minute: Int64, revision: Int)?
    private var cutawayBands: [Map3DCutawayStatus] = []
    /// Decision 1615: each building made once for the wall lamps it shows,
    /// and each one stood in the scene, its body and closed roof placed.
    private struct CutawayKey: Hashable {
        let facility: Map3DCutawayFacilityKind
        let bands: [Map3DCutawayStatus]
    }
    private struct PlacedCutaway {
        let key: CutawayKey
        let assembly: Map3DCutawayAssembly
        let body: Map3DMesh
        let closedRoof: Map3DMesh
    }
    private var cutawayAssemblies: [CutawayKey: Map3DCutawayAssembly] = [:]
    private var placedCutaways: [Map3DCutawayPlacement: PlacedCutaway] = [:]

    /// Decision 485: the glide and the heights the tick worked out off
    /// the main actor (the glide shared with the 2D map under this one),
    /// not worked out again here at every tick.
    func update(session: GameSession, palette: LinePalette) {
        let world = session.map3DWorld
        motion = session.trainMotion(after: motion, at: Date().timeIntervalSinceReferenceDate)
        heights = session.map3DTrainHeights()
        wearAppearances(of: session)
        self.palette = palette
        lineColours = palette.mapColours(for: world.lines)
        christmas = session.christmasLiveryLines
        opening = session.openingLiveryLines
        paints = session.trainPaints
        activity = Map3DStreetLife.Activity(world: world)
        labels = Map3DTrainLabels(world: world)
        allowsTrainSimAudio = !world.clock.isPaused && world.clock.speed.tenthsPerTick <= GameSpeed.x60.tenthsPerTick
        manualDriveSpeedMPS = session.manualDriveReading.map { Float($0.speed) / 3.6 }
        followedReading = followedTrain.flatMap { world.train(id: $0) }.map { train in
            (train.id, Float(train.performance.topSpeed) / 3.6,
             world.clock.speed == .x1 ? Float(world.trainSpeedKMH(of: train.id)) / 3.6 : nil,
             Map3DWindowSeatConsist(train: train, in: world))
        }
        isCabAudio = session.isCabView
        if cutawaySession !== session {
            cutawayReading = nil
            airTrafficTask.cancel()
            airTrafficAsked = nil
        }
        cutawaySession = session
        cutawayMinute = world.clock.now.minute
        boards.worldChanged()
    }

    /// Decision 1834: the trains of the lines given another appearance
    /// drawn as it, the rest as their own.
    private func wearAppearances(of session: GameSession) {
        appearanceRevision = session.trainAppearanceRevision
        heights = heights.wearing(session.trainAppearanceSetKeys)
    }

    /// Decision 339: the game clock the real trains are drawn at, or none
    /// when the player hides them.
    func updateRealClock(world: GameWorld, shown: Bool, glides: Bool) {
        cutawayMinute = world.clock.now.minute
        realClock = shown ? RealTrainClock(world: world, previous: realClock, time: Date().timeIntervalSinceReferenceDate) : nil
        realGlides = glides
    }

    /// Decision 400, 10i-6: the game clock the player's buses are drawn at.
    func updateBuses(world: GameWorld, palette: LinePalette, roads: BusRoads?, glides: Bool) {
        busClock = RealTrainClock(world: world, previous: busClock, time: Date().timeIntervalSinceReferenceDate)
        busGlides = glides
        busWorld = world
        busPalette = palette
        busRoads = roads
        busSignature = Map3DBuses.Signature(world: world, palette: palette, roads: roads)
    }

    /// Decision 400, 10i-6: the player's buses round the camera's target;
    /// none, or the ones laid before, while they are laid off the main
    /// actor (decision 424's second sequel).
    private func busFrame(in scene: Map3DScene, camera: Map3DCamera, detail: Map3DStreetDetail, most: Int?, now: Double) -> Map3DBuses.Frame {
        guard let world = busWorld, let signature = busSignature, let clock = busClock,
              let laid = buses.buses(signature, world: world, in: scene, palette: busPalette, roads: busRoads) else { return .init() }
        return laid.frame(second: clock.second(at: now, glides: busGlides), target: camera.target, distance: camera.distance,
                          detail: detail, most: most, followed: followedBus)
    }

    /// Decision 400 (FOLLOWBUS): where bus `id` is now, as the follow
    /// camera reads it, at the clock the buses are drawn at.
    func busPose(_ id: BusID, in scene: Map3DScene) -> Map3DFollow.Pose? {
        guard let world = busWorld, let signature = busSignature, let clock = busClock,
              let laid = buses.buses(signature, world: world, in: scene, palette: busPalette, roads: busRoads) else { return nil }
        return laid.pose(of: id, second: clock.second(at: Date().timeIntervalSinceReferenceDate, glides: busGlides))
    }

    /// Decision 400 (FOLLOWBUS): the bus drawn under the finger at
    /// (`x`, `y`), if any, for a tap on the map.
    func bus(atX x: Float, y: Float, camera: Map3DCamera, in scene: Map3DScene) -> BusID? {
        guard let world = busWorld, let signature = busSignature, let clock = busClock,
              let laid = buses.buses(signature, world: world, in: scene, palette: busPalette, roads: busRoads) else { return nil }
        return laid.bus(atX: x, y: y, camera: camera, second: clock.second(at: Date().timeIntervalSinceReferenceDate, glides: busGlides),
                        within: Map3DBuses.tapReach)
    }

    /// Decision 314: the labels of the trains whose fronts are at `heads`.
    func labels(heads: [Map3DTrains.Head], camera: Map3DCamera) -> [Map3DTrainLabels.Label] {
        lastHeads = heads
        return labels.labels(heads: heads, camera: camera)
    }

    /// Playable 3D (Step 1): the player train drawn under the finger at
    /// (`x`, `y`), if any, so tapping a train in 3D follows it directly.
    func train(atX x: Float, y: Float, camera: Map3DCamera, showsUnderground: Bool) -> TrainID? {
        Map3DTrainPick.pick(atX: x, y: y, heads: lastHeads, camera: camera, showsUnderground: showsUnderground)
    }

    /// Decision 259: the people and vehicles of `scene` now, round the
    /// camera's target; standing still with Reduce Motion on.
    /// Decision 417: the player's buses first (at most the tier's), then
    /// what `budget` leaves the streets.
    func streetLife(in scene: Map3DScene, camera: Map3DCamera, lights: Float, budget: Map3DMotionBudget) -> Map3DStreetLife.Frame {
        let detail = budget.tier?.streetDetail ?? .off
        // A day's seconds, so the clock stays precise as a Float.
        let now = Date().timeIntervalSinceReferenceDate
        let time = now.truncatingRemainder(dividingBy: 86_400)
        // Decision 437: the evening garbage truck, among the buses.
        let trucks = Map3DGarbageTruck.frame(in: scene.streetLife, camera: camera, clock: busClock, glides: busGlides, now: now,
                                             still: UIAccessibility.isReduceMotionEnabled, budget: budget)
        garbageTruckSound?(Map3DGarbageTruck.sound(of: trucks, camera: camera))
        sleighBells?(santaDrone.isFlying ? santaDrone.bells : SantaFlight.sound(of: santaDrawn, camera: camera))
        if allowsTrainSimAudio {
            nearbyStationAmbience?(PlatformAmbienceSound.ofCamera(
                camera,
                platformPoints: platformSamplePoints(in: scene),
                isCab: isCabAudio
            ))
        } else {
            nearbyStationAmbience?(nil)
        }
        let buses = busFrame(in: scene, camera: camera, detail: detail, most: budget.tier?.streetLimits.buses, now: now).adding(trucks)
        // Decision 596: while the signals change, the traffic and the
        // walkers go by the game's clock (the buses'), waiting at them.
        var signals: Double?
        if let world = busWorld, let clock = busClock, Map3DSignalTiming.changes(at: world.clock.runningSpeed) {
            signals = Double(clock.day * GameTime.secondsPerDay) + clock.second(at: now, glides: busGlides)
        }
        // Decision 2330: with the traffic the player chose in Settings.
        let streets = traffic.streets(scene.streetLife, density: .chosen())
        return streets.frame(target: camera.target, distance: camera.distance, time: time,
                             still: UIAccessibility.isReduceMotionEnabled, lights: lights, detail: detail, activity: activity,
                             buses: buses, limits: budget.limits(routeBuses: buses.instances.count), signals: signals,
                             useFarPassengerLOD: true)
    }

    /// The trains seen from `eye`, `ringed` with its ring (decision 334),
    /// their far models and boxes from `reach` (decision 417), and rigid-body
    /// micro-animations governed by `microAnim` (Phase 4b). Decision 1976:
    /// the marker posts only with `markerPosts` (``Map3DFollow/wantsMarkerPosts(reduceMotion:)``).
    func frame(in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint, target: Map3DPoint? = nil, ringed: TrainID?,
               reach: Map3DModelReach, lit: Bool = true, microAnim: Map3DMicroAnim.Budget = .off,
               streamedPlatforms: Map3DTrainDoors.StreamedPlatforms = .init(), markerPosts: Bool = false) -> Map3DTrains.Frame {
        let now = Date().timeIntervalSinceReferenceDate
        let progress = motion.isMoving ? motion.progress(at: now) : 1
        // Decision 1834: an appearance chosen, restored, bought or lost
        // since the last tick, at once, paused too.
        if let session = cutawaySession, session.trainAppearanceRevision != appearanceRevision { wearAppearances(of: session) }
        let driven = manualDrive?(now)
        // Decision 2432: each step has a function of its own, never inlined,
        // in the order drawn: in one, every step's copies of the models, the
        // world and the scene stood on the main thread's stack together.
        // Decision 1864: a train the camera cannot show is not laid, but for
        // those the camera moves to or turns after: it reads where they are
        // from this frame before it moves.
        let sight = target.flatMap { Map3DTrains.Sight(eye: eye, target: $0) }
        var frame = laidTrains(in: scene, models: models, eye: eye, ringed: ringed, reach: reach, lit: lit, microAnim: microAnim,
                               streamedPlatforms: streamedPlatforms, sight: sight, driven: driven, progress: progress, now: now)
        // Decision 2500: the driver's own switches, on the driven train.
        if let driven { frame.work(cab, on: driven.track.train, at: now) }
        if !frame.steamLocomotives.isEmpty {
            lastSteamTravel = steamTravelTracker.step(locomotives: frame.steamLocomotives, at: now)
        }
        readFollowedSpeed(into: &frame, driven: driven)
        // Decision 2503: the side the doors open on at the stop the player
        // drives to, by the platforms this frame opens the drawn doors to.
        if let session = cutawaySession, session.manualDrivePhase != nil {
            session.readManualDriveDoorSides(in: scene, motion: motion, heights: heights, models: models, streamedPlatforms: streamedPlatforms)
        }
        addTrackMarks(to: &frame, in: scene, streamedPlatforms: streamedPlatforms, markerPosts: markerPosts, driven: driven)
        addRealTrains(to: &frame, in: scene, models: models, eye: eye, reach: reach, sight: sight, now: now)
        hearPassingTrains(in: frame, isDriven: driven != nil, now: now)
        addCableways(to: &frame, in: scene, models: models, eye: eye, target: target, reach: reach, now: now)
        addFerries(to: &frame, in: scene, models: models, eye: eye, target: target, reach: reach, now: now)
        addMuseum(to: &frame, in: scene, models: models, eye: eye, reach: reach)
        addAircraft(to: &frame, in: scene, models: models, eye: eye, reach: reach, lit: lit, now: now)
        addSanta(to: &frame, in: scene, models: models, eye: eye, target: target, lit: lit)
        addCoaches(to: &frame, in: scene, models: models, eye: eye, reach: reach, now: now)
        addSceneDetails(to: &frame, in: scene, models: models, eye: eye, reach: reach, now: now)
        addMicroAnimations(to: &frame, in: scene, models: models, eye: eye, reach: reach, lit: lit, microAnim: microAnim, now: now)
        // Decision 1615: and the cutaway buildings beside the depots near
        // the eye, their roofs lifting off as the photo mode opens them.
        addCutaways(in: scene, to: &frame, eye: eye)
        addYellowTit(to: &frame, in: scene, models: models, eye: eye, target: target, lit: lit, now: now)
        return frame
    }

    // MARK: The steps of a frame (decision 2432)

    /// The run the player drives by hand, as ``manualDrive`` says it.
    private typealias Driven = (track: ManualDriveTrack, metres: Double, length: Double, stop: Double)

    /// The player's trains between ticks.
    @inline(never)
    private func laidTrains(in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint, ringed: TrainID?, reach: Map3DModelReach, lit: Bool,
                            microAnim: Map3DMicroAnim.Budget, streamedPlatforms: Map3DTrainDoors.StreamedPlatforms,
                            sight: Map3DTrains.Sight?, driven: Driven?, progress: Double, now: Double) -> Map3DTrains.Frame {
        // Decision 686: the train driven by hand where the player has
        // driven it, at its track's heights there.
        var motion = motion, heights = heights
        if let driven {
            motion = motion.driving(on: driven.track, metres: driven.metres)
            heights = heights.driving(on: driven.track, metres: driven.metres, length: driven.length)
        }
        // Decision 1864: those the camera moves to or turns after are laid all
        // the same.
        let keeping = Set([followedTrain, lastFollowedTrain, driven?.track.train].compactMap { $0 })
        return Map3DTrains.frame(motion, progress: progress, heights: heights, in: scene, models: models, eye: eye, palette: palette,
                                 lineColours: lineColours, ringed: ringed, reach: reach, buried: buried, headlamp: followedTrain, headlampOff: driven != nil && cab.headlightsOff, christmas: christmas,
                                 opening: opening, paints: paints, second: now, lit: lit, microAnim: microAnim, steamTravel: lastSteamTravel,
                                 streamedPlatforms: streamedPlatforms, sight: sight, keeping: keeping)
    }

    /// The speed of the train followed.
    @inline(never)
    private func readFollowedSpeed(into frame: inout Map3DTrains.Frame, driven: Driven?) {
        // Decision 1966: how fast the train followed runs and can run. One
        // driven by hand is laid where it is with no glide, so its drawn
        // speed was 0 however fast it went; and at 1× a glide's length over
        // the second it took wavers by the tick, which a camera would show.
        if let followedTrain, let head = frame.heads.firstIndex(where: { $0.train == followedTrain }) {
            if let reading = followedReading, reading.train == followedTrain {
                frame.heads[head].maxSpeed = reading.maxSpeed
                frame.heads[head].seats = reading.seats
                if let speed = reading.speed, frame.heads[head].speed > 0 { frame.heads[head].speed = speed }
            }
            if driven?.track.train == followedTrain, let live = cutawaySession?.manualDriveLiveSpeedKMH {
                frame.heads[head].speed = Float(live) / 3.6
            }
        }
    }

    /// The marker posts beside the track and the driven train's stopping point.
    @inline(never)
    private func addTrackMarks(to frame: inout Map3DTrains.Frame, in scene: Map3DScene,
                               streamedPlatforms: Map3DTrainDoors.StreamedPlatforms, markerPosts: Bool, driven: Driven?) {
        // Decision 1976: for no train where they are not drawn, which gives
        // none at once and lets go of those put up.
        let postsAhead = markerPosts ? followedTrain.flatMap { id in frame.heads.first { $0.train == id } } : nil
        frame.flowPosts = opticalFlow.posts(ahead: postsAhead, in: scene, streamed: streamedPlatforms)
        // Decision 710: and the mark at its stopping point.
        if let driven { driven.track.addStopMark(to: &frame, at: driven.stop, in: scene) }
    }

    /// The real timetables' trains.
    @inline(never)
    private func addRealTrains(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                               reach: Map3DModelReach, sight: Map3DTrains.Sight?, now: Double) {
        // Decision 339: and the real timetables' trains, on their own track.
        if let real = scene.realTrains, let clock = realClock {
            realModels = models
            real.add(to: &frame, second: clock.second(at: now, glides: realGlides), day: clock.today, dayBefore: clock.dayBefore,
                     models: models, eye: eye, reach: reach, sight: sight)
        }
    }

    /// Tells of a train that sweeps past the one followed.
    @inline(never)
    private func hearPassingTrains(in frame: Map3DTrains.Frame, isDriven: Bool, now: Double) {
        // Decision 1180: detect close opposite-direction passing trains at speed.
        let playerTargets = frame.heads.map { head in
            let knownSpeed: Float? = head.train == followedTrain && isDriven
                ? manualDriveSpeedMPS
                : (head.speed > 0 ? head.speed : nil)
            return TrainPassingTarget(
                id: "player:\(head.train.rawValue)",
                nose: head.nose,
                forward: head.forward,
                speed: knownSpeed
            )
        }
        let followedTarget = followedTrain.flatMap { id in
            playerTargets.first { $0.id == "player:\(id.rawValue)" }
        }
        if passingDetector.step(
            followed: followedTarget,
            others: playerTargets + frame.passingTargets,
            at: now,
            isActive: allowsTrainSimAudio
        ) {
            onPassingTrain?()
        }
    }

    /// The cable cars.
    @inline(never)
    private func addCableways(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                              target: Map3DPoint?, reach: Map3DModelReach, now: Double) {
        // Decision 575 續 (CABLEMAP): and the cable cars' halls, towers,
        // ropes and cabins, on the buses' clock.
        if let models, let laid = laidCableways(in: scene), let second = cableSecond(at: now) {
            // Decision 583: the followed cabin's way is ahead.
            let ahead = followedCabin.flatMap { laid.pose(of: $0, second: second)?.forward }
            frame.instances += laid.frame(second: second, eye: eye, target: target ?? eye, pack: models, reach: reach.farModel,
                                          following: followedCabin, ahead: ahead).instances
        }
    }

    /// The ferries.
    @inline(never)
    private func addFerries(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                            target: Map3DPoint?, reach: Map3DModelReach, now: Double) {
        // Decision 585 PR-3 (FERRY3): and the ferries' piers and boats, on
        // the same clock.
        if let models, let laid = laidFerries(in: scene), let second = cableSecond(at: now) {
            // Decision 585 PR-4: the followed boat's way is ahead.
            let ahead = followedFerry.flatMap { laid.pose(of: $0, second: second)?.forward }
            frame.instances += laid.frame(second: second, eye: eye, target: target ?? eye, pack: models, reach: reach.farModel,
                                          following: followedFerry, ahead: ahead).instances
        }
    }

    /// The railway museum's exhibits.
    @inline(never)
    private func addMuseum(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                           reach: Map3DModelReach) {
        // Decision 696: and the railway museum's exhibits on its display
        // tracks.
        if let world = busWorld, world.railwayMuseum != nil {
            if museumKey?.exhibits != world.railwayMuseum?.exhibits || museumKey?.x != scene.originX || museumKey?.y != scene.originY {
                museum = Map3DRailwayMuseum.Laid(world: world, scene: scene)
                museumKey = (world.railwayMuseum?.exhibits ?? [], scene.originX, scene.originY)
            }
            museum?.add(to: &frame, pack: models, eye: eye, reach: reach)
        }
    }

    /// The aircraft.
    @inline(never)
    private func addAircraft(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                             reach: Map3DModelReach, lit: Bool, now: Double) {
        // Decision 699: and the aircraft at the airports' stands, landing
        // and leaving, on the same clock; none flies with Reduce Motion.
        // Decision 702: the one the camera follows drawn whole, and the
        // moving ones' lamps, which flash by the player's clock (review
        // L19, P3-3: none worked out by day, when no glow is drawn).
        if let models, let second = cableSecond(at: now), let laid = laidAircraft(in: scene, second: second) {
            let still = UIAccessibility.isReduceMotionEnabled
            laid.aircraft.add(to: &frame, pack: models, second: second, traffic: laid.traffic, eye: eye, reach: reach.farModel,
                              still: still, following: followedAircraft, blink: still ? nil : now, lit: lit)
        }
    }

    /// Santa's sleigh.
    @inline(never)
    private func addSanta(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                          target: Map3DPoint?, lit: Bool) {
        // Decision 831: and Santa's sleigh on Christmas Eve, each pass over
        // where the camera looked as it began.
        santaDrawn = santa(in: scene, target: target ?? eye)
        if let models, let santaDrawn { SantaFlight.add(santaDrawn, to: &frame, pack: models, lit: lit) }
    }

    /// The real coaches and the coach stops.
    @inline(never)
    private func addCoaches(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                            reach: Map3DModelReach, now: Double) {
        // Decision 708: and the real coaches on the roads and the coach
        // stops, on the same clock.
        if let models, let world = busWorld, !world.coachStops.isEmpty, let second = cableSecond(at: now),
           let routes = Self.readCoachRoutes(), let laid = coaches.coaches(world: world, in: scene, routes: routes) {
            laid.add(to: &frame, pack: models, second: second, eye: eye, reach: reach.farModel)
        }
    }

    /// The winter lights, the reindeer and Ocean Park's cable car.
    @inline(never)
    private func addSceneDetails(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                                 reach: Map3DModelReach, now: Double) {
        // Decision 794: and the winter event's trees and lights, while it
        // shows its decorations (its dates and the settings' switch).
        if let models, !scene.winterLights.isEmpty {
            let switchedOn = UserDefaults.standard.object(forKey: WinterEvent.decorationsKey) as? Bool ?? true
            scene.winterLights.add(to: &frame, pack: models, eye: eye, reach: reach.farModel, at: Date(), switchedOn: switchedOn)
        }
        // Decision 840: and the Santa Claus village's reindeer, all year;
        // walking by the player's clock, still with Reduce Motion (1954).
        if let models {
            scene.reindeerHerd.add(to: &frame, pack: models, eye: eye, reach: reach.farModel,
                                   second: UIAccessibility.isReduceMotionEnabled ? nil : now)
        }
        // Decision 1109: and Ocean Park's cable car, its cabins on the wall
        // clock, still with Reduce Motion.
        if let models {
            scene.oceanParkCableway.add(to: &frame, pack: models, eye: eye, second: UIAccessibility.isReduceMotionEnabled ? 0 : now,
                                        reach: reach.farModel)
        }
    }

    /// The turning rides and the freight yards' cranes.
    @inline(never)
    private func addMicroAnimations(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                                    reach: Map3DModelReach, lit: Bool, microAnim: Map3DMicroAnim.Budget, now: Double) {
        // Decision 1110 & Phase 4b: landmarks' turning rides and trackside
        // rigid-body micro-animations sharing the frame's Map3DMicroAnim budget.
        var microBudget = microAnim
        if let models, !scene.turningRides.isEmpty {
            let usage = scene.turningRides.add(to: &frame, pack: models, eye: eye, second: now, budget: microBudget, reach: reach.farModel)
            microBudget = microBudget.remaining(after: usage)
        }
        if let models, !scene.freightYards.isEmpty {
            Map3DTracksideMicroAnim.addFreightCranes(
                scene.freightYards,
                to: &frame,
                pack: models,
                eye: eye,
                second: now,
                lit: lit,
                budget: microBudget,
                reach: reach.farModel
            )
        }
    }

    /// The station master's yellow tit.
    @inline(never)
    private func addYellowTit(to frame: inout Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, eye: Map3DPoint,
                              target: Map3DPoint?, lit: Bool, now: Double) {
        // Decision 889: and now and then by day the station master's yellow
        // tit, landing on the platform the camera looks at.
        if let models, let tit = yellowTit(in: scene, eye: eye, target: target ?? eye, daytime: !lit, at: now) {
            Map3DYellowTit.add(tit, to: &frame, pack: models)
        }
    }

    /// Decision 2375: the lit destination signs of `frame`'s cars near the
    /// eye, the player's and the real timetables'. A set's cars are measured
    /// the first time one is near, off the main actor and one set at a time;
    /// its signs show once that is done.
    func trainBoards(of frame: Map3DTrains.Frame, in scene: Map3DScene, models: Map3DModelPack?, railways: RealRailways?) -> [Map3DTrainBoard] {
        guard let models else { return [] }
        let clock = realClock
        let near = boards.boards(of: frame, pack: models, sources: Map3DTrainBoardKeeper.Sources(
            world: cutawaySession?.map3DWorld, railways: railways, real: clock == nil ? nil : scene.realTrains,
            day: clock?.today ?? RealServiceDay(weekday: 1), dayBefore: clock?.dayBefore ?? RealServiceDay(weekday: 0)
        ))
        if measuring == nil, let set = boards.nextToMeasure() {
            measuring = set
            measuringTask.replace(with: Task.detached(priority: .utility) { [weak self] in
                guard !Task.isCancelled else { return }
                let signs = Map3DTrainBoardAnchors.anchors(ofSet: set)
                guard !Task.isCancelled else { return }
                await self?.measured(signs)
            })
        }
        return near
    }

    private func measured(_ signs: [String: [Map3DTrainBoardAnchor]]) {
        boards.take(signs)
        measuring = nil
        measuringTask.clear()
    }

    /// Decision 1615: the cutaway buildings within
    /// ``Map3DCutawayPlacement/drawRange`` of `eye` added to the frame's
    /// boxes: each body placed once, the roof as the cutaway's progress
    /// has it (left out once it has faded), the control centre's wall lit
    /// as the lines run.
    private func addCutaways(in scene: Map3DScene, to frame: inout Map3DTrains.Frame, eye: Map3DPoint) {
        let near = scene.cutawayFacilities.filter { $0.isNear(eye) }
        guard !near.isEmpty else { return }
        let progress = cutawayProgress?(CACurrentMediaTime()) ?? 0
        if let session = cutawaySession, let minute = cutawayMinute,
           cutawayReading?.minute != minute || cutawayReading?.revision != session.commandRevision,
           near.contains(where: { $0.facility == .operationsControlCenter }) {
            let world = session.map3DWorld
            cutawayBands = Map3DCutawayTelemetryBuilder.wallBands(for: world)
            cutawayReading = (minute, session.commandRevision)
        }
        if placedCutaways.count > 32 { placedCutaways.removeAll() }
        if cutawayAssemblies.count > 12 { cutawayAssemblies.removeAll() }
        for placement in near {
            let key = CutawayKey(facility: placement.facility, bands: placement.facility == .operationsControlCenter ? cutawayBands : [])
            let placed: PlacedCutaway
            if let kept = placedCutaways[placement], kept.key == key {
                placed = kept
            } else {
                let assembly = cutawayAssemblies[key] ?? Map3DCutawayMeshBuilder.assembly(for: key.facility, wallBands: key.bands)
                cutawayAssemblies[key] = assembly
                var body = Map3DMesh(), roof = Map3DMesh()
                placement.addBody(of: assembly, to: &body)
                placement.addRoof(of: assembly, progress: 0, to: &roof)
                placed = PlacedCutaway(key: key, assembly: assembly, body: body, closedRoof: roof)
                placedCutaways[placement] = placed
            }
            frame.boxes.append(placed.body)
            if progress <= 0 {
                frame.boxes.append(placed.closedRoof)
            } else {
                placement.addRoof(of: placed.assembly, progress: progress, to: &frame.boxes)
            }
        }
    }

    /// Decision 708: the real coach routes, `nil` until they are read
    /// (once, off the main actor) and when the file cannot be read.
    private static func readCoachRoutes() -> RealCoaches? {
        if let coachRoutes { return coachRoutes }
        guard !coachRoutesAsked else { return nil }
        coachRoutesAsked = true
        Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            let name = RealCoaches.file as NSString
            guard let url = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension),
                  let data = try? Data(contentsOf: url), !Task.isCancelled,
                  let read = try? RealCoaches(data: data), !Task.isCancelled else { return }
            await MainActor.run {
                guard !Task.isCancelled else { return }
                coachRoutes = read
            }
        }
        return nil
    }

    /// Decision 699: the airfields laid in `scene`, laid again when the
    /// scene or the world's airports change, and the flights of the day
    /// of game second `second`; `nil` off a real-world map.
    private func laidAircraft(in scene: Map3DScene, second: Double) -> (aircraft: Map3DAircraft.Laid, traffic: Map3DAircraft.Traffic?)? {
        guard let world = busWorld, world.geoAnchor != nil, let airfields = Self.airfields else { return nil }
        guard let laid = aircraft.aircraft(world: world, in: scene, airfields: airfields) else { return nil }
        if aircraftSerial != aircraft.laidSerial {
            aircraftSerial = aircraft.laidSerial
            airTraffic = nil
            airTrafficAsked = nil
            airTrafficTask.cancel()
        }
        let day = Int64((second / Double(GameTime.secondsPerDay)).rounded(.down))
        // Decision 771: counted again when the company's air routes change.
        let routes = Map3DAircraft.Traffic.routesAsked(by: world)
        if airTrafficAsked?.day != day || airTrafficAsked?.routes != routes, !world.airports.isEmpty {
            let serial = aircraftSerial
            airTrafficAsked = (day, serial, routes)
            airTrafficTask.replace(with: Task.detached(priority: .userInitiated) { [weak self] in
                guard !Task.isCancelled else { return }
                let traffic = Map3DAircraft.Traffic(world: world)
                guard !Task.isCancelled else { return }
                await self?.counted(traffic, day: day, serial: serial)
            })
        }
        return (laid, airTraffic)
    }

    /// The flights counted off the main actor, kept unless the day or the
    /// airfields changed meanwhile.
    private func counted(_ traffic: Map3DAircraft.Traffic, day: Int64, serial: Int) {
        guard let asked = airTrafficAsked, asked.day == day, asked.serial == serial else { return }
        airTraffic = traffic
        airTrafficTask.clear()
    }

    /// Decision 831: whether the winter event's decorations are switched
    /// on in the settings (Santa flies only with them).
    /// Decision 1166: kept until a setting changes (``SettingsCache``);
    /// asked every frame.
    private static var festive: Bool {
        SettingsCache.shared.bool(forKey: WinterEvent.decorationsKey, default: true)
    }

    private func platformSamplePoints(in scene: Map3DScene) -> [Map3DPoint] {
        let spots = scene.streetLife.spots
        let first = spots.first?.path.points.first
        let last = spots.last?.path.points.last
        if cachedPlatformCount == spots.count, cachedFirstPlatformPoint == first, cachedLastPlatformPoint == last {
            return cachedPlatformPoints
        }
        var points: [Map3DPoint] = []
        for spot in spots where spot.kind == .platform {
            let path = spot.path.points
            points.append(contentsOf: path)
            for (a, b) in zip(path, path.dropFirst()) {
                points.append((a + b) * 0.5)
            }
        }
        cachedPlatformCount = spots.count
        cachedFirstPlatformPoint = first
        cachedLastPlatformPoint = last
        cachedPlatformPoints = points
        return points
    }

    /// Decision 889: the yellow tit now, on the platform nearest `target`;
    /// none at night, underground or with Reduce Motion on.
    private func yellowTit(in scene: Map3DScene, eye: Map3DPoint, target: Map3DPoint, daytime: Bool, at now: TimeInterval) -> Map3DYellowTit.Drawn? {
        guard daytime, Map3DYellowTit.isVisiting(at: now) else { return nil }
        let platforms = scene.streetLife.spots.compactMap { $0.kind == .platform ? $0.path : nil }
        let world = busWorld
        return Map3DYellowTit.drawn(at: now, platforms: platforms, target: target, eye: eye, daytime: daytime,
                                    still: UIAccessibility.isReduceMotionEnabled) { point in
            guard let world else { return false }
            return point.y < scene.drawnGround.height(x: point.x, z: point.z, world: world) - 2
        }
    }

    /// Decision 831: Santa's sleigh now, on a real-world map on Christmas
    /// Eve, and now and then on the event's other days, flying home; a
    /// pass that begins now flies over `target`.
    ///
    /// Decision 1954: or the one the player flies, in place of the passes.
    private func santa(in scene: Map3DScene, target: Map3DPoint) -> Map3DAircraft.Drawn? {
        guard let world = busWorld else { return nil }
        let date = Date()
        if santaDrone.isFlying {
            santaEvent.look(at: date, festive: Self.festive)
            if santaEvent.isOffered {
                santaPassed = santaEvent.pass
                // Decision 2016: it waits while the game is paused, by the
                // speed just chosen though a tick still holds it.
                let speed = (cutawaySession?.shownClock ?? world.clock).speed
                return santaDrone.step(to: date.timeIntervalSinceReferenceDate, at: speed, in: scene, world: world,
                                       still: UIAccessibility.isReduceMotionEnabled)
            }
            // The event is over, or its decorations were switched off.
            santaDrone.end()
            let tell = aircraftChanged
            Task { @MainActor in tell?(nil, SantaSleighDrone.flight) }
        }
        guard world.geoAnchor != nil else { return nil }
        let drawn = santaSky.sleigh(at: date, origin: (scene.originX, scene.originY), switchedOn: Self.festive,
                                    still: UIAccessibility.isReduceMotionEnabled) { home in
            SantaFlight.track(world: world, scene: scene, over: target, home: home)
        }
        return drawn?.flight == santaPassed ? nil : drawn
    }

    /// Decision 2013: the New Year's fireworks now, as the shader reads
    /// them, seen from `camera` in a light as dark as `night`.
    func fireworks(in scene: Map3DScene, camera: Map3DCamera, night: Float, light: Bool) -> [Float] {
        guard let world = busWorld else { return [] }
        let height = { (x: Float, z: Float) in scene.drawnGround.height(x: x, z: z, world: world) }
        if let show = openingFireworks(from: camera, ground: height) {
            return show.stars(at: Date(), night: night, light: light, eye: camera.eye).flatMap(\.floats)
        }
        guard night > 0 else { return [] }
        return Map3DNewYearFireworks.stars(
            at: Self.fireworksDate, gameSecond: world.clock.now.seconds, switchedOn: Self.festive, still: UIAccessibility.isReduceMotionEnabled,
            night: night, light: light, eye: camera.eye,
            places: { Map3DNewYearFireworks.places(in: world, origin: (scene.originX, scene.originY)) },
            ground: height
        ).flatMap(\.floats)
    }

    /// Decision 2173: the opening's fireworks now, begun over what `camera`
    /// looks at as they are asked for (``GameSession/celebrateOpening()``);
    /// asked for again while some are up, the next go up after them. With
    /// Reduce Motion on or the decorations off, none.
    private func openingFireworks(from camera: Map3DCamera, ground: (Float, Float) -> Float) -> Map3DOpeningShow? {
        let now = Date()
        if let show = openingShow, show.isOver(at: now) { openingShow = nil }
        guard Self.festive, !UIAccessibility.isReduceMotionEnabled else {
            openingShow = nil
            _ = cutawaySession?.takeOpeningShow()
            return nil
        }
        if openingShow == nil, cutawaySession?.takeOpeningShow(at: now) == true {
            openingShow = Map3DOpeningShow(at: now, camera: camera, ground: ground)
        }
        return openingShow
    }

    /// Now; for a screenshot (`-screenshot-new-year`, Debug builds only)
    /// 20:00 on New Year's Eve, on from when the app opened.
    private static var fireworksDate: Date {
        #if DEBUG
        if let newYear = screenshotNewYear { return newYear.eve.addingTimeInterval(Date().timeIntervalSince(newYear.opened)) }
        #endif
        return Date()
    }

    #if DEBUG
    private static let screenshotNewYear: (eve: Date, opened: Date)? = ProcessInfo.processInfo.arguments.contains("-screenshot-new-year")
        ? WinterEvent.calendar().date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20)).map { ($0, Date()) } : nil
    #endif

    /// Decision 1954: the player takes the sleigh of `flight` over where it
    /// is in the air; false when it is not drawn now.
    func takeSantaReins(of flight: Map3DAircraft.FlightID, in scene: Map3DScene) -> Bool {
        guard let world = busWorld, !santaDrone.isFlying, flight.santa != nil, let drawn = santaDrawn, drawn.flight == flight else { return false }
        let metre = Double(WorldCoordinate.unitsPerMetre)
        santaDrone.fly(SantaSleighDrone(
            takingOver: Double(drawn.ground.x) + scene.originX / metre, z: Double(drawn.ground.z) + scene.originY / metre,
            y: Double(drawn.ground.y + drawn.height),
            ground: Double(scene.drawnGround.height(x: drawn.ground.x, z: drawn.ground.z, world: world)),
            heading: Double(atan2f(drawn.forward.x, -drawn.forward.z)), pitch: Double(drawn.pitch)
        ))
        return true
    }

    /// Decision 1954: calls the sleigh up over the place `camera` looks at,
    /// facing the way it does.
    func launchSantaDrone(from camera: Map3DCamera, in scene: Map3DScene) -> Bool {
        guard let world = busWorld, !santaDrone.isFlying else { return false }
        let metre = Double(WorldCoordinate.unitsPerMetre), target = camera.target
        santaDrone.fly(SantaSleighDrone(
            x: Double(target.x) + scene.originX / metre, z: Double(target.z) + scene.originY / metre,
            ground: Double(scene.drawnGround.height(x: target.x, z: target.z, world: world)), heading: Double(camera.heading)
        ))
        return true
    }

    /// Decision 702 (FOLLOW-AIR): the aircraft of flight `id` now, while
    /// the camera can follow it.
    private func aircraftFollowed(_ id: Map3DAircraft.FlightID, in scene: Map3DScene) -> Map3DAircraft.Followed? {
        // Decision 831: or Santa's sleigh.
        if id.santa != nil {
            return santaSky.followed(id, at: Date(), switchedOn: Self.festive, still: UIAccessibility.isReduceMotionEnabled)
        }
        guard let second = cableSecond(at: Date().timeIntervalSinceReferenceDate), let laid = laidAircraft(in: scene, second: second) else { return nil }
        return laid.aircraft.followed(id, second: second, traffic: laid.traffic, still: UIAccessibility.isReduceMotionEnabled)
    }

    /// Decision 702: where the aircraft of flight `id` is now, as the
    /// follow camera reads it; `nil` once it can no longer be followed
    /// (the camera stays where it is). ``aircraftChanged`` is told what
    /// it is doing when that changes, after this frame.
    func aircraftPose(_ id: Map3DAircraft.FlightID, in scene: Map3DScene) -> Map3DFollow.Pose? {
        // Decision 1954: the sleigh the player flies places its own camera.
        if id == SantaSleighDrone.flight { return santaDrone.pose }
        let found = aircraftFollowed(id, in: scene)
        // Decision 713: while the airfields are laid again (the scene was
        // built anew round another place), it is not gone: the camera
        // waits where it is.
        if found == nil, id.santa == nil, aircraft.isLaying { return nil }
        if aircraftTold?.flight != id || aircraftTold?.state != found?.state {
            aircraftTold = (id, found?.state)
            let state = found?.state, tell = aircraftChanged
            Task { @MainActor in tell?(state, id) }
        }
        return found.map { Map3DAircraft.pose(of: $0.drawn) }
    }

    /// Decision 702: the aircraft landing, leaving or taxiing drawn under
    /// the finger at (`x`, `y`), if any.
    func aircraft(atX x: Float, y: Float, camera: Map3DCamera, in scene: Map3DScene, tight: Bool = false) -> Map3DAircraft.Followed? {
        // Decision 831: Santa's sleigh first: there is one, in the sky.
        if !santaDrone.isFlying,
           let santa = santaSky.followable(atX: x, y: y, camera: camera, at: Date(), switchedOn: Self.festive,
                                           still: UIAccessibility.isReduceMotionEnabled, within: Map3DBuses.tapReach),
           santa.flight != santaPassed {
            return santa
        }
        guard let second = cableSecond(at: Date().timeIntervalSinceReferenceDate), let laid = laidAircraft(in: scene, second: second) else { return nil }
        return laid.aircraft.followable(atX: x, y: y, camera: camera, second: second, traffic: laid.traffic,
                                        still: UIAccessibility.isReduceMotionEnabled, within: Map3DBuses.tapReach, tight: tight)
    }

    /// Decision 702: the aircraft that can be followed nearest `point`,
    /// for the Debug app's `-screenshot-3d-follow-aircraft`.
    func aircraft(nearest point: Map3DPoint, in scene: Map3DScene, route: Bool = false) -> Map3DAircraft.Followed? {
        guard let second = cableSecond(at: Date().timeIntervalSinceReferenceDate), let laid = laidAircraft(in: scene, second: second) else { return nil }
        return laid.aircraft.followable(nearest: point, second: second, traffic: laid.traffic, route: route)
    }

    /// AIRPORT-TV-SPOTTER: all followable aircraft currently landing, taking off
    /// or taxiing in `scene`, sorted deterministically for TV Spotter rotation.
    func followableAircraft(in scene: Map3DScene) -> [Map3DAircraft.Followed] {
        guard let second = cableSecond(at: Date().timeIntervalSinceReferenceDate),
              let laid = laidAircraft(in: scene, second: second) else { return [] }
        return laid.aircraft.followableAircraft(second: second, traffic: laid.traffic,
                                                still: UIAccessibility.isReduceMotionEnabled)
    }

    /// Decision 606 (IDLEREAL): where real train `id` is now, as the
    /// follow camera reads it, at the clock the real trains are drawn at;
    /// `nil` while they are hidden or it is not drawn.
    func realTrainPose(_ id: RealTrainID, in scene: Map3DScene) -> Map3DFollow.Pose? {
        guard let real = scene.realTrains, let clock = realClock else { return nil }
        return real.pose(of: id, second: clock.second(at: Date().timeIntervalSinceReferenceDate, glides: realGlides),
                         day: clock.today, dayBefore: clock.dayBefore, models: realModels, pace: clock.pace(glides: realGlides))
    }

    /// Decision 585 PR-4 (FERRYFOLLOW): where boat `id` is now, as the
    /// follow camera reads it.
    func ferryPose(_ id: FerryBoatID, in scene: Map3DScene) -> Map3DFollow.Pose? {
        guard let laid = laidFerries(in: scene), let second = cableSecond(at: Date().timeIntervalSinceReferenceDate) else { return nil }
        return laid.pose(of: id, second: second)
    }

    /// Decision 585 PR-4: the pier the followed boat comes to next, built
    /// round before it is there; none when no boat is followed.
    func ferryStopsAhead(in scene: Map3DScene?) -> [Map3DPoint] {
        guard let followedFerry, let scene, let laid = laidFerries(in: scene),
              let second = cableSecond(at: Date().timeIntervalSinceReferenceDate),
              let pier = laid.pierAhead(of: followedFerry, second: second) else { return [] }
        return [pier]
    }

    /// Decision 585 PR-4: the boat drawn under the finger at (`x`, `y`), if any.
    func ferryBoat(atX x: Float, y: Float, camera: Map3DCamera, in scene: Map3DScene) -> FerryBoatID? {
        guard let laid = laidFerries(in: scene), let second = cableSecond(at: Date().timeIntervalSinceReferenceDate) else { return nil }
        return laid.boat(atX: x, y: y, camera: camera, second: second, within: Map3DBuses.tapReach)
    }

    /// Decision 585 PR-3: the ferries laid in `scene`, laid again when
    /// they or the scene change; `nil` with none.
    private func laidFerries(in scene: Map3DScene) -> Map3DFerries? {
        guard let world = busWorld, !world.ferryRoutes.isEmpty else { return nil }
        if !areFerriesLaid(for: world, in: scene) { layFerries(of: world, in: scene) }
        return ferries
    }

    @inline(never)
    private func areFerriesLaid(for world: GameWorld, in scene: Map3DScene) -> Bool {
        guard ferries?.routes == world.ferryRoutes, let ferriesScene, ferriesScene.x == scene.originX, ferriesScene.y == scene.originY else { return false }
        return true
    }

    @inline(never)
    private func layFerries(of world: GameWorld, in scene: Map3DScene) {
        ferries = Map3DFerries(world: world, scene: scene)
        ferriesScene = (scene.originX, scene.originY)
    }

    /// Decision 575 續: the cable cars laid in `scene`, laid again when
    /// they or the scene change; `nil` with none.
    private func laidCableways(in scene: Map3DScene) -> Map3DCableways? {
        guard let world = busWorld, !world.cableways.isEmpty else { return nil }
        if !areCablewaysLaid(for: world, in: scene) { layCableways(of: world, in: scene) }
        return cableways
    }

    @inline(never)
    private func areCablewaysLaid(for world: GameWorld, in scene: Map3DScene) -> Bool {
        guard cableways?.cableways == world.cableways, let cablewaysScene, cablewaysScene.x == scene.originX, cablewaysScene.y == scene.originY else { return false }
        return true
    }

    @inline(never)
    private func layCableways(of world: GameWorld, in scene: Map3DScene) {
        cableways = Map3DCableways(world: world, scene: scene)
        cablewaysScene = (scene.originX, scene.originY)
    }

    /// The game second the cable cars are drawn at (the buses' clock).
    private func cableSecond(at now: Double) -> Double? {
        guard let clock = busClock else { return nil }
        return Double(clock.day * GameTime.secondsPerDay) + clock.second(at: now, glides: busGlides)
    }

    /// Decision 583 (CABLEFOLLOW): where cabin `id` is now, as the follow
    /// camera reads it.
    func cabinPose(_ id: CabinID, in scene: Map3DScene) -> Map3DFollow.Pose? {
        guard let laid = laidCableways(in: scene), let second = cableSecond(at: Date().timeIntervalSinceReferenceDate) else { return nil }
        return laid.pose(of: id, second: second)
    }

    /// Decision 583: the hall the followed cabin comes to next, built round
    /// before it is there; none when no cabin is followed.
    func cabinStopsAhead(in scene: Map3DScene?) -> [Map3DPoint] {
        guard let followedCabin, let scene, let laid = laidCableways(in: scene),
              let second = cableSecond(at: Date().timeIntervalSinceReferenceDate),
              let hall = laid.stopAhead(of: followedCabin, second: second) else { return [] }
        return [hall]
    }

    /// Decision 583: the cabin drawn under the finger at (`x`, `y`), if any.
    func cabin(atX x: Float, y: Float, camera: Map3DCamera, in scene: Map3DScene) -> CabinID? {
        guard let laid = laidCableways(in: scene), let second = cableSecond(at: Date().timeIntervalSinceReferenceDate) else { return nil }
        return laid.cabin(atX: x, y: y, camera: camera, second: second, within: Map3DBuses.tapReach)
    }
}
