import GameCore
import Map3DTrackLayout

/// The trains on the native 3D map (ARCHITECTURE decision 229), worked out
/// for each frame: each car a box along the track where the 2D map draws it
/// (``TrainMotion`` gliding between ticks, decision 182; ``TrainCars`` laying
/// the cars 20 m long, decision 205), at the track's height there.
///
/// A car is 2.9 m wide and 3.65 m tall, Taiwan Railway's EMU3000 and the
/// commuter formations in `Railway/` rail-3d (`integration/formations.js`;
/// the mesh bounds in `assets/blender-map-v1/`), standing on the rail. The
/// body is white with a band in the line's colour, the way most TRA and
/// metro stock runs.
public enum Map3DTrains {
    public static let carWidth: Float = 2.9
    public static let carHeight: Float = 3.65
    /// The gap between cars, in metres.
    public static let carGap: Float = 0.6
    static let body = Map3DColor.rgb(0xF3F4F2)
    static let roof = Map3DColor.rgb(0xC9CDD1)
    static let freight = Map3DColor.rgb(0x5E6B78)
    static let band = Map3DColor.rgb(0x2F6DB5)

    /// The heights of the trains' bodies at a tick, to put the 2D cars at:
    /// ``RailwaySnapshot/Train/body`` in world units.
    public struct Heights: Sendable {
        private(set) var bodies: [TrainID: [WorldCoordinate]]
        /// Each train's type code (``TrainTypeSpec/code``), `""` for none
        /// (decision 230: which model it is drawn with).
        let types: [TrainID: String]
        /// Decision 1834: the set (``Map3DTrainSet/key``) each train on a
        /// line given another appearance is drawn as, in place of its own.
        private(set) var worn: [TrainID: String] = [:]
        /// Decision 1355: horizontal plan chainage from `bodies[id].first`
        /// (tip of front reach) to the train's head at the tick, in world units.
        private var headOffsets: [TrainID: Double]

        public init(_ snapshot: RailwaySnapshot) {
            var bodies: [TrainID: [WorldCoordinate]] = [:]
            for train in snapshot.trains { bodies[train.id] = [train.head.position] + train.body }
            self.bodies = bodies
            types = [:]
            headOffsets = [:]
        }

        public init() {
            bodies = [:]
            types = [:]
            headOffsets = [:]
        }

        /// The bodies and types of `world`'s trains now, without the rest of
        /// a snapshot (each tick's, on the main actor).
        public init(world: GameWorld) {
            self.init(world: world) { _ in nil }
        }

        /// Decision 2611: ``init(world:)`` of `world`, these being `before`'s: a train that is as
        /// it was, on the same track, keeps its body, and only the others' are worked out.
        func updated(from before: GameWorld, to world: GameWorld) -> Heights {
            guard before.network == world.network else { return Heights(world: world) }
            // Both in ascending ID order.
            var next = before.trains.startIndex
            return Heights(world: world) { train in
                while next < before.trains.endIndex, before.trains[next].id < train.id { next += 1 }
                guard next < before.trains.endIndex, before.trains[next] == train,
                      let body = bodies[train.id], let offset = headOffsets[train.id] else { return nil }
                return (body, offset)
            }
        }

        /// The bodies of `world`'s trains, each as `kept` has it or else worked out.
        private init(world: GameWorld, kept: (Train) -> (body: [WorldCoordinate], headOffset: Double)?) {
            var bodies: [TrainID: [WorldCoordinate]] = [:]
            var types: [TrainID: String] = [:]
            var headOffsets: [TrainID: Double] = [:]
            // Decision 536 (decision 466 the Sanying Line's before it): the
            // trains of a real line bought, its own stock.
            let bought = RealLineStock.setKeys(in: world)
            for train in world.trains where train.position != nil {
                // Decision 538: and the track past its two ends, where the
                // halves of its end cars are laid, at that track's height.
                if let kept = kept(train) {
                    bodies[train.id] = kept.body
                    headOffsets[train.id] = kept.headOffset
                } else {
                    let front = TrainTrackReach.front(of: train, in: world)
                    let back = TrainTrackReach.back(of: train, in: world)
                    bodies[train.id] = front.dropFirst().reversed() + (back.isEmpty ? world.bodyPath(of: train.id) : back)
                    headOffsets[train.id] = Self.planLength(of: front)
                }
                // Decision 318: or the set its performance has a model for.
                types[train.id] = bought[train.id] ?? Map3DTrainSet.key(type: train.type, performance: train.performance)
            }
            self.bodies = bodies
            self.types = types
            self.headOffsets = headOffsets
        }

        /// Decision 686: these with train `id`'s heights read from `body`.
        func replacing(body: [WorldCoordinate], of id: TrainID) -> Heights {
            var heights = self
            heights.bodies[id] = body
            heights.headOffsets.removeValue(forKey: id)
            return heights
        }

        func type(of id: TrainID) -> String {
            types[id] ?? ""
        }

        /// Decision 1834: these with the trains in `worn` drawn as those
        /// sets, in place of any worn before; the rest as their own.
        public func wearing(_ worn: [TrainID: String]) -> Heights {
            var heights = self
            heights.worn = worn
            return heights
        }

        /// Decision 1864: the height of the front end of train `id`'s
        /// body, in world units; 0 when it has none.
        func front(of id: TrainID) -> Double {
            bodies[id]?.first.map { Double($0.z) } ?? 0
        }

        /// The height of train `id`'s body nearest world point (`x`, `y`),
        /// linearly interpolated along its segments, in world units; 0 when it
        /// has none.
        func height(of id: TrainID, x: Double, y: Double) -> Double {
            guard let body = bodies[id], let first = body.first else { return 0 }
            guard body.count > 1 else { return Double(first.z) }
            var bestDistance = Double.infinity
            var bestHeight = Double(first.z)
            for index in 1..<body.count {
                let a = body[index - 1], b = body[index]
                let ax = Double(a.x), ay = Double(a.y)
                let dx = Double(b.x) - ax, dy = Double(b.y) - ay
                let squared = dx * dx + dy * dy
                let t = squared > 0 ? min(max(((x - ax) * dx + (y - ay) * dy) / squared, 0), 1) : 0
                let px = ax + dx * t - x, py = ay + dy * t - y
                let distance = px * px + py * py
                if distance < bestDistance {
                    bestDistance = distance
                    bestHeight = Double(a.z) + (Double(b.z) - Double(a.z)) * t
                }
            }
            return bestHeight
        }

        /// Decision 1355: height of train `id`'s body restricted to the
        /// chainage window `[chainageFromHead - window, chainageFromHead + window]`
        /// (world units back from the train's head at the tick; negative ahead
        /// of the head). Prevents vertical deck jumps where tracks cross at the
        /// same plan `(x, y)` on different elevations.
        func height(of id: TrainID, x: Double, y: Double, chainageFromHead: Double, window: Double) -> Double {
            guard let body = bodies[id], let first = body.first else { return 0 }
            guard body.count > 1 else { return Double(first.z) }
            let target = (headOffsets[id] ?? 0) + chainageFromHead
            let clampedWindow = max(window, 0)
            let low = target - clampedWindow
            let high = target + clampedWindow
            var chainage = 0.0
            var bestDistance = Double.infinity
            var bestHeight: Double?
            var clampedHeight: Double?
            for index in 1..<body.count {
                let a = body[index - 1], b = body[index]
                let ax = Double(a.x), ay = Double(a.y)
                let dx = Double(b.x) - ax, dy = Double(b.y) - ay
                let squared = dx * dx + dy * dy
                let step = squared.squareRoot()
                let s0 = chainage
                let s1 = chainage + step
                chainage = s1
                if target >= s0 && target <= s1 && clampedHeight == nil {
                    let share = step > 0 ? (target - s0) / step : 0
                    clampedHeight = Double(a.z) + (Double(b.z) - Double(a.z)) * share
                }
                guard s1 >= low && s0 <= high else { continue }
                let t = squared > 0 ? min(max(((x - ax) * dx + (y - ay) * dy) / squared, 0), 1) : 0
                let px = ax + dx * t - x, py = ay + dy * t - y
                let distance = px * px + py * py
                if distance < bestDistance {
                    bestDistance = distance
                    bestHeight = Double(a.z) + (Double(b.z) - Double(a.z)) * t
                }
            }
            if let bestHeight { return bestHeight }
            if let clampedHeight { return clampedHeight }
            return target <= 0 ? Double(first.z) : Double(body[body.count - 1].z)
        }

        private static func planLength(of points: [WorldCoordinate]) -> Double {
            guard points.count > 1 else { return 0 }
            var total = 0.0
            for index in 1..<points.count {
                let dx = Double(points[index].x - points[index - 1].x)
                let dy = Double(points[index].y - points[index - 1].y)
                total += (dx * dx + dy * dy).squareRoot()
            }
            return total
        }
    }

    /// A frame's trains: the cars drawn with a model (one instance each,
    /// decision 230) and the rest as boxes.
    public struct Frame: Sendable {
        public var boxes = Map3DMesh()
        public var instances: [Map3DInstance] = []
        public internal(set) var hasOpenDoors = false
        /// Decision 232: each car's soft shadow on the bed under it.
        public var shadows = Map3DMesh()
        /// Decision 314: over each train's front, where its label goes.
        public var heads: [Head] = []
        /// Decision 342: each car's middle on its rails, for the buildings
        /// seen through in front of it (``Map3DSeeThrough``).
        public var cars: [Map3DPoint] = []
        /// Decision 342 (續 2): the train each of ``cars`` belongs to, in
        /// the same order (empty where the cars are no train's, a
        /// showcase's).
        public var carTrains: [TrainID] = []
        /// Decision 449: each train's first car and last car among
        /// ``instances``, the ends whose lamps are lit at night.
        public var ends: [Map3DTrainLights.End] = []
        /// Decision 672: the cars in tunnels, under no more than
        /// ``Map3DXRay/deepest`` of ground, when asked for (`buried`):
        /// the see-through view draws them over the ground.
        public var buried: [Map3DXRay.Car] = []
        /// Decision 702: the lamps of what is not a train (the aircraft's,
        /// ``Map3DAircraft/lamps(of:blink:)``), in the scene: glows drawn
        /// with the trains' (``Map3DGlow/trainSpots(of:pack:)``).
        public var lamps: [Map3DGlow.Spot] = []
        /// Decision 1180: real-line train noses in this frame, paired with
        /// ``heads`` to detect opposite-direction passing wind cues.
        public var passingTargets: [TrainPassingTarget] = []
        /// Decision 1189: placed steam locomotives in this frame, used for
        /// Phase 4b CT273 8-part rod micro-animation and chimney exhaust.
        public var steamLocomotives: [Map3DSteamRods.Locomotive] = []
        /// Decision 1189: cross-platform steam exhaust puffs drawn this frame.
        public var steamPuffs: [Map3DSteamExhaust.Puff] = []
        /// Decision 1971: the marker posts ahead of the train followed
        /// (``Map3DOpticalFlow``), drawn from its cab.
        public var flowPosts: [Map3DSpeedSense.FlowPost] = []
        /// Decision 2375: the cars near enough to the eye for their lit
        /// destination signs to show, and whose they are
        /// (``Map3DTrainBoardKeeper``).
        public internal(set) var boardCars: [Map3DTrainBoardCar] = []

        public init() {}

        /// Decision 2375: the instance just added is a car of `train`,
        /// `distance` metres from the eye.
        mutating func addBoardCar(of train: Map3DTrainBoardCar.Train, distance: Float) {
            guard distance < Map3DTrainBoardCar.reach else { return }
            boardCars.append(Map3DTrainBoardCar(train: train, instance: instances.count - 1))
        }

        /// Decision 342 (續 2): the cars the city in front of is seen
        /// through while the camera follows `subject`: all of them when
        /// it follows nothing, only the followed train's when it follows
        /// a train, and none when it follows something else (a bus, a
        /// cabin, a boat, an aircraft), so a train of another line behind
        /// a roof cuts no hole in it.
        public func carsSeenThrough(following subject: Map3DFollow.Subject?) -> [Map3DPoint] {
            guard let subject else { return cars }
            guard case .train(let train) = subject, carTrains.count == cars.count else { return [] }
            return zip(cars, carTrains).compactMap { $1 == train ? $0 : nil }
        }

        /// Train car `index` of `count`, drawn as the instance just added,
        /// turned round or not: its headlamps' end when it is the first
        /// car, its tail lamps' when the last.
        mutating func addEnds(ofCar index: Int, count: Int, turned: Bool) {
            let instance = instances.count - 1
            if index == 0 { ends.append(Map3DTrainLights.End(instance: instance, atFront: !turned, isTail: false)) }
            if index == count - 1 { ends.append(Map3DTrainLights.End(instance: instance, atFront: turned, isTail: true)) }
        }
    }

    /// Decision 314: a train and the point just over its front car's roof.
    /// Decision 333: and the way its front car faces, level, one metre
    /// long, for the camera that follows it (``Map3DFollow``).
    public struct Head: Equatable, Sendable {
        /// Decision 1355: one car's 3D rail segment and tunnel state, shared
        /// between rendering, picking and tunnel occlusion for quad-pose trains.
        public struct Segment: Equatable, Sendable {
            public let front: Map3DPoint
            public let back: Map3DPoint
            public let inTunnel: Bool

            public init(front: Map3DPoint, back: Map3DPoint, inTunnel: Bool = false) {
                self.front = front
                self.back = back
                self.inTunnel = inTunnel
            }
        }

        public let train: TrainID
        public let point: Map3DPoint
        public let forward: Map3DPoint
        /// Decision 337: the front of the train on the rail, where the
        /// cab view looks out from.
        public let nose: Map3DPoint
        /// Decision 359: the drawn ground at ``nose``, which the camera
        /// following the train stays over (in a tunnel, or a cutting the
        /// ground covers); `nil` off the player's track.
        public let ground: Float?
        /// Decision 359 (續): whether ``nose`` is in a tunnel, where the
        /// cab view stays in it.
        public let inTunnel: Bool
        /// Decision 403 (續): the middle of its cars on the rail, and how
        /// long they run front to back in metres, for the view from beside
        /// it (the reference's watch view looks at the cars' average).
        public var middle: Map3DPoint?
        public var length: Float = 0
        /// Decision 941: how fast it is drawn moving, metres a second (0
        /// standing), for the level crossings' booms.
        public var speed: Float = 0
        /// Decision 1186 (`TRAIN-SIM-3D-CAB`): interior cab variant matched to
        /// the train's drawn model key.
        public var cabVariant: Map3DCabVariant
        /// Decision 1210: signed local track curvature (rad/m, positive curving
        /// clockwise / right) estimated across the leading cars for smooth
        /// follow-camera curve lean.
        public var curvature: Float?
        /// Decision 1966: the fastest it runs, metres a second, set for the
        /// train the camera follows (``Map3DFollow/Pose/maxSpeed``).
        public var maxSpeed: Float?
        /// Decision 1355: per-car 3D rail segments from ``QuadVehiclePose``
        /// when the train runs through the quad-pose pipeline; empty for all
        /// existing non-quad trains (D0 zero-diff).
        public var carSegments: [Segment] = []
        /// Decision 2258: the cars of the train the camera follows, front to
        /// back, for a seat in one of them (``Map3DFollow/windowSeat``);
        /// empty for every other train. ``carSegments`` stays a quad-track
        /// train's.
        public var rideCars: [Map3DFollow.Pose.Car] = []
        /// Decision 2258: the seats of that train, set by who reads the
        /// world.
        public var seats: Map3DWindowSeatConsist?

        public init(train: TrainID, point: Map3DPoint, forward: Map3DPoint = Map3DPoint(0, 0, -1), nose: Map3DPoint? = nil,
                    ground: Float? = nil, inTunnel: Bool = false, cabVariant: Map3DCabVariant = .standard) {
            self.train = train
            self.point = point
            self.forward = forward
            self.nose = nose ?? point - Map3DPoint(0, Map3DTrains.carHeight + Map3DTrains.headClearance, 0)
            self.ground = ground
            self.inTunnel = inTunnel
            self.cabVariant = cabVariant
        }

        /// The rail under ``point``, where the follow camera looks.
        public var rail: Map3DPoint { point - Map3DPoint(0, Map3DTrains.carHeight + Map3DTrains.headClearance, 0) }

        /// What the follow camera reads of it (``Map3DFollow/Pose``).
        public var pose: Map3DFollow.Pose {
            Map3DFollow.Pose(forward: forward, nose: nose, rail: rail, middle: middle, length: length, ground: ground, inTunnel: inTunnel, speed: speed, cabVariant: cabVariant, curvature: curvature,
                             maxSpeed: maxSpeed, cars: rideCars, seats: seats)
        }
    }

    /// Decision 380: how much track behind a train's head says the way it
    /// faces (``TrainMotion/Run/steadyHead(at:over:)``): five cars' length.
    static let steadySpan = 5 * TrainCars.drawnCarLength

    /// How far over the roof a train's label stands, in metres.
    static let headClearance: Float = 1

    /// How far from the eye a car is drawn with its model, in metres;
    /// farther, it is a box (the art direction's near and far levels).
    public static let modelReach: Float = 900

    /// Decision 1864: what a camera can show of the trains, to leave out a
    /// whole train it cannot: the ball round the eye as far as the camera
    /// draws (``Map3DCamera/depthRange``), and past the ball what the
    /// picture's corners still show. The far plane is flat, so a corner's
    /// ray meets it farther from the eye than the middle's does.
    public struct Sight: Sendable {
        let eye: Map3DPoint
        let look: Map3DPoint
        /// How far off the far plane is, in metres.
        let farthest: Float
        /// The least cosine between the way the camera looks and a corner
        /// of its picture: 72.5°, past the widest the app draws (the view
        /// from beside a fast train, its lens opened to 76° top to bottom,
        /// on a screen 2.3 times as wide as tall and moved aside for a
        /// panel: 67°).
        static let corner: Float = 0.3
        /// How far past a train's length something of it may be drawn,
        /// in metres: cars drawn longer than their train, its label, its
        /// headlamps' light on the track ahead.
        static let spare: Float = 100

        /// The camera at `eye` looking at `target`; `nil` when they do not
        /// say which way it looks.
        public init?(eye: Map3DPoint, target: Map3DPoint) {
            let way = target - eye
            guard way.length.isFinite, let look = way.normalized else { return nil }
            var camera = Map3DCamera()
            camera.distance = way.length
            self.eye = eye
            self.look = look
            farthest = camera.depthRange.far
        }

        /// Whether any of a train `length` metres long with its front (or
        /// any other place of it) at `point` may be in the picture.
        func mayShow(_ point: Map3DPoint, length: Float) -> Bool {
            let way = point - eye, reach = length + Self.spare
            let distance = way.length
            guard distance > farthest + reach else { return true }
            let depth = way.dot(look)
            return depth <= farthest + reach && depth + 2 * reach >= distance * Self.corner
        }
    }

    /// Every car of every train in `motion` at `progress` (0 where they were
    /// at the last tick, 1 where they are), in `scene`'s space, as boxes.
    public static func mesh(
        _ motion: TrainMotion, progress: Double, heights: Heights, in scene: Map3DScene, palette: LinePalette = .standard
    ) -> Map3DMesh {
        frame(motion, progress: progress, heights: heights, in: scene, models: nil, eye: nil, palette: palette).boxes
    }

    /// Every car of every train in `motion` at `progress`, in `scene`'s
    /// space: within ``modelReach`` of `eye` (``Map3DTrainSet/reach(of:)``), a car of a type `models` has
    /// is an instance of its model (the head car's model at both ends, the
    /// last one turned round; the middle cars' between); the rest boxes.
    /// Decision 539: a freight train the R200 and its wagons
    /// (``Map3DTrainSet/freightKey``). Decision 417: the far models and the boxes
    /// from `reach` of their distances. Decision 1325: a car stopped at a
    /// station opens its doors toward the platforms the scene laid there,
    /// or those `streamedPlatforms` laid in the chunks streamed in beyond it.
    /// Decision 1864: with `sight`, a train the camera cannot show is left
    /// out whole, but never `ringed`, `headlamp` or one of `keeping`, which
    /// the camera may move to once it has read where they are.
    /// Decision 2452: `lineColours` has the colour each line is drawn in
    /// where the palette gives it another than its own
    /// (``LinePalette/mapColours(for:)``), as the 2D map draws it.
    public static func frame(
        _ motion: TrainMotion, progress: Double, heights: Heights, in scene: Map3DScene,
        models: Map3DModelPack?, eye: Map3DPoint?, palette: LinePalette = .standard, lineColours: [LineID: Int] = [:], ringed: TrainID? = nil,
        reach: Map3DModelReach = .standard, buried: Bool = false, headlamp: TrainID? = nil, headlampOff: Bool = false, christmas: Set<LineID> = [], opening: Set<LineID> = [],
        paints: [LineID: [String: String]] = [:],
        second: Double = 0, lit: Bool = false, microAnim: Map3DMicroAnim.Budget? = nil,
        steamTravel: [Int: Double] = [:], streamedPlatforms: Map3DTrainDoors.StreamedPlatforms = .init(),
        sight: Sight? = nil, keeping: Set<TrainID> = []
    ) -> Frame {
        var frame = Frame()
        let runs = sight.map { sight in
            motion.runs.filter { run in
                if run.train == ringed || run.train == headlamp || keeping.contains(run.train) { return true }
                guard let head = run.head(at: progress)?.point else { return false }
                return sight.mayShow(scene.point(worldX: head.x, worldY: head.y, height: heights.front(of: run.train)),
                                     length: Float(run.length / Double(WorldCoordinate.unitsPerMetre)))
            }
        } ?? motion.runs
        // Decision 1864: room for every car as a box (its body and its
        // band) and for its shadow, so the meshes do not grow car by car.
        let carCount = runs.reduce(0) { $0 + TrainCars.count(length: $1.length, carPitch: $1.carPitch) }
        frame.boxes = Map3DMesh(roomForVertices: carCount * 40, indices: carCount * 60)
        frame.shadows = Map3DMesh(roomForVertices: carCount * 8, indices: carCount * 30)
        for run in runs {
            guard run.head(at: progress) != nil else { continue }
            // Decision 227: as many cars as stand its own car length apart.
            let count = TrainCars.count(length: run.length, carPitch: run.carPitch)
            // Decision 380: facing the way the track runs behind the head,
            // held steady, so the cars and the cab's view do not shake from
            // one sampled point of the track to the next.
            let steady = run.steadyHead(at: progress, over: Self.steadySpan)
            // Decision 806: a line in the Christmas livery, its boxes'
            // roofs under snow, its models dressed.
            let liveried = if case .line(let id, _) = run.look { christmas.contains(id) } else { false }
            // Decision 2173: or in the opening livery.
            let opened = if case .line(let id, _) = run.look { opening.contains(id) && !liveried } else { false }
            // Decision 983: the paints its line's player chose, by family.
            let chosen: [String: String]? = if case .line(let id, _) = run.look { paints[id] } else { nil }
            let (side, stripe) = colours(of: run.look, palette: palette, lineColours: lineColours)
            let quadEvaluated: (type: String, hasModels: Bool, layout: [Map3DModelPack.LaidCar]?, pose: QuadVehiclePose.FormationPose)?
            let trainType: String
            let hasModels: Bool
            let layout: [Map3DModelPack.LaidCar]?
            let cars: [[TrainMotion.Point]]
            if run.usesQuadPose, let evaluated = Self.quadFormationPose(of: run, progress: progress, heights: heights, models: models) {
                quadEvaluated = evaluated
                trainType = evaluated.type
                hasModels = evaluated.hasModels
                layout = evaluated.layout
                cars = evaluated.pose.cars.map {
                    [
                        TrainMotion.Point(x: $0.front.x, y: $0.front.y, z: $0.front.z),
                        TrainMotion.Point(x: $0.back.x, y: $0.back.y, z: $0.back.z),
                    ]
                }
            } else {
                quadEvaluated = nil
                (trainType, hasModels, layout, cars) = Self.cars(of: run, progress: progress, heights: heights, models: models)
            }
            // Decision 334: the rails under the train, front to back, for
            // its ring.
            var line: [Map3DPoint] = []
            // Decision 403 (續): the cars' middles, for the head's middle.
            var bases: [Map3DPoint] = []
            // Decision 1355: per-car 3D segments for quad-pose picking/occlusion parity.
            var quadSegments: [Head.Segment] = []
            // Decision 2258: the followed train's cars, for a seat in one.
            var rideCars: [Map3DFollow.Pose.Car] = []
            let runSpeed: Float = motion.duration > 0 ? Float(run.lag / Double(WorldCoordinate.unitsPerMetre) / motion.duration) : 0
            let headIndex = frame.heads.count
            defer {
                if run.train == ringed { frame.boxes.addRing(round: line) }
                // Decision 672: the train followed lights the track ahead
                // of it in a tunnel.
                if run.train == headlamp, !headlampOff, frame.heads.count > headIndex, frame.heads[headIndex].inTunnel {
                    let head = frame.heads[headIndex]
                    let ahead = run.track(at: progress).ahead.map { scene.point(worldX: $0.x, worldY: $0.y, height: 0) }
                    let path = Map3DHeadlamp.path(nose: head.nose, forward: head.forward, ahead: ahead, cover: scene.trackCover)
                    // Decision 674: and the bore's walls beside it.
                    frame.boxes.addHeadlamp(along: path, walls: Map3DHeadlamp.walls(along: path, cover: scene.trackCover))
                }
                if frame.heads.count > headIndex, !bases.isEmpty {
                    frame.heads[headIndex].middle = bases.reduce(Map3DPoint.zero, +) * (1 / Float(bases.count))
                    frame.heads[headIndex].length = zip(line, line.dropFirst()).reduce(0) { $0 + ($1.0 - $1.1).length }
                    frame.heads[headIndex].speed = Float(run.lag / Double(WorldCoordinate.unitsPerMetre) / motion.duration)
                    if !quadSegments.isEmpty {
                        frame.heads[headIndex].carSegments = quadSegments
                    }
                    frame.heads[headIndex].rideCars = rideCars
                    if line.count >= 3 {
                        let v0 = Map3DPoint(line[0].x - line[1].x, 0, line[0].z - line[1].z)
                        let v1 = Map3DPoint(line[1].x - line[2].x, 0, line[1].z - line[2].z)
                        let span = (v0.length + v1.length) * 0.5
                        if span > 1, let f0 = v0.normalized, let f1 = v1.normalized {
                            let dTheta = Map3DCamera.turnFromNorth(Map3DFollow.heading(of: f0) - Map3DFollow.heading(of: f1))
                            frame.heads[headIndex].curvature = dTheta / span
                        }
                    }
                }
            }
            for (index, car) in cars.enumerated() {
                guard let front = car.first, let back = car.last else { continue }
                // On the rails, which stand ``Map3DScene/railLift`` over the
                // track's height (decision 231), or flush on ``Map3DRoadBed``
                // for street-running embedded trams (decision 1196).
                let lift = Map3DPoint(0, Map3DScene.railLift, 0)
                var a = scene.point(worldX: front.x, worldY: front.y, height: front.z ?? heights.height(of: run.train, x: front.x, y: front.y)) + lift
                var b = scene.point(worldX: back.x, worldY: back.y, height: back.z ?? heights.height(of: run.train, x: back.x, y: back.y)) + lift
                var onFlushTram = false
                if let flushA = scene.trackCover.embeddedRailY(at: a) { a.y = flushA; onFlushTram = true }
                if let flushB = scene.trackCover.embeddedRailY(at: b) { b.y = flushB; onFlushTram = true }
                let length = (a - b).length
                guard length > 1 else { continue }
                let base = (a + b) * 0.5
                bases.append(base)
                if index == 0 {
                    let cover = scene.trackCover.ground(at: a)
                    // Decision 380: the cab's eye at the steady head's nose,
                    // facing the way it does.
                    var forward = Map3DPoint(a.x - b.x, 0, a.z - b.z).normalized ?? Map3DPoint(0, 0, -1), nose = a
                    if quadEvaluated == nil, let steady {
                        forward = Map3DPoint(Float(steady.heading.x), 0, Float(steady.heading.y))
                        // Decision 565: as far ahead of the head as its cars
                        // are laid. TURNBACK: a train turned round at a
                        // terminus has its nose further ahead
                        // (``TrainCars/turnShift(room:needed:lead:body:)``),
                        // so the first car's own front.
                        if run.turnRoom(at: progress) == nil {
                            let lead = TrainCars.noseLead(pitch: run.carPitch)
                            let front = TrainMotion.Point(x: steady.point.x + steady.heading.x * lead, y: steady.point.y + steady.heading.y * lead)
                            nose = scene.point(worldX: front.x, worldY: front.y, height: 0) + Map3DPoint(0, a.y, 0)
                        }
                    }
                    let cabVariant = Map3DCabModels.variant(forModelKey: modelKey(of: run, heights: heights, locked: models?.locked ?? []))
                    frame.heads.append(Head(train: run.train, point: a + (b - a) * (min(4, length / 2) / length)
                                                + Map3DPoint(0, carHeight + headClearance, 0),
                                            forward: forward, nose: nose, ground: cover?.height, inTunnel: cover?.inTunnel ?? false,
                                            cabVariant: cabVariant))
                }
                if line.isEmpty { line.append(a) }
                line.append(b)
                // Decision 359 (續): drawn in its tunnel's bore, but no car
                // to see through buildings for: the ground hides it.
                // Decision 672: and, seeing underground, drawn through the
                // ground where it is not too deep; decision 674: in its
                // line's colour, a white or silver body being lost on the
                // light ground.
                let under = scene.trackCover.ground(at: base)
                let inTunnelAtMid = under?.inTunnel ?? false
                if quadEvaluated != nil {
                    quadSegments.append(Head.Segment(front: a, back: b, inTunnel: inTunnelAtMid))
                }
                // Decision 2349: how the track under its middle leans, by
                // what laid the rails there. The points above stay on the
                // track's level middle, which the cameras follow.
                let lean = onFlushTram ? nil : scene.trackCover.cant.pose(at: base, along: a - b)
                if run.train == headlamp { rideCars.append(.init(front: a, back: b, ground: under?.height, inTunnel: inTunnelAtMid, lean: lean)) }
                if let under, under.inTunnel {
                    if buried, under.height - base.y <= Map3DXRay.deepest {
                        frame.buried.append(Map3DXRay.Car(back: b, front: a, colour: stripe ?? side))
                    }
                } else {
                    frame.cars.append(base)
                    frame.carTrains.append(run.train)
                }
                // Decision 232 / 1196: a soft shadow on the bed (or road asphalt) under the car.
                let bed = Map3DPoint(0, onFlushTram ? -0.008 : 0.05 - Map3DScene.Builder.bedDrop, 0)
                let shadowStart = frame.shadows.vertices.count
                frame.shadows.addShadow(
                    inner: Map3DMesh.footprint(centre: base + bed, forward: a - b, length: length, width: carWidth),
                    outer: Map3DMesh.footprint(centre: base + bed, forward: a - b, length: length + 1, width: carWidth + 1), darkness: 0.38)
                if let lean { frame.shadows.leanShadow(from: shadowStart, about: base, facing: a - b, lean) }
                // Decision 1159: a pushed train's cars last car first
                // (``cars(of:progress:heights:models:)`` laid them so),
                // each turned the other way: the locomotive at the back,
                // its cab still toward the coaches' far end.
                let unit = run.pushed ? cars.count - 1 - index : index
                if let models, hasModels, let eye,
                   let near = layout?[index].model ?? models.modelIndex(forType: trainType, carIndex: unit, count: cars.count),
                   // Decision 408: past its set's reach, its far set's car.
                   // Decision 417: farther on a stronger device, nearer under load.
                   let model = models.model(near, forType: trainType, count: count, at: (base - eye).length, reach: reach) {
                    // The last car is the head car's model turned round, or
                    // the set's own tail.
                    // Decision 449: a set at its own lengths too (the
                    // push-pull set's back power car, its cab to the back).
                    let turned = models.isTurned(forType: trainType, carIndex: unit, count: cars.count) != run.pushed
                    var car = instance(of: models.models[model], index: model, from: turned ? a : b, to: turned ? b : a,
                                       stripe: stripe ?? band, lean: lean.map { turned ? $0.reversed : $0 })
                    if liveried || opened, models.christmas[model] != nil { car.livery = liveried ? .christmas : .opening }
                    // The opening livery is a paint of its own.
                    if car.livery != .opening, let chosen, let family = models.paintFamily(of: model) { car.paint = family.slot(of: chosen[family.id]) }
                    if let stop = run.doorStop, let microAnim, car.livery == .own, car.paint == 0 {
                        let amount = stop.openAmount(elapsed: second - motion.time, moving: run.lag > 0 && progress < 1,
                                                     distance: (base - eye).length, budget: microAnim)
                        if amount > 0.001, models.doorRigs[model] != nil,
                           let guides = streamedPlatforms.guides(of: stop.station, besides: scene.platformGuides[stop.station]) {
                            car.doorSides = Map3DTrainDoors.sides(at: base, transform: car.transform, guides: guides)
                            if !car.doorSides.isEmpty {
                                car.doorOpening = amount
                                frame.hasOpenDoors = true
                            }
                        }
                    }
                    // Decision 1096: per-car sequential tunnel lighting ramp.
                    car.tunnelImmersion = Map3DTrainTunnelLighting.carImmersion(
                        front: a,
                        back: b,
                        inTunnelAtMid: inTunnelAtMid,
                        cover: scene.trackCover
                    )
                    frame.instances.append(car)
                    frame.addEnds(ofCar: index, count: cars.count, turned: turned)
                    frame.addBoardCar(of: .player(run.train), distance: (base - eye).length)
                    if let steam = Map3DSteamRods.locomotiveKind(forModelName: models.models[model].name) {
                        let velocityHeading = Map3DPoint(a.x - b.x, 0, a.z - b.z).normalized ?? Map3DPoint(0, 0, -1)
                        frame.steamLocomotives.append(Map3DSteamRods.Locomotive(
                            id: run.train.rawValue,
                            kind: steam.kind,
                            transform: car.transform,
                            centre: base,
                            forward: velocityHeading,
                            speed: runSpeed,
                            inTunnel: inTunnelAtMid,
                            isFar: steam.isFar
                        ))
                    }
                    continue
                }
                let boxStart = frame.boxes.vertices.count
                defer { if let lean { frame.boxes.lean(from: boxStart, about: base, facing: a - b, lean) } }
                frame.boxes.addBox(base: base + Map3DPoint(0, 0.3, 0), forward: a - b, length: length, width: carWidth,
                                   height: carHeight - 0.3, top: liveried ? Map3DChristmasLivery.snow : roof, side: opened ? Map3DOpeningLivery.navy : side)
                if let stripe = opened ? Map3DOpeningLivery.gold : stripe {
                    // The band under the windows, a hand's breadth proud of the
                    // body so it never flickers into it.
                    frame.boxes.addBox(base: base + Map3DPoint(0, 1.0, 0), forward: a - b, length: length + 0.04,
                                       width: carWidth + 0.04, height: 0.45, top: stripe, side: stripe)
                }
            }
        }
        // Decision 941 & Phase 4b: the level crossings' booms and alternating
        // red warning lamps, governed by Map3DMicroAnim when provided.
        if let models, let eye {
            if let microAnim {
                Map3DCrossingBooms.add(to: &frame, crossings: scene.levelCrossings, pack: models, eye: eye,
                                       second: second, lit: lit, budget: microAnim)
                if !frame.steamLocomotives.isEmpty {
                    let rodUsage = Map3DSteamRods.add(
                        frame.steamLocomotives,
                        to: &frame,
                        eye: eye,
                        second: second,
                        travelMetres: steamTravel,
                        budget: microAnim,
                        reach: reach.farModel
                    )
                    Map3DSteamExhaust.add(
                        frame.steamLocomotives,
                        to: &frame,
                        eye: eye,
                        second: second,
                        travelMetres: steamTravel,
                        budget: microAnim.remaining(after: rodUsage),
                        reach: reach.farModel
                    )
                }
            } else {
                frame.instances += Map3DCrossingBooms.instances(scene.levelCrossings, heads: frame.heads, pack: models, eye: eye)
            }
        }
        return frame
    }

    /// Resolves the model set key for `run` so car layouts and 3D cab variants agree.
    /// Decision 1834: an appearance the player chose is that very set, not
    /// shared out among its fleets by the train's number
    /// (``Map3DTrainSet/variant(of:number:locked:)``).
    static func modelKey(of run: TrainMotion.Run, heights: Heights, locked: Set<String>) -> String {
        if run.look == .freight { return run.freightLoad.setKey }
        return heights.worn[run.train]
            ?? Map3DTrainSet.variant(of: heights.type(of: run.train), number: run.train.rawValue, locked: locked)
    }

    /// The cars `models` lays for `run`, `count` cars of `trainType`, last
    /// car first when it is pushed (decision 1159). Decision 1834: a chosen
    /// appearance no longer than the train it is drawn on.
    private static func layout(
        of run: TrainMotion.Run, type trainType: String, count: Int, heights: Heights, models: Map3DModelPack
    ) -> [Map3DModelPack.LaidCar]? {
        let laid: [Map3DModelPack.LaidCar]?
        if heights.worn[run.train] != nil {
            let metres = Double(count) * TrainCars.carLength(pitch: run.carPitch) / Double(WorldCoordinate.unitsPerMetre)
            laid = models.wornLayout(forType: trainType, count: count, trainLength: Float(metres))
        } else {
            laid = models.layout(forType: trainType, count: count)
        }
        return laid.map { run.pushed ? backToFront($0) : $0 }
    }

    /// The cars of `run` at `progress` as ``frame(_:progress:heights:in:models:eye:palette:ringed:reach:)``
    /// lays them, each its polyline in world units from its front to its
    /// back: the type its models are looked up by, whether `models` has
    /// them, the set's own lengths (decision 399) when it does.
    static func cars(
        of run: TrainMotion.Run, progress: Double, heights: Heights, models: Map3DModelPack?
    ) -> (type: String, hasModels: Bool, layout: [Map3DModelPack.LaidCar]?, cars: [[TrainMotion.Point]]) {
        guard let head = run.head(at: progress) else { return ("", false, nil, []) }
        let body = run.body(at: progress)
        let count = TrainCars.count(length: run.length, carPitch: run.carPitch)
        let steady = run.steadyHead(at: progress, over: Self.steadySpan)
        // Decision 408: half the high-speed trains the N700S-G (decision
        // 979: the owner's old N700S; decision 338, second later: none
        // while the train pack is locked).
        // Decision 539: a freight train, whatever its type, the R200 and
        // its container wagons. Decision 837: its wagons as it is loaded,
        // bare when it runs empty.
        let trainType = modelKey(of: run, heights: heights, locked: models?.locked ?? [])
        let hasModels = models?.models(forType: trainType) != nil
        // Decision 399: or each car at its model's own length.
        // Decision 1159: last car first, its locomotive behind.
        let layout = hasModels ? models.flatMap { Self.layout(of: run, type: trainType, count: count, heights: heights, models: $0) } : nil
        // CAR-GAP: no gap but the models' own where they reach their
        // couplers.
        let touching = hasModels && models?.touches(forType: trainType, count: count) == true
        let gap = touching ? 0 : Double(carGap) * Double(WorldCoordinate.unitsPerMetre)
        let heading = steady?.heading ?? head.heading
        let units = Double(WorldCoordinate.unitsPerMetre)
        // Decision 538: past the body's ends along the track.
        let track = run.track(at: progress)
        // Decision 565: no longer than its cars' real lengths make it.
        let real = TrainCars.realLength(count: count, pitch: run.carPitch), lead = TrainCars.noseLead(pitch: run.carPitch)
        // TURNBACK: turned round at a terminus, what does not fit behind
        // its tail ahead of its head.
        let room = run.turnRoom(at: progress)
        let cars = layout.map {
            TrainCars.cars(body: body, heading: heading, lengths: $0.map { Double($0.length) * units }, gaps: $0.map { Double($0.gap) * units },
                           real: real, lead: lead, track: track, turnRoom: room)
        } ?? TrainCars.cars(body: body, heading: heading, count: count, gap: gap, length: TrainCars.carLength(pitch: run.carPitch), lead: lead,
                            track: track, turnRoom: room)
        return (trainType, hasModels, layout, cars)
    }

    /// Decision 1355 (`QUAD-TRACK-PHASE2B-D5-VEHICLE-POSE`): evaluates a
    /// quad-track train's formation through the shared ``QuadVehiclePose``
    /// evaluator directly along its traversed track edges, locking height
    /// lookups to the car's own chainage window and applying strictly 0
    /// additional lateral offset.
    static func quadFormationPose(
        of run: TrainMotion.Run,
        progress: Double,
        heights: Heights,
        models: Map3DModelPack?
    ) -> (type: String, hasModels: Bool, layout: [Map3DModelPack.LaidCar]?, pose: QuadVehiclePose.FormationPose)? {
        guard let head = run.head(at: progress) else { return nil }
        let body = run.body(at: progress)
        let count = TrainCars.count(length: run.length, carPitch: run.carPitch)
        let trainType = modelKey(of: run, heights: heights, locked: models?.locked ?? [])
        let hasModels = models?.models(forType: trainType) != nil
        let layout = hasModels ? models.flatMap { Self.layout(of: run, type: trainType, count: count, heights: heights, models: $0) } : nil
        let touching = hasModels && models?.touches(forType: trainType, count: count) == true
        let units = Double(WorldCoordinate.unitsPerMetre)
        let gap = touching ? 0 : Double(carGap) * units
        let track = run.track(at: progress)
        let real = TrainCars.realLength(count: count, pitch: run.carPitch)
        let lead = TrainCars.noseLead(pitch: run.carPitch)
        let room = run.turnRoom(at: progress)

        let along = run.lag * (1 - min(max(progress, 0), 1))
        let heightWindow = 24.0 * units
        let bodyLength = TrainMotion.Trail(body).length
        let rearSource = TrainMotion.Trail(track.behind).length >= bodyLength ? track.behind : body

        func toPoints3D(_ points: [TrainMotion.Point], sign: Double) -> [QuadVehiclePose.Point3D] {
            var out: [QuadVehiclePose.Point3D] = []
            out.reserveCapacity(points.count)
            var distance = 0.0
            for index in points.indices {
                let p = points[index]
                if index > 0 {
                    distance += TrainMotion.Trail.distance(points[index - 1], p)
                }
                let z = p.z ?? heights.height(
                    of: run.train,
                    x: p.x,
                    y: p.y,
                    chainageFromHead: along + sign * distance,
                    window: heightWindow
                )
                out.append(QuadVehiclePose.Point3D(x: p.x, y: p.y, z: z))
            }
            return out
        }

        let ahead3D = toPoints3D(track.ahead, sign: -1)
        let behind3D = toPoints3D(rearSource, sign: 1)

        if let layout, !layout.isEmpty {
            let specs = layout.map {
                QuadVehiclePose.CarSpec(length: Double($0.length) * units, gap: Double($0.gap) * units)
            }
            var whole = 0.0
            for (index, spec) in specs.enumerated() {
                whole += spec.length + (index < specs.count - 1 ? spec.gap : 0)
            }
            let bound = max(bodyLength + lead + 1.5 * TrainCars.drawnCarLength, TrainCars.drawnCarLength * Double(specs.count))
            let scale: Double = if let real {
                whole > real ? real / whole : 1
            } else {
                whole > bound + TrainCars.drawnCarLength / 2 ? bound / whole : 1
            }
            let needed = whole * scale
            let shift = TrainCars.turnShift(room: room, needed: needed, lead: lead, body: bodyLength)
            guard let spine = QuadVehiclePose.Path.spine(
                ahead: ahead3D,
                behind: behind3D,
                heading: (head.heading.x, head.heading.y),
                lead: lead + shift,
                needed: needed
            ), let pose = QuadVehiclePose.evaluate(
                path: spine,
                cars: specs,
                realLengthCap: real,
                scaleToFitBound: real == nil ? bound : nil,
                isReversed: run.isReversedOnEdge
            ) else { return nil }
            return (trainType, hasModels, layout, pose)
        } else {
            let carLength = TrainCars.carLength(pitch: run.carPitch)
            let needed = carLength * Double(count)
            let shift = TrainCars.turnShift(room: room, needed: needed, lead: lead, body: bodyLength)
            guard let spine = QuadVehiclePose.Path.spine(
                ahead: ahead3D,
                behind: behind3D,
                heading: (head.heading.x, head.heading.y),
                lead: lead + shift,
                needed: needed
            ), let pose = QuadVehiclePose.evaluateUniform(
                path: spine,
                count: count,
                carLength: carLength,
                gap: gap,
                isReversed: run.isReversedOnEdge
            ) else { return nil }
            return (trainType, hasModels, nil, pose)
        }
    }

    /// Decision 1159: `layout` (``Map3DModelPack/layout(forType:count:)``)
    /// from its last car to its first, each car's gap still the one
    /// between it and the car now behind it.
    static func backToFront(_ layout: [Map3DModelPack.LaidCar]) -> [Map3DModelPack.LaidCar] {
        layout.indices.reversed().map { index in
            Map3DModelPack.LaidCar(model: layout[index].model, length: layout[index].length, gap: index > 0 ? layout[index - 1].gap : 0)
        }
    }

    /// Decision 334: the ring round a train asked about on a station's
    /// board: a band ``ringWidth`` wide, ``ringGap`` clear of the cars on
    /// both sides and at both ends, ``ringLift`` over the rails (over a
    /// platform's edge, so the platform does not hide it), in
    /// ``ringColour``, lit from within at night. Solid and flat, as the
    /// art style draws (no glow or gradient).
    public static let ringWidth: Float = 0.7
    public static let ringGap: Float = 0.6
    public static let ringLift: Float = 1.3
    /// The 2D map's ring round a picked train, `trainSelection` (decision
    /// 205, docs/UI_THEME.md): the warm yellow.
    public static let ringColour: UInt32 = 0xFFC86B

    /// Model `model` stood on the rail from `back` to `front` (scene
    /// points at the rail's height), stretched along to fit, its front at
    /// `front`. Decision 2349: stood as the track under it leans (`lean`,
    /// looking to `front`): turned about the inner rail's head.
    static func instance(of model: Map3DModelPack.Model, index: Int, from back: Map3DPoint, to front: Map3DPoint, stripe: UInt32,
                         lean: Map3DTrackCant.Pose? = nil) -> Map3DInstance {
        let along = front - back
        let forward = along.normalized ?? Map3DPoint(0, 0, -1)
        var left = Map3DPoint(forward.z, 0, -forward.x).normalized ?? Map3DPoint(-1, 0, 0)
        var up = forward.cross(left)
        var shift = Map3DPoint.zero
        if let lean {
            shift = Map3DPoint(0, Float(lean.centreLiftMetres), 0) - left * Float(lean.lateralOffset)
            let cosine = Float(lean.up.height), sine = -Float(lean.up.lateral)
            (left, up) = (left * cosine - up * sine, up * cosine + left * sine)
        }
        let stretch = model.length > 0 ? along.length / model.length : 1
        let middle = (model.minimum.x + model.maximum.x) / 2
        var origin = (front + back) * 0.5 - forward * (middle * stretch)
        if lean != nil { origin = origin + shift }
        let x = forward * stretch
        let transform: [Float] = [
            x.x, x.y, x.z, 0,
            left.x, left.y, left.z, 0,
            up.x, up.y, up.z, 0,
            origin.x, origin.y, origin.z, 1,
        ]
        func channel(_ shift: UInt32) -> Float { Float((stripe >> shift) & 0xFF) / 255 }
        // Decision 721: a train keeps its light after dark.
        var car = Map3DInstance(model: index, transform: transform, stripe: (channel(0), channel(8), channel(16)))
        car.lit = 1
        return car
    }

    /// A train's body colour and the band's, if any: its line's, the app's
    /// own for a line the player gave none (decision 2452).
    static func colours(of look: TrainLook, palette: LinePalette, lineColours: [LineID: Int] = [:]) -> (UInt32, UInt32?) {
        switch look {
        case .freight:
            return (freight, nil)
        case .plain:
            return (body, band)
        case .line(let id, let color):
            return (body, Map3DColor.rgb(UInt32(lineColours[id] ?? palette.color(for: LineBadge.ownColor(of: id, custom: color)))))
        }
    }
}

extension Map3DMesh {
    /// Decision 1864: an empty mesh with room for as many vertices and
    /// indices, for one made anew each frame.
    init(roomForVertices vertexCount: Int, indices indexCount: Int) {
        var vertices: [Map3DVertex] = [], indices: [UInt32] = []
        vertices.reserveCapacity(vertexCount)
        indices.reserveCapacity(indexCount)
        self.init(vertices: vertices, indices: indices)
    }
}
