import Foundation
import GameCore

// Decision 699: the aircraft on the 3D map of a real-world game. Decision
// 698's four types stand at the airfields' parking positions
// (``RealAirfields``) and land and take off on their runways, as many an
// hour as the game's airports count that day (``AirportDay/landings`` and
// ``AirportDay/takeOffs``, decision 695). They are a picture only: nothing
// of the game's rules reads them, no random number decides them (each is
// worked out from the airport, the day, the hour and its number in it),
// and with Reduce Motion none flies: the parked ones stay.
//
// Each flight stays on the ground as long as the owner's web game's do
// (`Ci/reference_snapshot/lib/flight_planner_panel`: 45 minutes between
// legs); how it flies its approach and its climb is this project's own,
// from the published figures of the types (a 3° glide path, some 70 m/s
// over the threshold).

public enum Map3DAircraft {
    public typealias Kind = Map3DAircraftStudies.Kind

    /// A type's model name. "single": a whole vehicle, for the pack's
    /// baked shade (``Map3DTrainOcclusion``).
    public static func name(_ kind: Kind, far: Bool = false) -> String {
        "aircraft-" + kind.rawValue + "-single" + (far ? "-far" : "")
    }

    /// Every model the 3D map draws (``Map3DModelPack/standard``): each
    /// type near, then far. Its livery colour (the tail, the engines, the
    /// wing tips) is left clear, so each aircraft is tinted its own
    /// (``liveries``).
    public static var drawn: [Map3DModelPack.Model] {
        var made: [Map3DModelPack.Model] = []
        for far in [false, true] {
            for kind in Kind.allCases {
                let study = Map3DAircraftStudies.model(kind, far: far, palette: 0)
                let paint = Map3DAircraftStudies.paints[0]
                let vertices = study.vertices.map { vertex -> Map3DVertex in
                    guard vertex.color == paint else { return vertex }
                    var clear = vertex
                    clear.color &= 0x00FF_FFFF
                    return clear
                }
                made.append(Map3DModelPack.Model(name: name(kind, far: far), vertices: vertices, minimum: study.minimum, maximum: study.maximum))
            }
        }
        // The ground vehicles by a parked aircraft, their lighter models.
        for vehicle in Vehicle.allCases {
            let study = Map3DAirportStudies.model(vehicle.study, far: true)
            made.append(Map3DModelPack.Model(name: name(vehicle), vertices: study.vertices, minimum: study.minimum, maximum: study.maximum))
        }
        return made
    }

    /// The ground vehicles drawn by a parked aircraft, close up.
    public enum Vehicle: String, CaseIterable, Sendable {
        case tug, baggageCart, boardingStairs, fuelTruck

        var study: Map3DAirportStudies.Kind {
            switch self {
            case .tug: .tug
            case .baggageCart: .baggageCart
            case .boardingStairs: .boardingStairs
            case .fuelTruck: .fuelTruck
            }
        }
    }

    public static func name(_ vehicle: Vehicle) -> String {
        "airfield-" + vehicle.rawValue + "-single"
    }

    /// Within this of the eye a parked aircraft has its vehicles, metres.
    public static let vehicleReach: Float = 650

    /// The liveries' colours: plain ones of no airline.
    public static let liveries: [UInt32] = [0x5F8BC0, 0x5E8F86, 0xC65A4E, 0x2F4470, 0xE28A3A, 0x8A6FA8, 0x3F9DB5].map(Map3DColor.rgb)

    /// Within this of the eye an aircraft is drawn whole, metres; within
    /// ``farReach``, its far model; and the most drawn whole. Decision 1954:
    /// the one the camera follows is drawn whole at any distance.
    public static let nearReach: Float = 900
    public static let farReach: Float = 3_600
    /// Within this of the eye an aircraft casts its shadow, metres.
    public static let shadowReach: Float = 1_200
    public static let mostNear = 10
    /// The most drawn as far models: an airport's 190 would be a quarter
    /// of a million triangles.
    public static let mostFar = 90

    /// A flight's figures by type: its speed over the threshold and at
    /// lift-off (m/s), and the least runway it uses (m).
    static func figures(_ kind: Kind) -> (approach: Double, liftOff: Double, runway: Float) {
        switch kind {
        case .commuter19: (48, 46, 0)
        // Decision 702: 1,200 m, not 1,000: Lanyu's 1,132 m (1,179 m as
        // OpenStreetMap draws it) takes nineteen-seaters only.
        case .regional70: (58, 56, 1_200)
        // Decision 1209: 100-seat regional twinjet and 777-300ER-class
        // long-haul wide-body jet join the civil family.
        case .regionalJet100: (64, 68, 1_500)
        case .narrowJet: (70, 75, 1_800)
        case .wideJet: (74, 82, 2_500)
        case .longHaulWide: (77, 86, 3_000)
        }
    }

    /// The glide path, 3°, and the climb, 9°.
    static let glide = tan(3.0 * Double.pi / 180)
    static let climb = tan(9.0 * Double.pi / 180)
    /// How far out a landing aircraft is first drawn, metres from the
    /// runway; a leaving one is drawn until its cruise's start
    /// (``cruiseHeight``, decision 1954).
    static let seenFrom = 7_000.0
    /// Braking after touchdown and gathering speed on the roll, m/s².
    static let braking = 1.9
    static let thrust = 2.3
    /// The speed it rolls off the runway at, m/s, and how long it is on
    /// the ground between landing and leaving (the reference's 45 minutes).
    static let taxiSpeed = 9.0
    public static let turnaround = 2_700.0
    /// Pushed back from its stand at this speed, m/s, and how long it
    /// stands after, turning the way it will go.
    static let pushSpeed = 2.0
    static let pushPause = 40.0
    /// Decision 1399: how far, metres, a taxiing aircraft waiting at a
    /// junction keeps its nose outside the wingtip of the aircraft it
    /// gives way to (``AirportTaxiConflictResolver``).
    static let wingtipClearance = 4.5

    /// The landings and take-offs of each of a world's airports in each
    /// hour of a day, worked out once a day (``Map3DAircraft/Laid/frame``
    /// reads it every frame).
    public struct Traffic: Sendable {
        public let day: Int64
        /// By airport (``GameWorld/airports``' order), hour 0 first.
        public let landings: [[Int]]
        public let takeOffs: [[Int]]
        /// Decision 771: the company's air routes, whose flights land and
        /// leave at their own minutes, out of those counts.
        public let routes: [Route]

        public init(world: GameWorld) {
            day = GameDate.floorDivide(world.clock.now.seconds, GameTime.secondsPerDay)
            let days = world.airportDays()
            landings = days.map { $0.landings.map(Int.init) }
            takeOffs = days.map { $0.takeOffs.map(Int.init) }
            routes = Self.routes(of: world, days: days)
        }

        public init(day: Int64, landings: [[Int]], takeOffs: [[Int]], routes: [Route] = []) {
            self.day = day
            self.landings = landings
            self.takeOffs = takeOffs
            self.routes = routes
        }
    }

    /// An aircraft to draw: where its middle is on the ground under it,
    /// how high it is over that, the level way it points, its nose's pitch
    /// up (radians), its type and its livery.
    public struct Drawn: Sendable {
        public let ground: Map3DPoint
        public let height: Float
        public let forward: Map3DPoint
        public let pitch: Float
        public let kind: Kind
        public let livery: Int
        /// Whether it is one landing or leaving, not a parked one.
        public let flying: Bool
        /// A parked one's stand: its number in its airfield (which picks
        /// the vehicles by it), and whether a jet bridge reaches it.
        public var stand: Int?
        public var bridged = false
        /// Decision 702: a flight's aircraft: which flight, and what it
        /// is doing; `nil` for one parked all day.
        public var flight: FlightID?
        public var phase: Phase?
        /// Decision 1210: normalized landing-gear deployment (`1` extended on
        /// the ground/approach, smoothly retracting to `0` during climb).
        public var gearDeployment: Float = 1
        /// Decision 1954: how far it leans into its turn (radians, its right
        /// side down positive); only Santa's sleigh flown by the player does.
        public var bank: Float = 0
    }

    /// Decision 1210: pure landing flare, nose-wheel derotation, take-off
    /// rotation, smooth climb transition and landing-gear retraction kinematics
    /// shared across platforms.
    public enum Kinematics {
        /// Horizontal distance before touchdown over which the landing flare
        /// transitions from the 3° glide slope to zero touchdown sink rate (m).
        public static let flareDistance: Double = 300
        /// Nose-up approach pitch on the 3° glide slope (radians, ~2.9°).
        public static let approachPitch: Double = 0.05
        /// Main-gear touchdown nose-up pitch at the end of flare (radians, ~5.7°).
        public static let touchdownPitch: Double = 0.10
        /// Duration over which the nose gear lowers smoothly onto the runway
        /// after main-gear touchdown (seconds).
        public static let derotationDuration: Double = 4.5
        /// Duration of the pre-lift-off nose-up rotation on the runway (seconds).
        public static let rotationDuration: Double = 3.5
        /// Nose-up pitch at lift-off (radians, ~10.3°).
        public static let liftOffPitch: Double = 0.18
        /// Initial climb pitch right after lift-off (radians, ~12.0°).
        public static let initialClimbPitch: Double = 0.21
        /// Steady climb pitch once gear retracts and airspeed builds (radians, ~9.7°).
        public static let steadyClimbPitch: Double = 0.17
        /// Seconds after lift-off to blend from ``liftOffPitch`` to ``initialClimbPitch``.
        public static let initialClimbPitchDuration: Double = 4.0
        /// Seconds after lift-off when landing-gear retraction begins and its duration.
        public static let gearRetractStart: Double = 5.0
        public static let gearRetractDuration: Double = 6.0
        /// Horizontal distance past lift-off over which vertical climb slope
        /// ramps smoothly from `0` to the 9° climb gradient (m).
        public static let liftOffBlendDistance: Double = 240
        /// Seconds after lift-off over which forward speed accelerates from
        /// `liftOff` to `liftOff + climbSpeedBoost` (m/s).
        public static let climbAccelDuration: Double = 6.0
        /// Forward speed gain during initial climb acceleration (m/s).
        public static let climbSpeedBoost: Double = 8.0

        /// Smooth `x + (1 - x) * x^5` flare progression in `[0, 1]`:
        /// `f(0) = 0, f'(0) = 1` (C¹ match to the 3° glide path) and
        /// `f(1) = 1, f'(1) = 0` (vertical velocity approaches 0 at touchdown).
        public static func flareProgress(_ x: Double) -> Double {
            guard x.isFinite else { return 0 }
            let u = min(max(x, 0), 1)
            let u2 = u * u
            let u5 = u2 * u2 * u
            return u + (1 - u) * u5
        }

        /// Altitude AGL (metres) at `distanceOut` metres before touchdown.
        public static func landingApproachHeight(distanceOut: Double) -> Double {
            guard distanceOut.isFinite, distanceOut > 0 else { return 0 }
            if distanceOut >= flareDistance {
                return distanceOut * Map3DAircraft.glide
            }
            let x = 1 - distanceOut / flareDistance
            return flareDistance * Map3DAircraft.glide * (1 - flareProgress(x))
        }

        /// Pitch (radians, nose-up positive) at `distanceOut` metres before touchdown.
        public static func landingApproachPitch(distanceOut: Double) -> Double {
            guard distanceOut.isFinite else { return approachPitch }
            if distanceOut >= flareDistance { return approachPitch }
            let u = min(max(1 - distanceOut / flareDistance, 0), 1)
            return approachPitch + (touchdownPitch - approachPitch) * smoothstep(u)
        }

        /// Pitch (radians) during post-touchdown nose-wheel derotation at
        /// `secondsAfterTouchdown >= 0`: starts smoothly at ``touchdownPitch``
        /// with zero slope and settles smoothly to `0` at ``derotationDuration``.
        public static func landingDerotationPitch(secondsAfterTouchdown: Double) -> Double {
            guard secondsAfterTouchdown.isFinite else { return 0 }
            guard secondsAfterTouchdown > 0 else { return touchdownPitch }
            if secondsAfterTouchdown >= derotationDuration { return 0 }
            return touchdownPitch * (1 - smoothstep(secondsAfterTouchdown / derotationDuration))
        }

        /// Pitch (radians) during take-off roll rotation (`rollTime` in `0...rollDuration`).
        public static func takeOffRotationPitch(rollTime: Double, rollDuration: Double) -> Double {
            guard rollTime.isFinite, rollDuration.isFinite, rollDuration > 0 else { return 0 }
            let start = max(0, rollDuration - rotationDuration)
            guard rollTime > start else { return 0 }
            let span = max(rollDuration - start, 1e-6)
            return liftOffPitch * smoothstep((rollTime - start) / span)
        }

        /// Horizontal distance past lift-off and altitude AGL (metres) at
        /// `secondsAfterLiftOff >= 0` for a given `liftOffSpeed` (m/s).
        /// Horizontal velocity is C¹ continuous at lift-off and vertical velocity
        /// ramps C¹ smoothly from `0` to the 9° climb gradient over ``liftOffBlendDistance``.
        public static func climbPosition(secondsAfterLiftOff dt: Double, liftOffSpeed: Double) -> (distance: Double, height: Double) {
            guard dt.isFinite, liftOffSpeed.isFinite, dt > 0, liftOffSpeed > 0 else { return (0, 0) }
            let up: Double
            if dt <= climbAccelDuration {
                up = liftOffSpeed * dt + 0.5 * (climbSpeedBoost / climbAccelDuration) * dt * dt
            } else {
                up = liftOffSpeed * dt + climbSpeedBoost * (dt - 0.5 * climbAccelDuration)
            }
            let height: Double
            if up <= liftOffBlendDistance {
                let w = up / liftOffBlendDistance
                height = Map3DAircraft.climb * liftOffBlendDistance * w * w * w * (1 - 0.5 * w)
            } else {
                height = Map3DAircraft.climb * (up - 0.5 * liftOffBlendDistance)
            }
            return (up, height)
        }

        /// Pitch (radians) during climb at `secondsAfterLiftOff >= 0`: matches
        /// ``liftOffPitch`` at `dt == 0`, rises smoothly to ``initialClimbPitch``,
        /// then settles gently to ``steadyClimbPitch`` as the landing gear retracts.
        public static func climbPitch(secondsAfterLiftOff dt: Double) -> Double {
            guard dt.isFinite, dt > 0 else { return liftOffPitch }
            if dt <= initialClimbPitchDuration {
                return liftOffPitch + (initialClimbPitch - liftOffPitch) * smoothstep(dt / initialClimbPitchDuration)
            }
            if dt <= gearRetractStart {
                return initialClimbPitch
            }
            return initialClimbPitch + (steadyClimbPitch - initialClimbPitch) * smoothstep((dt - gearRetractStart) / gearRetractDuration)
        }

        /// Normalized landing-gear deployment (`1` extended, `0` retracted)
        /// for `phase` at `secondsAfterLiftOff` (ignored outside `.climb`).
        public static func gearDeployment(phase: Phase, secondsAfterLiftOff dt: Double = 0) -> Float {
            guard phase == .climb, dt.isFinite, dt > gearRetractStart else { return 1 }
            return Float(1 - smoothstep((dt - gearRetractStart) / gearRetractDuration))
        }

        private static func smoothstep(_ u: Double) -> Double {
            let t = min(max(u, 0), 1)
            return t * t * (3 - 2 * t)
        }
    }

    /// Decision 702: a flight, for the camera that follows its aircraft:
    /// its airfield (``Laid/Field/seed``), the hour its runway time falls
    /// in (hours since the game began), whether it lands, and its number
    /// among that hour's landings or take-offs. Nothing is kept of it:
    /// the same numbers give the same flight again.
    ///
    /// Decision 771: a company route's flight is its leg and whether it
    /// lands, whatever field and hour it falls in (its `field`, `hours`
    /// and `index` are 0): the session can name the landing of a flight
    /// it followed away (``init(leg:landing:)``).
    public struct FlightID: Hashable, Sendable {
        public let field: Int32
        public let hours: Int64
        public let landing: Bool
        public let index: Int
        public let leg: Leg?
        /// Decision 831: Santa's sleigh, the pass of Christmas Eve it flies
        /// (``SantaFlight``), or of another day of the event when `landing`;
        /// `nil` for an aircraft.
        public let santa: Int?

        public init(field: Int32, hours: Int64, landing: Bool, index: Int) {
            self.field = field
            self.hours = hours
            self.landing = landing
            self.index = index
            leg = nil
            santa = nil
        }

        public init(leg: Leg, landing: Bool) {
            field = 0
            hours = 0
            self.landing = landing
            index = 0
            self.leg = leg
            santa = nil
        }

        /// Decision 831: the sleigh of Christmas Eve's pass `pass`; with
        /// `home` (decision 831, later), of the event's other days' pass,
        /// flying home to Rovaniemi, as a landing.
        public init(santa pass: Int, home: Bool = false) {
            field = 0
            hours = 0
            landing = home
            index = 0
            leg = nil
            santa = pass
        }
    }

    /// Decision 702: what a flight's aircraft is doing.
    public enum Phase: Hashable, Sendable {
        case approach, landingRoll, taxiIn, parked, pushBack, taxiOut, lineUp, takeOffRoll, climb

        /// Whether it has its landing lights on: in the air and on the
        /// runway.
        var landingLights: Bool {
            switch self {
            case .approach, .landingRoll, .lineUp, .takeOffRoll, .climb: true
            case .taxiIn, .parked, .pushBack, .taxiOut: false
            }
        }
    }

    /// The airfields of a scene, laid for the aircraft drawn each frame.
    public struct Laid: Sendable {
        struct Stand: Sendable {
            let nose: Map3DPoint
            let forward: Map3DPoint
            /// The widest wings it takes beside its neighbours, metres; 0
            /// for a stand left empty (``giveRoom(to:seed:wide:propeller:runway:)``).
            var room: Float
            /// Whether a jet bridge ends by it.
            var bridged = false
            /// The taxiways' point it is reached from (``Field/nodes``),
            /// `nil` when none is near.
            var node: Int?
        }

        struct Runway: Sendable {
            let a: Map3DPoint
            let b: Map3DPoint
            let length: Float
            /// Decision 702: the drawn ground along it from `a` to `b`, a
            /// height every ``heightStep`` metres and at `b`: a runway on
            /// an island's hill (Qimei, Green Island) rises between its
            /// ends, and an aircraft set on the straight line between
            /// them rolled under it. Empty: the straight line.
            var heights: [Float] = []
            static let heightStep: Float = 20

            /// The ground `s` metres from `a`, held level past the ends.
            func height(at s: Float) -> Float {
                guard heights.count > 1, length > 0 else { return a.y + (b.y - a.y) * min(1, max(0, s / max(length, 1))) }
                let along = min(1, max(0, s / length)) * Float(heights.count - 1)
                let index = min(Int(along), heights.count - 2)
                return heights[index] + (heights[index + 1] - heights[index]) * (along - Float(index))
            }
        }

        /// Where a taxiway meets a runway: the taxiways' point, and how
        /// far along the runway from its `a` it is, metres.
        struct Link: Sendable {
            let runway: Int
            let node: Int
            let along: Float
            /// From each of the taxiways' points, the next on the shortest
            /// way to this one; −1 from a point with no way to it.
            let next: [Int32]
        }

        struct Field: Sendable {
            let seed: Int32
            /// The world's airports that are this airfield, by their place
            /// in ``GameWorld/airports``.
            let airports: [Int]
            var stands: [Stand]
            /// The longest first.
            let runways: [Runway]
            /// The share of its aircraft that are wide-bodied, and
            /// propeller-driven; the rest narrow-bodied jets.
            let wide: Float
            let propeller: Float
            /// The taxiways' points, and where they meet the runways.
            var nodes: [Map3DPoint] = []
            var links: [Link] = []
            /// The stands the flights turn round at, in the order they are
            /// given out; the others keep an aircraft all day.
            var rotation: [Int] = []
            /// Decision 1056: the drawn ground under the airfield, kept
            /// for the ways its aircraft taxi (``onGround(_:)``); `nil`:
            /// each way runs straight between its points.
            var ground: Map3DGroundGrid?

            /// Decision 1056: how far apart a taxiing aircraft's way is
            /// set on the ground, metres.
            static let groundStep: Float = 15

            /// `point` on the drawn ground.
            func onGround(_ point: Map3DPoint) -> Map3DPoint {
                Map3DPoint(point.x, ground?.keptHeight(x: point.x, z: point.z) ?? point.y, point.z)
            }

            /// Decision 1056: `path` with a point every ``groundStep``
            /// metres or less, each on the drawn ground: between the
            /// taxiways' points, hundreds of metres apart on a straight,
            /// an aircraft followed the line from one to the next, under
            /// a rise of the ground and over a dip.
            func onGround(_ path: [Map3DPoint]) -> [Map3DPoint] {
                guard ground != nil, path.count > 1 else { return path }
                var laid: [Map3DPoint] = [onGround(path[0])]
                for (a, b) in zip(path, path.dropFirst()) {
                    let steps = max(1, Int((Map3DPoint(b.x - a.x, 0, b.z - a.z).length / Self.groundStep).rounded(.up)))
                    for step in 1...steps { laid.append(onGround(a + (b - a) * (Float(step) / Float(steps)))) }
                }
                return laid
            }
        }

        let fields: [Field]
        /// Decision 702: the map's edges in the scene (x from, x to, z
        /// from, z to): past them there is no ground to follow an aircraft
        /// over. `nil`: no edges.
        var edges: (x: ClosedRange<Float>, z: ClosedRange<Float>)?
        /// Decision 771: the world point at the scene's origin, in world
        /// units (``Map3DScene/originX``), for where the routes fly.
        var sceneOrigin: (x: Double, y: Double) = (0, 0)
        private let kept = Kept()
        public var isEmpty: Bool { fields.isEmpty }

        init(fields: [Field]) {
            self.fields = fields
        }

        /// `airfields` in `scene` of `world`: every airfield with a runway
        /// within the map.
        public init(world: GameWorld, scene: Map3DScene, airfields: RealAirfields) {
            self.init(world: world, ground: scene.drawnGround, originX: scene.originX, originY: scene.originY, airfields: airfields,
                      footprints: scene.footprintTiles)
        }

        /// `airfields` of `world` on the kept `ground` of a scene whose
        /// origin is the world point (`originX`, `originY`); decision
        /// 1287: no aircraft parked over a building of `footprints` (the
        /// scene's real buildings, ``Map3DScene/footprintTiles``).
        init(world: GameWorld, ground drawn: Map3DGroundGrid, originX: Double, originY: Double, airfields: RealAirfields,
             footprints: FootprintTiles? = nil) {
            let metre = Double(WorldCoordinate.unitsPerMetre)
            func scenePoint(_ x: Double, _ y: Double) -> Map3DPoint { Map3DPoint(Float((x - originX) / metre), 0, Float((y - originY) / metre)) }
            guard let frame = RealWorldFrame(world: world) else {
                fields = []
                return
            }
            sceneOrigin = (originX, originY)
            let corner = scenePoint(0, 0)
            let far = scenePoint(Double(world.bounds.width), Double(world.bounds.height))
            edges = (min(corner.x, far.x)...max(corner.x, far.x), min(corner.z, far.z)...max(corner.z, far.z))
            /// `point` in the scene at height 0; `nil` off the map.
            func level(_ point: RealAirfields.Point) -> Map3DPoint? {
                let at = frame.worldPosition(latitude: point.latitude, longitude: point.longitude)
                guard at.x >= 0, at.y >= 0, at.x < Double(world.bounds.width), at.y < Double(world.bounds.height) else { return nil }
                return scenePoint(at.x, at.y)
            }
            func place(_ point: RealAirfields.Point) -> Map3DPoint? {
                level(point).map { Map3DPoint($0.x, drawn.height(x: $0.x, z: $0.z, world: world), $0.z) }
            }
            var made: [Field] = []
            for (number, field) in airfields.fields.enumerated() {
                var runways: [Runway] = []
                for runway in field.runways {
                    guard let first = runway.line.first, let last = runway.line.last, let a = place(first), let b = place(last) else { continue }
                    let length = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
                    guard length > 300 else { continue }
                    let steps = max(1, Int((length / Runway.heightStep).rounded(.up)))
                    let heights = (0...steps).map { step -> Float in
                        let at = a + (b - a) * (Float(step) / Float(steps))
                        return drawn.height(x: at.x, z: at.z, world: world)
                    }
                    runways.append(Runway(a: a, b: b, length: length, heights: heights))
                }
                guard !runways.isEmpty else { continue }
                runways.sort { $0.length > $1.length }
                let noses = field.stands.map { place($0.nose) }
                // Decision 713: the jet bridges' ends placed once a field,
                // and level (only how far they are from a stand is asked):
                // placed again for every stand, each with the ground's
                // height under it, they were most of the frame the 3D map
                // opened on (Taoyuan: 40 bridges for each of its stands).
                let bridgeEnds = field.bridges.compactMap { level($0.to) }
                var stands: [Stand] = []
                for (index, stand) in field.stands.enumerated() {
                    guard let nose = noses[index] else { continue }
                    var forward: Map3DPoint
                    if let heading = stand.heading {
                        let way = Map3DScene.Builder.direction(degrees: heading)
                        forward = Map3DPoint(Float(way.x), 0, Float(way.z))
                    } else {
                        // Nose in, away from the nearest runway.
                        forward = Self.away(from: runways, at: nose)
                    }
                    let bridged = bridgeEnds.contains { Map3DPoint($0.x - nose.x, 0, $0.z - nose.z).length < 35 }
                    stands.append(Stand(nose: nose, forward: forward, room: 0, bridged: bridged))
                }
                // The game's airports within 4 km of the airfield's middle.
                var airports: [Int] = []
                var passengers: Int64 = 0, flights: Int64 = 0
                if let middle = place(field.at) {
                    for (index, airport) in world.airports.enumerated() {
                        let at = scenePoint(Double(airport.point.x), Double(airport.point.y))
                        if Map3DPoint(at.x - middle.x, 0, at.z - middle.z).length < 4_000 {
                            airports.append(index)
                            passengers += airport.dailyPassengers
                            flights += airport.dailyFlights
                        }
                    }
                }
                var wide: Float = 0, propeller: Float = runways[0].length < 1_700 ? 1 : 0.6
                if flights > 0 {
                    let each = Float(passengers) / Float(flights)
                    wide = min(0.5, max(0, (each - 100) / 200))
                    propeller = each > 150 ? 0 : 0.35
                }
                let seed = Int32(truncatingIfNeeded: number &* 7_919 &+ 17)
                // Decision 1287: the buildings round the stands (a terminal's
                // pier, a hangar), which no parked aircraft may cover.
                var buildings: [[Map3DPoint]] = []
                if let footprints, !stands.isEmpty {
                    let reach = 100.0
                    let xs = stands.map { originX + Double($0.nose.x) * metre }, ys = stands.map { originY + Double($0.nose.z) * metre }
                    let region = WorldRegion(minX: xs.min()! - reach * metre, minY: ys.min()! - reach * metre,
                                             maxX: xs.max()! + reach * metre, maxY: ys.max()! + reach * metre)
                    buildings = Map3DFootprints(tiles: footprints, frame: frame, region: region).buildings.compactMap { building in
                        guard let ring = building.rings.first, ring.count >= 3 else { return nil }
                        return ring.map { scenePoint($0.x, $0.y) }
                    }
                }
                Self.giveRoom(to: &stands, seed: seed, wide: wide, propeller: propeller, runway: runways[0].length, buildings: buildings)
                var laid = Field(seed: seed, airports: airports, stands: stands, runways: runways, wide: wide, propeller: propeller)
                laid.layTaxiways(field.taxiways.map { $0.line.compactMap(place) })
                laid.ground = Self.ground(under: laid, drawn: drawn, originX: originX, originY: originY, world: world)
                made.append(laid)
            }
            fields = made
        }

        /// Decision 1056: the scene's drawn ground under `field`, a cell
        /// past its runways, taxiways and stands; `nil` for one too wide
        /// to keep.
        static func ground(under field: Field, drawn: Map3DGroundGrid, originX: Double, originY: Double, world: GameWorld) -> Map3DGroundGrid? {
            let points = field.runways.flatMap { [$0.a, $0.b] } + field.nodes + field.stands.map(\.nose)
            guard let lowX = points.map(\.x).min(), let highX = points.map(\.x).max(), let lowZ = points.map(\.z).min(),
                  let highZ = points.map(\.z).max() else { return nil }
            let cell = Double(Land.cellLength), metre = Double(WorldCoordinate.unitsPerMetre), margin = 80.0
            func line(_ at: Float, _ origin: Double, _ shift: Double) -> Int { Int(((origin + (Double(at) + shift) * metre) / cell).rounded(.down)) }
            let firstColumn = line(lowX, originX, -margin), lastColumn = line(highX, originX, margin) + 1
            let firstRow = line(lowZ, originY, -margin), lastRow = line(highZ, originY, margin) + 1
            let rows = lastRow - firstRow + 1, columns = lastColumn - firstColumn + 1
            guard rows > 1, columns > 1, rows * columns <= 60_000 else { return nil }
            var heights: [Float] = []
            heights.reserveCapacity(rows * columns)
            for row in firstRow...lastRow {
                for column in firstColumn...lastColumn {
                    heights.append(drawn.corner(row: row, column: column) ?? drawn.settled(row: row, column: column, world: world))
                }
            }
            return Map3DGroundGrid(originX: originX, originY: originY, firstRow: firstRow, firstColumn: firstColumn, rows: rows,
                                   columns: columns, heights: heights, file: nil)
        }

        /// The level way from the nearest of `runways` to `point`.
        static func away(from runways: [Runway], at point: Map3DPoint) -> Map3DPoint {
            var best: (distance: Float, way: Map3DPoint)?
            for runway in runways {
                let along = Map3DPoint(runway.b.x - runway.a.x, 0, runway.b.z - runway.a.z)
                let t = min(1, max(0, Map3DPoint(point.x - runway.a.x, 0, point.z - runway.a.z).dot(along) / (runway.length * runway.length)))
                let foot = Map3DPoint(runway.a.x, 0, runway.a.z) + along * t
                let off = Map3DPoint(point.x - foot.x, 0, point.z - foot.z)
                if best.map({ off.length < $0.distance }) ?? true, let way = off.normalized { best = (off.length, way) }
            }
            return best?.way ?? Map3DPoint(1, 0, 0)
        }

        /// Gives each of `stands` its room: the widest wings it takes with
        /// every other stand taking its own. OpenStreetMap maps a wide
        /// stand and the two narrow ones that share its ground as three,
        /// 20 m apart; so the stands are taken in a fixed shuffled order,
        /// each given the type the airport's mix picks for it, or the
        /// largest smaller one that clears the wings already given (4 m
        /// between wing tips), or none. Decision 1287: and whose ground
        /// seen from above (``plan``), with every smaller type's that may
        /// stand there instead, covers none of the ground already given
        /// (stands nose to tail, or turned to one another round a pier's
        /// corner, 4 m between wing tips said nothing of) nor any of
        /// `buildings` (scene outlines).
        static func giveRoom(to stands: inout [Stand], seed: Int32, wide: Float, propeller: Float, runway: Float,
                             buildings: [[Map3DPoint]] = []) {
            let order = stands.indices.sorted { map3DRandom(seed &+ 31, Int32($0)) < map3DRandom(seed &+ 31, Int32($1)) }
            let outlines = buildings.map(Outline.init)
            var given: [(nose: Map3DPoint, span: Float, ground: [Box])] = []
            for index in order {
                let nose = stands[index].nose
                var room: Float = 80
                for other in given { room = min(room, 2 * (Map3DPoint(other.nose.x - nose.x, 0, other.nose.z - nose.z).length - other.span / 2 - 4)) }
                var kind = kind(wide: wide, propeller: propeller, share: map3DRandom(seed &+ 32, Int32(index)), runway: runway, room: room)
                var ground: [Box]?
                while Map3DAircraftStudies.dimensions(kind).wingspan <= room {
                    let boxes = Self.ground(of: kind, at: stands[index])
                    let reach = Map3DAircraftStudies.dimensions(kind).length
                    let clear = !given.contains { other in
                        Map3DPoint(other.nose.x - nose.x, 0, other.nose.z - nose.z).length < reach + 80
                            && boxes.contains { box in other.ground.contains { box.overlaps($0) } }
                    } && !outlines.contains { outline in boxes.contains { outline.overlaps($0) } }
                    if clear {
                        ground = boxes
                        break
                    }
                    guard let next = smallerKind[kind] else { break }
                    kind = next
                }
                guard let ground else { continue }
                let span = Map3DAircraftStudies.dimensions(kind).wingspan
                stands[index].room = span + 0.5
                given.append((nose, span, ground))
            }
        }

        /// Decision 1287: each type's ground seen from above, as boxes
        /// along it: from and to, metres from its middle towards its nose,
        /// and half their width; together they cover every triangle of
        /// its model (``Map3DAircraftStudies/model(_:far:palette:)``) laid
        /// flat: the fuselage, the wings and engines, the tailplane.
        static let plan: [Kind: [(from: Float, to: Float, half: Float)]] = [
            .commuter19: [(-8.5, -6.0, 3.3), (-6.0, -1.0, 0.9), (-1.0, 0.0, 1.8), (0.0, 3.0, 8.5), (3.0, 4.5, 3.7), (4.5, 8.5, 0.8)],
            .regional70: [(-14.0, -11.5, 3.7), (-11.5, -2.5, 1.4), (-2.5, 0.0, 4.4), (0.0, 3.0, 13.6), (3.0, 6.0, 6.0), (6.0, 14.0, 1.5)],
            .regionalJet100: [(-18.0, -13.0, 5.1), (-13.0, -2.0, 1.7), (-2.0, 1.5, 15.1), (1.5, 3.0, 9.6), (3.0, 8.0, 5.9), (8.0, 18.5, 1.9)],
            .narrowJet: [(-22.5, -16.0, 6.3), (-16.0, -3.5, 2.0), (-3.5, 1.5, 18.0), (1.5, 4.0, 12.3), (4.0, 11.0, 7.4), (11.0, 22.5, 2.0)],
            .wideJet: [(-33.5, -24.0, 9.4), (-24.0, -15.5, 2.8), (-15.5, -5.5, 32.4), (-5.5, 2.0, 23.5), (2.0, 10.5, 13.0), (10.5, 33.5, 3.0)],
            .longHaulWide: [(-37.0, -27.0, 11.1), (-27.0, -11.0, 3.4), (-11.0, -2.0, 32.8), (-2.0, 4.0, 23.0), (4.0, 11.0, 12.9), (11.0, 37.0, 3.5)],
        ]

        /// Decision 1287: the ground an aircraft of `kind` parked at
        /// `stand` covers, and that of each smaller type that may park
        /// there in its place (its wings no wider), nose at the stand.
        static func ground(of kind: Kind, at stand: Stand) -> [Box] {
            let span = Map3DAircraftStudies.dimensions(kind).wingspan
            var boxes: [Box] = []
            for each in Kind.allCases where Map3DAircraftStudies.dimensions(each).wingspan <= span {
                let middle = stand.nose - stand.forward * (Map3DAircraftStudies.dimensions(each).length / 2)
                for part in plan[each] ?? [] {
                    boxes.append(Box(middle: middle, forward: stand.forward, from: part.from, to: part.to, half: part.half))
                }
            }
            return boxes
        }

        /// Decision 1287: a box on the ground, its corners in the scene.
        struct Box: Sendable {
            let corners: [(x: Float, z: Float)]
            let low: (x: Float, z: Float)
            let high: (x: Float, z: Float)

            init(middle: Map3DPoint, forward: Map3DPoint, from: Float, to: Float, half: Float) {
                let side = (x: -forward.z, z: forward.x)
                let parts: [(along: Float, across: Float)] = [(from, -half), (to, -half), (to, half), (from, half)]
                corners = parts.map { part in
                    (middle.x + forward.x * part.along + side.x * part.across, middle.z + forward.z * part.along + side.z * part.across)
                }
                low = (corners.map(\.x).min()!, corners.map(\.z).min()!)
                high = (corners.map(\.x).max()!, corners.map(\.z).max()!)
            }

            /// Whether `p` is inside it.
            func contains(_ p: (x: Float, z: Float)) -> Bool {
                var sides: Set<Bool> = []
                for index in 0..<4 {
                    let a = corners[index], b = corners[(index + 1) % 4]
                    sides.insert((b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) > 0)
                }
                return sides.count == 1
            }

            /// Whether it and `other` share ground: no side of either
            /// keeps them apart.
            func overlaps(_ other: Box) -> Bool {
                guard low.x < other.high.x, other.low.x < high.x, low.z < other.high.z, other.low.z < high.z else { return false }
                for shape in [corners, other.corners] {
                    for index in 0..<2 {
                        let a = shape[index], b = shape[index + 1]
                        let axis = (x: a.z - b.z, z: b.x - a.x)
                        let mine = corners.map { $0.x * axis.x + $0.z * axis.z }, theirs = other.corners.map { $0.x * axis.x + $0.z * axis.z }
                        if mine.max()! <= theirs.min()! || theirs.max()! <= mine.min()! { return false }
                    }
                }
                return true
            }
        }

        /// Decision 1287: a building's outline in the scene.
        struct Outline: Sendable {
            let points: [(x: Float, z: Float)]
            let low: (x: Float, z: Float)
            let high: (x: Float, z: Float)

            init(_ ring: [Map3DPoint]) {
                points = ring.map { ($0.x, $0.z) }
                low = (points.map(\.x).min() ?? 0, points.map(\.z).min() ?? 0)
                high = (points.map(\.x).max() ?? 0, points.map(\.z).max() ?? 0)
            }

            func contains(_ p: (x: Float, z: Float)) -> Bool {
                var into = false
                for (index, q) in points.enumerated() {
                    let r = points[(index + 1) % points.count]
                    if (q.z > p.z) != (r.z > p.z), p.x < (r.x - q.x) * (p.z - q.z) / (r.z - q.z) + q.x { into.toggle() }
                }
                return into
            }

            /// Whether `box` covers any of it: a side of one crosses a side
            /// of the other, or one stands inside the other.
            func overlaps(_ box: Box) -> Bool {
                guard points.count >= 3, low.x < box.high.x, box.low.x < high.x, low.z < box.high.z, box.low.z < high.z else { return false }
                func side(_ p: (x: Float, z: Float), _ q: (x: Float, z: Float), _ r: (x: Float, z: Float)) -> Float {
                    (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x)
                }
                for (index, p) in points.enumerated() {
                    let q = points[(index + 1) % points.count]
                    for corner in 0..<4 {
                        let r = box.corners[corner], t = box.corners[(corner + 1) % 4]
                        if side(p, q, r) * side(p, q, t) < 0, side(r, t, p) * side(r, t, q) < 0 { return true }
                    }
                }
                return contains(box.corners[0]) || box.contains(points[0])
            }
        }

        /// The type of an aircraft of `field`, picked by `share` (0–1)
        /// among those `runway` metres of runway and `room` metres of
        /// wingspan take.
        static func kind(_ field: Field, share: Float, runway: Float, room: Float = .infinity) -> Kind {
            kind(wide: field.wide, propeller: field.propeller, share: share, runway: runway, room: room)
        }

        /// The next smaller type when a runway or stand cannot take `kind`.
        static let smallerKind: [Kind: Kind] = [
            .longHaulWide: .wideJet,
            .wideJet: .narrowJet,
            .narrowJet: .regionalJet100,
            .regionalJet100: .regional70,
            .regional70: .commuter19,
        ]

        /// The type `share` (0–1) picks at an airport `wide` of whose
        /// aircraft are wide-bodied and `propeller` propeller-driven.
        static func kind(wide: Float, propeller: Float, share: Float, runway: Float, room: Float = .infinity) -> Kind {
            var kind: Kind
            if share < wide {
                kind = share < wide * 0.6 ? .wideJet : .longHaulWide
            } else if share > 1 - propeller {
                kind = share > 1 - propeller * 0.25 && wide == 0 ? .commuter19 : .regional70
            } else {
                let jetSpan = max(0, 1 - propeller - wide)
                kind = share > wide + jetSpan * 0.70 ? .regionalJet100 : .narrowJet
            }
            // The next smaller, until it fits.
            while let next = smallerKind[kind],
                  Map3DAircraft.figures(kind).runway > runway || Map3DAircraftStudies.dimensions(kind).wingspan > room {
                kind = next
            }
            return kind
        }

        /// A flight of a field: when it touches down or starts its roll
        /// (game seconds), which runway, its type and livery, and the
        /// stand it turns round at (`nil` at a field whose stands the
        /// taxiways do not reach: it is seen on the runway and in the air
        /// only).
        struct Flight {
            let time: Double
            let landing: Bool
            let runway: Int
            let kind: Kind
            let livery: Int
            var stand: Int?
            var id = FlightID(field: 0, hours: 0, landing: false, index: 0)
            /// Decision 771: a company route's take-off: where (level, in
            /// the scene) it turns towards once climbing.
            var target: Map3DPoint?
        }

        /// The flights of `field` whose runway time falls in hour `hour`
        /// of day `day`, `traffic` saying how many: spread evenly over the
        /// hour, the take-offs between the landings and never within 75
        /// seconds of one on the same runway. Each takes the next stand of
        /// its hour's lane of the field's rotation (decision 1277), so
        /// none is given while another aircraft still stands at it, and is
        /// of a type that fits it.
        ///
        /// Decision 771: the company's routes' flights of the hour land and
        /// leave at their own times, of their own type and in the
        /// company's livery, and as many fewer of the airport's own
        /// (they were among them); a route's take-off turns towards where
        /// it flies, in a scene whose world origin is `origin`.
        static func flights(of field: Field, day: Int64, hour: Int, traffic: Traffic, origin: (x: Double, y: Double) = (0, 0)) -> [Flight] {
            var landings = 0, takeOffs = 0
            for airport in field.airports where traffic.landings.indices.contains(airport) && traffic.landings[airport].indices.contains(hour) {
                landings += traffic.landings[airport][hour]
                takeOffs += traffic.takeOffs[airport][hour]
            }
            let start = Double(day * GameTime.secondsPerDay) + Double(hour) * 3_600
            var legs: [(route: Route, leg: Leg, landing: Bool, time: Double)] = []
            for route in traffic.routes {
                for airport in field.airports {
                    legs += route.legs(at: airport, from: start, to: start + 3_600).map { (route, $0.leg, $0.landing, $0.time) }
                }
            }
            let routeLandings = legs.filter(\.landing).count, routeTakeOffs = legs.count - routeLandings
            landings = max(0, landings - routeLandings)
            takeOffs = max(0, takeOffs - routeTakeOffs)
            guard landings + takeOffs + legs.count > 0 else { return [] }
            let hours = day &* 24 &+ Int64(hour)
            let salt = Int32(truncatingIfNeeded: hours)
            // Two runways side by side share the flights.
            let pair = field.runways.count > 1 && field.runways[1].length > field.runways[0].length * 0.7 ? 2 : 1
            // The rotation. Decision 1277: an aircraft holds its stand from
            // up to an hour before its hour's start (a take-off: 45
            // minutes standing, pushed back, taxiing out) to up to an hour
            // after its end (a landing: taxiing in, 45 minutes standing),
            // so the flights of hours one and two apart can meet at a
            // stand and those three apart never. The rotation is dealt
            // into three lanes, one for each hour of three in turn, and an
            // hour gives out only its own lane's stands, each once; a
            // flight past them has none. (Decision 702 gave an island's
            // few stands out every hour, and the next hour's take-off
            // stood where the last hour's landing still stood.)
            let lane = Self.lane(of: field, hours: hours)
            let slots = min(128, lane.count)
            let turn = Self.floorDivide(hours, 3)
            func stand(_ slot: Int) -> Int? {
                guard slot < slots else { return nil }
                return lane[Int(Self.floorModulo(turn &* Int64(slots) &+ Int64(slot), Int64(lane.count)))]
            }
            // A lane of one stand gives it to the landing and to the
            // take-off in turn.
            let takeOffFirst = lane.count == 1 && Self.floorModulo(turn, 2) == 1
            func slot(_ index: Int, landing: Bool) -> Int {
                index * 2 + (landing == takeOffFirst ? 1 : 0)
            }
            func flight(_ index: Int, landing: Bool, time: Double, runway: Int) -> Flight {
                let r = { (n: Int32) in map3DRandom(field.seed, salt, salt: Int32(index) &* 8 &+ (landing ? 0 : 4) &+ n) }
                // Decision 771: after the routes' flights, which take the
                // first stands.
                let stand = stand(slot(index + (landing ? routeLandings : routeTakeOffs), landing: landing))
                return Flight(time: time, landing: landing, runway: runway,
                              kind: kind(field, share: r(0), runway: field.runways[runway].length, room: stand.map { field.stands[$0].room } ?? .infinity),
                              livery: Int(r(1) * Float(Map3DAircraft.liveries.count)) % Map3DAircraft.liveries.count, stand: stand,
                              id: FlightID(field: field.seed, hours: hours, landing: landing, index: index))
            }
            /// A route's flight: its type, the largest that fits under it
            /// that the runway takes, and a stand only one it fits at.
            func routeFlight(_ route: Route, leg: Leg, landing: Bool, time: Double, runway: Int, slot: Int) -> Flight {
                var kind = route.kind
                while let next = smallerKind[kind], Map3DAircraft.figures(kind).runway > field.runways[runway].length { kind = next }
                let given = stand(slot).flatMap { field.stands[$0].room >= Map3DAircraftStudies.dimensions(kind).wingspan ? $0 : nil }
                return Flight(time: time, landing: landing, runway: runway, kind: kind, livery: Map3DAircraft.companyLivery, stand: given,
                              id: FlightID(leg: leg, landing: landing))
            }
            var flights: [Flight] = []
            for index in 0..<landings {
                flights.append(flight(index, landing: true, time: start + (Double(index) + 0.5) * 3_600 / Double(landings), runway: index % pair))
            }
            // Decision 771: the routes' landings, at the first stands.
            var landed = 0, left = 0
            for found in legs where found.landing {
                flights.append(routeFlight(found.route, leg: found.leg, landing: true, time: found.time, runway: (landings + landed) % pair,
                                           slot: slot(landed, landing: true)))
                landed += 1
            }
            let touchdowns = flights
            func clear(_ time: Double, _ runway: Int) -> Double {
                var time = time
                while touchdowns.contains(where: { $0.runway == runway && abs($0.time - time) < 75 }) { time += 80 }
                return time
            }
            for index in 0..<takeOffs {
                let runway = (index + 1) % pair
                flights.append(flight(index, landing: false, time: clear(start + (Double(index) + 0.25) * 3_600 / Double(takeOffs), runway), runway: runway))
            }
            for found in legs where !found.landing {
                let runway = (takeOffs + left + 1) % pair
                var made = routeFlight(found.route, leg: found.leg, landing: false, time: clear(found.time, runway), runway: runway,
                                       slot: slot(left, landing: false))
                made.target = target(of: found.route, leg: found.leg, origin: origin)
                flights.append(made)
                left += 1
            }
            return flights
        }

        /// Decision 1277: the stands of `field`'s rotation that the flights
        /// of hour `hours` (counted from the game's first) turn round at:
        /// every third of them, starting from the hour's place in three.
        static func lane(of field: Field, hours: Int64) -> [Int] {
            let lane = Int(floorModulo(hours, 3))
            return field.rotation.enumerated().compactMap { $0.offset % 3 == lane ? $0.element : nil }
        }

        static func floorDivide(_ a: Int64, _ b: Int64) -> Int64 {
            a >= 0 ? a / b : -((-a + b - 1) / b)
        }

        static func floorModulo(_ a: Int64, _ b: Int64) -> Int64 {
            (a % b + b) % b
        }

        /// Whether the airfields land towards the north-east on game day
        /// `day`: October to March, into the winter monsoon; towards the
        /// south-west the rest of the year.
        static func landsNorthEast(day: Int64) -> Bool {
            let month = GameDate(day: day).month
            return month >= 10 || month <= 3
        }

        /// A flight laid on its field: what does not change while it is
        /// seen (its runway the way it is used, its speeds, its way along
        /// the taxiways), worked out once (``plan(_:on:northEast:)``) so
        /// each frame only reads where it is (``pose(_:second:)``).
        struct Planned: Sendable {
            let flight: Flight
            /// The runway's ends the way it is used, the level way along
            /// it, and its length, metres.
            let from: Map3DPoint
            let to: Map3DPoint
            let forward: Map3DPoint
            let length: Double
            /// Decision 702: the runway, and whether it is used from its
            /// `b` to its `a`, for the ground along it.
            var runway: Runway?
            var turned = false
            /// A landing: where it aims, its speed over the threshold, how
            /// long it brakes and how far along it has slowed.
            var aim = 0.0
            var speed = 0.0
            var stop = 0.0
            var slowed = 0.0
            /// A take-off: where its roll starts and how long it lasts.
            var start = 0.0
            var roll = 0.0
            /// With a stand the taxiways reach: how long it rolls on the
            /// runway to its taxiway (a landing), its way between the
            /// runway and the stand's point (and, for a landing, on to the
            /// stand), that way's length, and for a take-off how long its
            /// taxi and its push back last.
            var rolled: Double?
            var path: [Map3DPoint] = []
            var total = 0.0
            var taxi = 0.0
            var push = 0.0
            /// Its stand: its number, where the aircraft's middle stands,
            /// the way it points, whether a bridge reaches it, and the
            /// taxiways' point it is pushed back to.
            var stand: Int?
            var parked = Map3DPoint.zero
            var facing = Map3DPoint(1, 0, 0)
            var bridged = false
            var node = Map3DPoint.zero

            /// On the runway `s` metres from the end it starts at, on the
            /// runway's own ground, held level past its ends.
            func onRunway(_ s: Double, height: Double = 0, pitch: Double = 0) -> Drawn {
                let share = Float(min(1, max(0, s / length)))
                let level = runway.map { $0.height(at: (turned ? 1 - share : share) * $0.length) } ?? from.y + (to.y - from.y) * share
                let ground = Map3DPoint(from.x + forward.x * Float(s), level, from.z + forward.z * Float(s))
                return Drawn(ground: ground, height: Float(height), forward: forward, pitch: Float(pitch), kind: flight.kind, livery: flight.livery,
                             flying: true, flight: flight.id)
            }

            func drawn(at ground: Map3DPoint, forward: Map3DPoint) -> Drawn {
                Drawn(ground: ground, height: 0, forward: forward, pitch: 0, kind: flight.kind, livery: flight.livery, flying: true, flight: flight.id)
            }

            /// Decision 702: the way round on the runway at `s` metres
            /// along it: on along the middle line, across to one side and
            /// back (`ahead`: for a landing that goes back the way it
            /// came); or coming back along one side and across on to the
            /// middle line at `s`, facing the way the runway is used (a
            /// take-off lining up). Some 10 m to the side: a runway is 23 m
            /// wide or more.
            func turnRound(from s: Double, ahead: Bool) -> [Map3DPoint] {
                let side = Map3DPoint(forward.z, 0, -forward.x) * 9
                if ahead {
                    return [onRunway(s).ground, onRunway(s + 28).ground, onRunway(s + 34).ground + side, onRunway(s + 10).ground + side]
                }
                return [onRunway(s + 45).ground + side, onRunway(s - 14).ground + side, onRunway(s - 18).ground]
            }

            var atStand: Drawn {
                Drawn(ground: parked, height: 0, forward: facing, pitch: 0, kind: flight.kind, livery: flight.livery, flying: false, stand: stand,
                      bridged: bridged, flight: flight.id, phase: .parked)
            }
        }

        /// `flight` laid on `field`, landing towards the north-east or not.
        static func plan(_ flight: Flight, on field: Field, northEast: Bool) -> Planned? {
            let runway = field.runways[flight.runway]
            var from = runway.a, to = runway.b, turned = false
            // x east, z south: north-east is +x, −z.
            let along = Map3DPoint(to.x - from.x, 0, to.z - from.z)
            if (along.x - along.z > 0) != northEast {
                swap(&from, &to)
                turned = true
            }
            guard let forward = Map3DPoint(to.x - from.x, 0, to.z - from.z).normalized else { return nil }
            let length = Double(runway.length), figures = Map3DAircraft.figures(flight.kind)
            var plan = Planned(flight: flight, from: from, to: to, forward: forward, length: length)
            plan.runway = runway
            plan.turned = turned
            // The taxiways' meetings with this runway, measured the way it
            // is used, that have a way to the stand's point.
            let stand = flight.stand.flatMap { index in field.stands[index].node.map { (index: index, stand: field.stands[index], node: $0) } }
            func links() -> [(link: Link, s: Double)] {
                guard let stand else { return [] }
                return field.links.filter { $0.runway == flight.runway && ($0.next[stand.node] >= 0 || $0.node == stand.node) }
                    .map { ($0, turned ? length - Double($0.along) : Double($0.along)) }
            }
            if let stand {
                plan.stand = stand.index
                plan.parked = stand.stand.nose - stand.stand.forward * (Map3DAircraftStudies.dimensions(flight.kind).length / 2)
                plan.facing = stand.stand.forward
                plan.bridged = stand.stand.bridged
                plan.node = field.nodes[stand.node]
            }
            if flight.landing {
                plan.aim = min(400, length * 0.14)
                plan.speed = figures.approach
                plan.stop = (plan.speed - Map3DAircraft.taxiSpeed) / Map3DAircraft.braking
                plan.slowed = plan.aim + plan.speed * plan.stop - Map3DAircraft.braking * plan.stop * plan.stop / 2
                // Off by the first taxiway past where it has slowed, turning
                // from 20 m before it; along the taxiways to the stand's
                // point, and in to the stand.
                if let stand, let exit = links().filter({ $0.s > plan.slowed + 20 }).min(by: { $0.s < $1.s }) {
                    plan.rolled = (exit.s - 20 - plan.slowed) / Map3DAircraft.taxiSpeed
                    plan.path = [plan.onRunway(exit.s - 20).ground, plan.onRunway(exit.s).ground]
                        + field.way(from: stand.node, to: exit.link).reversed() + [plan.parked]
                    plan.total = Self.length(of: plan.path)
                } else if let stand, let exit = links().max(by: { $0.s < $1.s }) {
                    // Decision 702: its taxiway is behind it (a short
                    // runway with its apron by the middle): it turns round
                    // on the runway and rolls back to it.
                    plan.rolled = 0
                    plan.path = plan.turnRound(from: plan.slowed, ahead: true) + [plan.onRunway(exit.s).ground]
                        + field.way(from: stand.node, to: exit.link).reversed() + [plan.parked]
                    plan.total = Self.length(of: plan.path)
                }
            } else {
                // It rolls from where it lined up: with a stand, 25 m past
                // the taxiway nearest the runway's start.
                plan.start = min(70, length * 0.04)
                plan.roll = figures.liftOff / Map3DAircraft.thrust
                // Decision 702: the runway its roll takes, and a third
                // more: with less of it left past a taxiway, it does not
                // start there.
                let needed = Map3DAircraft.thrust * plan.roll * plan.roll / 2 * 1.3
                let entries = links().filter { $0.s < length * 0.5 && length - ($0.s + 25) >= min(needed, length * 0.5) }
                if let stand, entries.isEmpty, let entry = links().min(by: { $0.s < $1.s }) {
                    // Decision 702: no taxiway near the runway's start (a
                    // short runway with its apron by the middle): it
                    // rolls back along the runway to its start and turns
                    // round there.
                    let turn = plan.turnRound(from: plan.start, ahead: false)
                    plan.path = field.way(from: stand.node, to: entry.link) + [plan.onRunway(entry.s).ground] + turn + [plan.onRunway(plan.start).ground]
                    plan.total = Self.length(of: plan.path)
                    plan.taxi = plan.total / Map3DAircraft.taxiSpeed
                    plan.push = Double((plan.node - plan.parked).length) / Map3DAircraft.pushSpeed
                    plan.rolled = 0
                } else if let stand, let entry = entries.min(by: { $0.s < $1.s }) {
                    plan.start = max(plan.start, min(entry.s, length - Double(figures.runway) * 0.6)) + 25
                    plan.path = field.way(from: stand.node, to: entry.link) + [plan.onRunway(entry.s).ground, plan.onRunway(plan.start).ground]
                    plan.total = Self.length(of: plan.path)
                    plan.taxi = plan.total / Map3DAircraft.taxiSpeed
                    plan.push = Double((plan.node - plan.parked).length) / Map3DAircraft.pushSpeed
                    plan.rolled = 0
                }
            }
            // Decision 1056: its way and its stand on the drawn ground.
            plan.path = field.onGround(plan.path)
            plan.parked = field.onGround(plan.parked)
            return plan
        }

        /// `flight` on `field` at game second `second`, or `nil` before it
        /// is seen or after it has gone (``pose(_:second:)``).
        static func pose(of flight: Flight, on field: Field, second: Double, northEast: Bool) -> Drawn? {
            plan(flight, on: field, northEast: northEast).flatMap { pose($0, second: second) }
        }

        /// Where `plan`'s flight is at game second `second`, or `nil`
        /// before it is seen or after it has gone: in the air, on the
        /// runway, and with a stand the taxiways reach, taxiing to it and
        /// standing at it for ``Map3DAircraft/turnaround`` after landing,
        /// or standing at it for as long, pushed back and taxiing out
        /// before leaving.
        static func pose(_ plan: Planned, second: Double) -> Drawn? {
            let flight = plan.flight, t = second - flight.time
            func doing(_ phase: Phase, _ drawn: Drawn) -> Drawn {
                var drawn = drawn
                drawn.phase = phase
                return drawn
            }
            if flight.landing {
                if t < 0 {
                    let out = -t * plan.speed
                    guard out < Map3DAircraft.seenFrom else { return nil }
                    // Decision 1210: smooth flare curve (`x + (1 - x) * x^5`)
                    // with C¹ glide-slope entry and zero touchdown sink rate.
                    return doing(.approach, plan.onRunway(plan.aim - out,
                                                          height: Map3DAircraft.Kinematics.landingApproachHeight(distanceOut: out),
                                                          pitch: Map3DAircraft.Kinematics.landingApproachPitch(distanceOut: out)))
                }
                if t < plan.stop {
                    return doing(.landingRoll, plan.onRunway(plan.aim + plan.speed * t - Map3DAircraft.braking * t * t / 2,
                                                             pitch: Map3DAircraft.Kinematics.landingDerotationPitch(secondsAfterTouchdown: t)))
                }
                guard let rolled = plan.rolled else {
                    // No way to a stand: gone by the runway's end.
                    let s = plan.slowed + Map3DAircraft.taxiSpeed * (t - plan.stop)
                    return s < plan.length - 60 ? doing(.landingRoll, plan.onRunway(s)) : nil
                }
                // Slowed: along the runway to its taxiway, already on its way to its stand.
                if t < plan.stop + rolled { return doing(.taxiIn, plan.onRunway(plan.slowed + Map3DAircraft.taxiSpeed * (t - plan.stop))) }
                let travelled = Map3DAircraft.taxiSpeed * (t - plan.stop - rolled)
                if travelled < plan.total {
                    let at = Self.point(on: plan.path, at: travelled)
                    return doing(.taxiIn, plan.drawn(at: at.point, forward: at.forward))
                }
                return travelled < plan.total + Map3DAircraft.turnaround * Map3DAircraft.taxiSpeed ? plan.atStand : nil
            }
            if t > 0 {
                let liftOff = plan.roll * Map3DAircraft.thrust
                if t < plan.roll {
                    return doing(.takeOffRoll, plan.onRunway(plan.start + Map3DAircraft.thrust * t * t / 2,
                                                             pitch: Map3DAircraft.Kinematics.takeOffRotationPitch(rollTime: t, rollDuration: plan.roll)))
                }
                let climbTime = t - plan.roll
                let (up, climbHeight) = Map3DAircraft.Kinematics.climbPosition(secondsAfterLiftOff: climbTime, liftOffSpeed: liftOff)
                let climbPitch = Map3DAircraft.Kinematics.climbPitch(secondsAfterLiftOff: climbTime)
                let gear = Map3DAircraft.Kinematics.gearDeployment(phase: .climb, secondsAfterLiftOff: climbTime)
                let lifted = plan.start + Map3DAircraft.thrust * plan.roll * plan.roll / 2
                guard flight.id.leg != nil else {
                    // Decision 1954: up to the cruise's start, as a route's:
                    // one followed was gone 1,080 m up, 7 km out.
                    guard climbHeight < Map3DAircraft.cruiseHeight else { return nil }
                    var drawn = plan.onRunway(lifted + up, height: climbHeight, pitch: climbPitch)
                    drawn.gearDeployment = gear
                    return doing(.climb, drawn)
                }
                // Decision 771: a route's aircraft climbs on to its
                // cruise's start, turning towards where it flies.
                guard climbHeight < Map3DAircraft.cruiseHeight else { return nil }
                let off = plan.onRunway(lifted).ground
                let toward = flight.target.flatMap { Map3DPoint($0.x - off.x, 0, $0.z - off.z).normalized }
                let at = Self.climbed(up, from: off, forward: plan.forward, toward: toward)
                return doing(.climb, Drawn(ground: at.ground, height: Float(climbHeight), forward: at.forward, pitch: Float(climbPitch),
                                           kind: flight.kind, livery: flight.livery, flying: true, flight: flight.id, gearDeployment: gear))
            }
            // It waits lined up for 25 seconds.
            if t > -25 { return doing(.lineUp, plan.onRunway(plan.start)) }
            guard plan.rolled != nil else { return nil }
            // Backwards in time from the line-up: its taxi from the
            // stand's point, a pause there, and the push back.
            var before = -25 - t
            if before < plan.taxi {
                let at = Self.point(on: plan.path, at: (plan.taxi - before) * Map3DAircraft.taxiSpeed)
                return doing(.taxiOut, plan.drawn(at: at.point, forward: at.forward))
            }
            before -= plan.taxi
            // Pushed back tail first, then turned the way it will go.
            let out = Map3DPoint(plan.node.x - plan.parked.x, 0, plan.node.z - plan.parked.z).normalized ?? plan.facing * -1
            if before < Map3DAircraft.pushPause {
                let onward = Self.point(on: plan.path, at: 0).forward
                let turn = Float(before / Map3DAircraft.pushPause)
                return doing(.pushBack, plan.drawn(at: plan.node, forward: (onward * (1 - turn) + out * -turn).normalized ?? onward))
            }
            before -= Map3DAircraft.pushPause
            // Decision 1354: a 1 µs guard absorbs Double ULP rounding at
            // `flight.startSecond` so a pushback-held aircraft stays cleanly
            // parked at its stand rather than flickering into `.pushBack`.
            if before < plan.push - 1e-6 {
                let share = Float(before / plan.push)
                return doing(.pushBack, plan.drawn(at: plan.node + (plan.parked - plan.node) * share,
                                                   forward: (out * -1 * (1 - share) + plan.facing * share).normalized ?? plan.facing))
            }
            return before - plan.push < Map3DAircraft.turnaround ? plan.atStand : nil
        }

        /// How long the level line `path` is, metres.
        static func length(of path: [Map3DPoint]) -> Double {
            zip(path, path.dropFirst()).reduce(0) { $0 + Double(Map3DPoint($1.1.x - $1.0.x, 0, $1.1.z - $1.0.z).length) }
        }

        /// The point `distance` metres along `path` and the way it runs
        /// there, turning over the 16 m round a corner.
        static func point(on path: [Map3DPoint], at distance: Double) -> (point: Map3DPoint, forward: Map3DPoint) {
            func plain(_ distance: Double) -> Map3DPoint {
                var left = Float(max(0, distance))
                for (a, b) in zip(path, path.dropFirst()) {
                    let step = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
                    if left <= step, step > 0 { return a + (b - a) * (left / step) }
                    left -= step
                }
                return path[path.count - 1]
            }
            let total = length(of: path), at = plain(distance)
            let behind = plain(max(0, distance - 8)), ahead = plain(min(total, distance + 8))
            return (at, Map3DPoint(ahead.x - behind.x, 0, ahead.z - behind.z).normalized ?? Map3DPoint(1, 0, 0))
        }

        /// What a frame reads again and again, kept: each hour's flights
        /// laid (``Planned``), and each day's aircraft parked all day.
        final class Kept: @unchecked Sendable {
            /// Review L19, P3-4: an hour's flights are laid once, with
            /// the numbers of the day that first asked for them, and stay
            /// as laid while they are seen: the hours either side of
            /// midnight are not laid again with the new day's numbers
            /// (their aircraft would jump).
            struct Hour: Hashable {
                let field: Int
                let hours: Int64
                /// Decision 771: the company's routes (``Traffic/routesKey``):
                /// an hour is laid again when they change.
                var routes = 0
            }

            struct Day: Hashable {
                let field: Int
                let day: Int64
                let turning: Bool
            }

            /// Decision 1354: resolved taxi/pushback holds for one airfield
            /// and hour window, cached so every frame only does an O(1) lookup.
            struct TaxiSchedule: Sendable {
                let schedule: AirportTaxiConflictResolver.Schedule
                let holds: [FlightID: AirportTaxiConflictResolver.Movement]

                init(schedule: AirportTaxiConflictResolver.Schedule) {
                    self.schedule = schedule
                    var held: [FlightID: AirportTaxiConflictResolver.Movement] = [:]
                    for movement in schedule.movements where !movement.holds.isEmpty {
                        held[movement.flight.id] = movement
                    }
                    holds = held
                }

                func visualSecond(for id: FlightID, at second: Double) -> Double {
                    guard !holds.isEmpty, let movement = holds[id] else { return second }
                    return movement.visualSecond(at: second)
                }
            }

            private let lock = NSLock()
            private var hours: [Hour: [Planned]] = [:]
            private var days: [Day: [Drawn]] = [:]
            private var taxiSchedules: [Hour: TaxiSchedule] = [:]
            private var taxiResolutions = 0
            /// The last moment's aircraft: a paused game asks for the same
            /// moment every frame.
            private var last: (second: Double, traffic: Int64?, still: Bool, drawn: [Drawn])?

            func moment(second: Double, traffic: Int64?, still: Bool, _ make: () -> [Drawn]) -> [Drawn] {
                lock.lock()
                if let last, last.second == second, last.traffic == traffic, last.still == still {
                    lock.unlock()
                    return last.drawn
                }
                lock.unlock()
                let made = make()
                lock.lock()
                last = (second, traffic, still, made)
                lock.unlock()
                return made
            }

            func plans(_ key: Hour, _ make: () -> [Planned]) -> [Planned] {
                lock.lock()
                defer { lock.unlock() }
                if let known = hours[key] { return known }
                // Review L19, P3-7: only the hours no longer seen go, not
                // those drawn now (laying them all again in one frame).
                if hours.count > Self.mostHours {
                    hours = hours.filter { abs($0.key.hours - key.hours) <= Self.hoursKept }
                }
                let made = make()
                hours[key] = made
                return made
            }

            /// How many hours' flights are kept before the old ones go,
            /// and how far from the hour asked for one is kept: the hours
            /// drawn are within two of now, so within four of each other.
            static let mostHours = 200
            static let hoursKept: Int64 = 4

            /// How many hours' flights are kept now.
            var hoursCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return hours.count
            }

            /// Decision 1354: caches one airfield's resolved taxi schedule per
            /// `(field, centerHours, routesKey)`. Unlocks while computing so
            /// `plans(_:_:)` never re-enters `lock`.
            func taxiSchedule(_ key: Hour, _ make: () -> TaxiSchedule) -> TaxiSchedule {
                lock.lock()
                if let known = taxiSchedules[key] {
                    lock.unlock()
                    return known
                }
                lock.unlock()
                let made = make()
                lock.lock()
                if let known = taxiSchedules[key] {
                    lock.unlock()
                    return known
                }
                if taxiSchedules.count > Self.mostHours {
                    taxiSchedules = taxiSchedules.filter { abs($0.key.hours - key.hours) <= Self.hoursKept }
                }
                taxiSchedules[key] = made
                taxiResolutions += 1
                lock.unlock()
                return made
            }

            /// How many taxi conflict batches have been resolved (for tests).
            var taxiResolutionsCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return taxiResolutions
            }

            /// How many resolved taxi schedules are kept now (for tests).
            var taxiSchedulesCount: Int {
                lock.lock()
                defer { lock.unlock() }
                return taxiSchedules.count
            }

            func parked(_ key: Day, _ make: () -> [Drawn]) -> [Drawn] {
                lock.lock()
                defer { lock.unlock() }
                if let known = days[key] { return known }
                if days.count > 60 { days = days.filter { $0.key.day == key.day } }
                let made = make()
                days[key] = made
                return made
            }
        }

        /// The aircraft at game second `second` (since the game began):
        /// those parked at the stands, and with `traffic` and not `still`
        /// those landing, leaving and taxiing. With `still` (Reduce
        /// Motion) none moves: the flights' aircraft stand at their stands
        /// for their time there, and that is all.
        public func aircraft(second: Double, traffic: Traffic?, still: Bool = false) -> [Drawn] {
            kept.moment(second: second, traffic: traffic.map { $0.day &* 7_919 &+ Int64($0.routesKey) }, still: still) {
                worked(second: second, traffic: traffic, still: still)
            }
        }

        /// Decision 1354: absolute game hour containing `second`, shared by
        /// scene rendering and follow-camera lookups so both hit the exact same
        /// taxi-conflict cache bucket.
        static func absoluteHour(at second: Double) -> Int64 {
            Int64((second / 3_600).rounded(.down))
        }

        private func worked(second: Double, traffic: Traffic?, still: Bool) -> [Drawn] {
            let centerHours = Self.absoluteHour(at: second)
            let day = GameDate.floorDivide(centerHours, 24)
            var drawn: [Drawn] = []
            for (number, field) in fields.enumerated() {
                let flies = traffic != nil && !field.airports.isEmpty
                // Parked all day: most of the stands no flight turns round
                // at.
                drawn += kept.parked(.init(field: number, day: day, turning: flies)) {
                    let salt = Int32(truncatingIfNeeded: day), turning = flies ? Set(field.rotation) : []
                    var parked: [Drawn] = []
                    for (index, stand) in field.stands.enumerated() where !turning.contains(index) {
                        let r = { (n: Int32) in map3DRandom(field.seed &+ 101, Int32(index), salt: salt &* 4 &+ n) }
                        guard r(0) < 0.9, stand.room > 16 else { continue }
                        let kind = Self.kind(field, share: r(1), runway: field.runways[0].length, room: stand.room)
                        let length = Map3DAircraftStudies.dimensions(kind).length
                        parked.append(Drawn(ground: stand.nose - stand.forward * (length / 2), height: 0, forward: stand.forward, pitch: 0, kind: kind,
                                            livery: Int(r(2) * Float(Map3DAircraft.liveries.count)) % Map3DAircraft.liveries.count, flying: false,
                                            stand: index, bridged: stand.bridged))
                    }
                    return parked
                }
                guard let traffic, flies else { continue }
                let taxi = still ? nil : taxiSchedule(of: number, centerHours: centerHours, traffic: traffic)
                // The flights whose runway time is within an hour and a
                // half: the hours next to midnight take the numbers of the
                // day that first drew them, and keep them.
                for offset in Int64(-2)...2 {
                    let at = centerHours + offset
                    let flightDay = GameDate.floorDivide(at, 24)
                    let flightHour = Int(at - flightDay * 24)
                    let plans = plans(of: number, day: flightDay, hour: flightHour, traffic: traffic)
                    for plan in plans {
                        if let pose = Self.resolvedPose(of: plan, second: second, taxi: taxi), !still || !pose.flying { drawn.append(pose) }
                    }
                }
            }
            return drawn
        }

        /// Decision 1354: single taxi-conflict-aware pose sampler shared by
        /// `worked(second:traffic:still:)` and `aircraft(of:second:traffic:still:)`
        /// (which backs `FollowAircraft`).
        private static func resolvedPose(of plan: Planned, second: Double, taxi: Kept.TaxiSchedule?) -> Drawn? {
            guard abs(plan.flight.time - second) < 5_400 else { return nil }
            let visualSecond = taxi?.visualSecond(for: plan.flight.id, at: second) ?? second
            return pose(plan, second: visualSecond)
        }

        /// Decision 1354: resolves ground taxi and pushback conflicts once per
        /// `(field, centerHours, routesKey)` across `[centerHours - 1 ... centerHours + 1]`
        /// so flights crossing hour or midnight boundaries yield to each other
        /// without per-frame O(N²) recomputation.
        func taxiSchedule(of number: Int, centerHours: Int64, traffic: Traffic) -> Kept.TaxiSchedule {
            let key = Kept.Hour(field: number, hours: centerHours, routes: traffic.routesKey)
            return kept.taxiSchedule(key) {
                var flights: [AirportTaxiConflictResolver.Flight] = []
                var seen: Set<FlightID> = []
                for offset in Int64(-1)...1 {
                    let at = centerHours + offset
                    let flightDay = GameDate.floorDivide(at, 24)
                    let flightHour = Int(at - flightDay * 24)
                    for plan in plans(of: number, day: flightDay, hour: flightHour, traffic: traffic) {
                        guard seen.insert(plan.flight.id).inserted,
                              let flight = AirportTaxiConflictResolver.Flight(plan) else { continue }
                        flights.append(flight)
                    }
                }
                guard flights.count > 1 else {
                    let movements = flights.map { AirportTaxiConflictResolver.Movement(flight: $0, holds: []) }
                    return Kept.TaxiSchedule(schedule: .init(movements: movements, conflicts: [], diagnostics: []))
                }
                return Kept.TaxiSchedule(schedule: AirportTaxiConflictResolver.resolve(flights))
            }
        }

        /// The flights of field `number` whose runway time falls in hour
        /// `hour` of day `day`, laid; kept. They land the way their own
        /// day's season has it, and an hour laid before is not laid again
        /// with another day's `traffic` (review L19, P3-4).
        private func plans(of number: Int, day: Int64, hour: Int, traffic: Traffic) -> [Planned] {
            let field = fields[number]
            return kept.plans(.init(field: number, hours: day &* 24 &+ Int64(hour), routes: traffic.routesKey)) {
                let northEast = Self.landsNorthEast(day: day)
                return Self.flights(of: field, day: day, hour: hour, traffic: traffic, origin: sceneOrigin)
                    .compactMap { Self.plan($0, on: field, northEast: northEast) }
            }
        }

        /// How many hours' flights are kept now (a test's reading).
        var keptHours: Int { kept.hoursCount }

        /// How many taxi conflict batches have been resolved (a test's reading).
        var resolvedTaxiBatches: Int { kept.taxiResolutionsCount }

        /// How many resolved taxi schedules are kept now (a test's reading).
        var keptTaxiSchedules: Int { kept.taxiSchedulesCount }

        /// Decision 702: flight `id`'s aircraft at game second `second`,
        /// as ``aircraft(second:traffic:still:)`` draws it; `nil` before
        /// it is seen, after it has gone, with no traffic and with
        /// `still`.
        public func aircraft(of id: FlightID, second: Double, traffic: Traffic?, still: Bool = false) -> Drawn? {
            guard !still, let traffic else { return nil }
            let centerHours = Self.absoluteHour(at: second)
            if let leg = id.leg {
                // Decision 771: a route's flight, in the hour its runway
                // time falls in (or the next: a take-off waits for a
                // landing on its runway).
                guard let route = traffic.route(leg.route), let number = fields.firstIndex(where: { $0.airports.contains(leg.airport) }) else {
                    return nil
                }
                let hours = Int64((route.runwaySecond(of: leg, landing: id.landing) / 3_600).rounded(.down))
                for at in [hours, hours + 1] {
                    let flightDay = GameDate.floorDivide(at, 24)
                    let plans = plans(of: number, day: flightDay, hour: Int(at - flightDay * 24), traffic: traffic)
                    if let plan = plans.first(where: { $0.flight.id == id }) {
                        guard abs(plan.flight.time - second) < 5_400 else { return nil }
                        let taxi = taxiSchedule(of: number, centerHours: centerHours, traffic: traffic)
                        return Self.resolvedPose(of: plan, second: second, taxi: taxi)
                    }
                }
                return nil
            }
            guard let number = fields.firstIndex(where: { $0.seed == id.field }) else { return nil }
            let flightDay = GameDate.floorDivide(id.hours, 24)
            let plans = plans(of: number, day: flightDay, hour: Int(id.hours - flightDay * 24), traffic: traffic)
            guard let plan = plans.first(where: { $0.flight.id == id }), abs(plan.flight.time - second) < 5_400 else { return nil }
            let taxi = taxiSchedule(of: number, centerHours: centerHours, traffic: traffic)
            return Self.resolvedPose(of: plan, second: second, taxi: taxi)
        }

        /// Decision 702: the game's airport (its place in
        /// ``GameWorld/airports``) flight `id` lands at or leaves.
        public func airport(of id: FlightID) -> Int? {
            if let leg = id.leg { return leg.airport }
            return fields.first { $0.seed == id.field }?.airports.first
        }

        /// The aircraft added to `frame`, seen from `eye`, with `pack`'s
        /// models: whole close up, their far models from farther, a soft
        /// shadow under each, and close up the vehicles by a parked one.
        ///
        /// Decision 702: the aircraft of flight `following` (the camera's)
        /// is drawn whole whatever the others; and each moving aircraft
        /// within the glows' reach has its lamps (``Map3DAircraft/lamps(of:blink:)``,
        /// ``Map3DTrains/Frame/lamps``), flashing by `blink` (seconds of a
        /// clock that runs with the player's, not the game's); none with
        /// `lit` false (by day, when no glow is drawn).
        public func add(to frame: inout Map3DTrains.Frame, pack: Map3DModelPack, second: Double, traffic: Traffic?, eye: Map3DPoint,
                        reach: Float = 1, still: Bool = false, following: FlightID? = nil, blink: Double? = nil, lit: Bool = true) {
            guard !fields.isEmpty else { return }
            var models: [Kind: (near: Int, far: Int)] = [:]
            for kind in Kind.allCases {
                guard let near = pack.index(of: Map3DAircraft.name(kind)), let far = pack.index(of: Map3DAircraft.name(kind, far: true)) else { return }
                models[kind] = (near, far)
            }
            var seen: [(distance: Float, aircraft: Drawn)] = []
            for aircraft in aircraft(second: second, traffic: traffic, still: still) {
                let distance = (aircraft.ground + Map3DPoint(0, aircraft.height, 0) - eye).length
                let isFollowed = following != nil && aircraft.flight == following
                if isFollowed || distance < Map3DAircraft.farReach { seen.append((distance, aircraft)) }
            }
            seen.sort { $0.distance < $1.distance }
            let vehicles = Dictionary(uniqueKeysWithValues: Vehicle.allCases.compactMap { vehicle in
                pack.index(of: Map3DAircraft.name(vehicle)).map { (vehicle, $0) }
            })
            var whole = 0, far = 0
            for (distance, aircraft) in seen {
                if distance < Map3DAircraft.vehicleReach * reach, let stand = aircraft.stand {
                    for (vehicle, at, forward) in Map3DAircraft.vehicles(by: aircraft, stand: stand) {
                        guard let model = vehicles[vehicle] else { continue }
                        let foot = at + Map3DPoint(0, Map3DScene.Builder.Airfield.apronLift, 0)
                        frame.instances.append(.prop(model, at: foot, forward: forward, scale: 1, tint: 0xFFFFFF))
                    }
                }
                guard let pair = models[aircraft.kind] else { continue }
                let followed = following != nil && aircraft.flight == following
                let near = followed || distance < Map3DAircraft.nearReach * reach && whole < Map3DAircraft.mostNear
                if lit, aircraft.flying, distance < Map3DGlow.reach { frame.lamps += Map3DAircraft.lamps(of: aircraft, blink: blink) }
                if near {
                    whole += 1
                } else {
                    // The nearest first; one in the air is always drawn.
                    guard far < Map3DAircraft.mostFar || aircraft.height > 0 else { continue }
                    far += 1
                }
                frame.instances.append(Map3DAircraft.instance(near ? pair.near : pair.far, aircraft))
                // Its shadow: the fuselage's and the wings'.
                let size = Map3DAircraftStudies.dimensions(aircraft.kind)
                let darkness = 0.3 * max(0, 1 - aircraft.height / 120)
                guard darkness > 0.02, distance < Map3DAircraft.shadowReach else { continue }
                let lift = Map3DPoint(0, Map3DScene.Builder.Airfield.paintLift + 0.03, 0)
                for (length, width, ahead) in [(size.length, size.height * 0.35, Float(0)), (size.length * 0.16, size.wingspan, size.length * 0.03)] {
                    let centre = aircraft.ground + lift + aircraft.forward * ahead
                    frame.shadows.addShadow(inner: Map3DMesh.footprint(centre: centre, forward: aircraft.forward, length: length, width: width),
                                            outer: Map3DMesh.footprint(centre: centre, forward: aircraft.forward, length: length + 3, width: width + 3),
                                            darkness: darkness)
                }
            }
        }
    }

    /// The vehicles by parked `aircraft` at stand number `stand`, each
    /// where it stands and the way it points: a baggage train by the hold
    /// on the right, a fuel truck under a jet's left wing, stairs at the
    /// door of a jet no bridge reaches, a tug at the nose; which of them,
    /// by the stand's number.
    static func vehicles(by aircraft: Drawn, stand: Int) -> [(Vehicle, at: Map3DPoint, forward: Map3DPoint)] {
        let size = Map3DAircraftStudies.dimensions(aircraft.kind), forward = aircraft.forward
        let left = Map3DPoint(forward.z, 0, -forward.x), centre = aircraft.ground
        let jet = Map3DAircraftStudies.isJet(aircraft.kind)
        let body = size.height * 0.2
        let r = { (n: Int32) in map3DRandom(Int32(stand), 77, salt: n) }
        var made: [(Vehicle, at: Map3DPoint, forward: Map3DPoint)] = []
        if r(0) < 0.7 { made.append((.baggageCart, centre + forward * (size.length * 0.2) - left * (body + 5), forward)) }
        if jet, r(1) < 0.45 { made.append((.fuelTruck, centre - forward * (size.length * 0.08) + left * (size.wingspan * 0.3), forward)) }
        if jet, !aircraft.bridged { made.append((.boardingStairs, centre + forward * (size.length * 0.33) + left * (body + 5.5), left * -1)) }
        if r(2) < 0.3 { made.append((.tug, centre + forward * (size.length / 2 + 4.5), forward * -1)) }
        return made
    }

    /// Where `aircraft`'s model stands in the scene: its origin (on the
    /// ground under its middle, when its wheels are down) and its axes, x
    /// forward (its nose pitched up), y left, z up.
    static func axes(of aircraft: Drawn) -> (origin: Map3DPoint, x: Map3DPoint, y: Map3DPoint, z: Map3DPoint) {
        let level = aircraft.forward, cosine = cosf(aircraft.pitch), sine = sinf(aircraft.pitch)
        let x = Map3DPoint(level.x * cosine, sine, level.z * cosine)
        var y = Map3DPoint(level.z, 0, -level.x)
        // Decision 1954: leaning right brings its left side up.
        if aircraft.bank != 0 { y = y * cosf(aircraft.bank) + x.cross(y) * sinf(aircraft.bank) }
        return (aircraft.ground + Map3DPoint(0, aircraft.height + Map3DScene.Builder.Airfield.apronLift, 0), x, y, x.cross(y))
    }

    /// The instance of model `index` for `aircraft`: its wheels on the
    /// ground at its middle, its nose pitched up.
    static func instance(_ index: Int, _ aircraft: Drawn) -> Map3DInstance {
        let (foot, x, y, z) = axes(of: aircraft)
        let tint = liveries[aircraft.livery % liveries.count]
        func channel(_ shift: UInt32) -> Float { Float((tint >> shift) & 0xFF) / 255 }
        return Map3DInstance(model: index, transform: [x.x, x.y, x.z, 0, y.x, y.y, y.z, 0, z.x, z.y, z.z, 0, foot.x, foot.y, foot.z, 1],
                             stripe: (channel(0), channel(8), channel(16)))
    }
}

extension Map3DAircraft.Laid.Field {
    /// Lays the taxiways (`lines`, scene points): their points, joined
    /// where they come within 2 m; where they meet the runways, with the
    /// shortest way to each meeting from every point; each stand's point;
    /// and the stands the flights turn round at.
    ///
    /// Decision 702: a small field whose taxiways OpenStreetMap does not
    /// map (Lanyu, Green Island: an apron beside the runway) has its
    /// stands joined straight to the runway, each by the shortest way to
    /// the runway's middle line, and every stand takes flights: without
    /// them a landing was gone at the runway's end and a take-off came
    /// from nowhere.
    mutating func layTaxiways(_ lines: [[Map3DPoint]]) {
        lay(lines, joins: nil)
        guard links.isEmpty, stands.contains(where: { $0.room > 16 }), let runway = runways.first else { return }
        let along = Map3DPoint(runway.b.x - runway.a.x, 0, runway.b.z - runway.a.z) * (1 / runway.length)
        func foot(of point: Map3DPoint) -> (foot: Map3DPoint, off: Float) {
            let s = min(runway.length, max(0, Map3DPoint(point.x - runway.a.x, 0, point.z - runway.a.z).dot(along)))
            let foot = Map3DPoint(runway.a.x + along.x * s, runway.height(at: s), runway.a.z + along.z * s)
            return (foot, Map3DPoint(point.x - foot.x, 0, point.z - foot.z).length)
        }
        // Each stand's point: 30 m behind its nose (where it is pushed
        // back to), or its nose where that is on the runway; then the
        // way from the runway's middle line to it, its first 14 m square
        // to the runway.
        var joins: [Int: Map3DPoint] = [:], direct: [[Map3DPoint]] = []
        for (index, stand) in stands.enumerated() where stand.room > 16 {
            let behind = stand.nose - stand.forward * 30
            let point = foot(of: behind).off > 20 ? behind : stand.nose
            let (foot, off) = foot(of: point)
            // Off the runway, within a taxiway's length of it.
            guard off > 20, off < 400 else { continue }
            joins[index] = point
            direct.append([foot, foot + (point - foot) * (14 / off), point])
        }
        guard !direct.isEmpty else { return }
        lay(lines + direct, joins: joins)
    }

    /// `joins`: decision 702's points of the stands joined straight to the
    /// runway, by the stand's number (then every stand with a way takes
    /// flights); `nil` for a field with its own taxiways.
    private mutating func lay(_ lines: [[Map3DPoint]], joins: [Int: Map3DPoint]?) {
        let everyStandTurns = joins != nil
        var nodes: [Map3DPoint] = [], cells: [SIMD2<Int32>: [Int]] = [:]
        var edges: [[(to: Int, length: Float)]] = []
        func cell(_ p: Map3DPoint) -> SIMD2<Int32> { SIMD2(Int32((p.x / 4).rounded(.down)), Int32((p.z / 4).rounded(.down))) }
        func node(_ p: Map3DPoint) -> Int {
            let home = cell(p)
            for dx in Int32(-1)...1 {
                for dz in Int32(-1)...1 {
                    for index in cells[home &+ SIMD2(dx, dz)] ?? [] where Map3DPoint(nodes[index].x - p.x, 0, nodes[index].z - p.z).length < 2 {
                        return index
                    }
                }
            }
            nodes.append(p)
            edges.append([])
            cells[home, default: []].append(nodes.count - 1)
            return nodes.count - 1
        }
        for line in lines {
            var last: Int?
            for point in line {
                let index = node(point)
                if let last, last != index {
                    let length = Map3DPoint(nodes[index].x - nodes[last].x, 0, nodes[index].z - nodes[last].z).length
                    edges[last].append((index, length))
                    edges[index].append((last, length))
                }
                last = index
            }
        }
        guard !nodes.isEmpty else { return }
        // Each stand's point: on the taxiway nearest behind its tail,
        // within 150 m; a new point where that is along a stretch.
        var standNodes: [Int?] = []
        for (number, stand) in stands.enumerated() {
            let tail = joins?[number] ?? stand.nose - stand.forward * 55
            var best: (distance: Float, a: Int, b: Int, share: Float)?
            for a in edges.indices {
                for edge in edges[a] where a < edge.to && edge.length > 0 {
                    let p = nodes[a], q = nodes[edge.to]
                    let share = min(1, max(0, ((tail.x - p.x) * (q.x - p.x) + (tail.z - p.z) * (q.z - p.z)) / (edge.length * edge.length)))
                    let foot = p + (q - p) * share
                    let distance = Map3DPoint(foot.x - tail.x, 0, foot.z - tail.z).length
                    if distance < 150, best.map({ distance < $0.distance }) ?? true { best = (distance, a, edge.to, share) }
                }
            }
            guard let best else {
                standNodes.append(nil)
                continue
            }
            let length = Map3DPoint(nodes[best.b].x - nodes[best.a].x, 0, nodes[best.b].z - nodes[best.a].z).length
            if best.share * length < 3 {
                standNodes.append(best.a)
            } else if (1 - best.share) * length < 3 {
                standNodes.append(best.b)
            } else {
                // Cut the stretch in two at the point.
                let new = nodes.count
                nodes.append(nodes[best.a] + (nodes[best.b] - nodes[best.a]) * best.share)
                edges[best.a].removeAll { $0.to == best.b }
                edges[best.b].removeAll { $0.to == best.a }
                edges[best.a].append((new, best.share * length))
                edges[best.b].append((new, (1 - best.share) * length))
                edges.append([(best.a, best.share * length), (best.b, (1 - best.share) * length)])
                standNodes.append(new)
            }
        }
        self.nodes = nodes
        // A taxiway's point within 4 m of a runway's middle line meets it.
        var links: [Map3DAircraft.Laid.Link] = []
        for (number, runway) in runways.enumerated() {
            let along = Map3DPoint(runway.b.x - runway.a.x, 0, runway.b.z - runway.a.z) * (1 / runway.length)
            for (index, point) in nodes.enumerated() where edges[index].count > 0 {
                let off = Map3DPoint(point.x - runway.a.x, 0, point.z - runway.a.z)
                let s = off.dot(along)
                guard s > -30, s < runway.length + 30, (off - along * s).length < 4 else { continue }
                // Not a point of a taxiway that only runs along the runway.
                guard edges[index].contains(where: { edge in
                    let other = Map3DPoint(nodes[edge.to].x - runway.a.x, 0, nodes[edge.to].z - runway.a.z)
                    return (other - along * other.dot(along)).length > 12
                }) else { continue }
                links.append(.init(runway: number, node: index, along: s, next: Self.ways(to: index, edges: edges, off: runways, nodes: nodes)))
            }
        }
        self.links = links
        guard !links.isEmpty else { return }
        // A stand whose point has a way to a runway takes flights.
        var turning: [Int] = []
        for index in stands.indices {
            let reached = standNodes[index].flatMap { node in links.contains { $0.next[node] >= 0 || $0.node == node } ? node : nil }
            stands[index].node = reached
            let best = reached
            // A third of the stands take the flights; the others keep an
            // aircraft all day, most of them.
            if best != nil, stands[index].room > 16, everyStandTurns || map3DRandom(seed &+ 55, Int32(index)) < 0.35 { turning.append(index) }
        }
        // Given out by strides, so neighbours are not taken one after
        // another.
        let stride = turning.count > 2 ? (1...turning.count).first { $0 >= turning.count * 3 / 8 && Self.coprime($0, turning.count) } ?? 1 : 1
        rotation = turning.indices.map { turning[($0 * stride) % turning.count] }
    }

    static func coprime(_ a: Int, _ b: Int) -> Bool {
        var (a, b) = (a, b)
        while b != 0 { (a, b) = (b, a % b) }
        return a == 1
    }

    /// From every point, the next on the shortest way to point `target`
    /// (Dijkstra's); −1 where there is none. A way does not run along a
    /// runway: a step between two points on a runway's middle line counts
    /// ten times its length.
    static func ways(to target: Int, edges: [[(to: Int, length: Float)]], off runways: [Map3DAircraft.Laid.Runway], nodes: [Map3DPoint]) -> [Int32] {
        func onRunway(_ p: Map3DPoint) -> Bool {
            runways.contains { runway in
                let along = Map3DPoint(runway.b.x - runway.a.x, 0, runway.b.z - runway.a.z) * (1 / runway.length)
                let off = Map3DPoint(p.x - runway.a.x, 0, p.z - runway.a.z), s = off.dot(along)
                return s > -30 && s < runway.length + 30 && (off - along * s).length < 4
            }
        }
        let runwayPoint = nodes.map(onRunway)
        var distance = [Float](repeating: .infinity, count: edges.count), next = [Int32](repeating: -1, count: edges.count)
        var done = [Bool](repeating: false, count: edges.count)
        distance[target] = 0
        // A plain search for the nearest: an airfield has a thousand
        // points or so.
        var open: Set<Int> = [target]
        while let at = open.min(by: { distance[$0] < distance[$1] }) {
            open.remove(at)
            done[at] = true
            for edge in edges[at] where !done[edge.to] {
                let cost = edge.length * (runwayPoint[at] && runwayPoint[edge.to] ? 10 : 1)
                if distance[at] + cost < distance[edge.to] {
                    distance[edge.to] = distance[at] + cost
                    next[edge.to] = Int32(at)
                    open.insert(edge.to)
                }
            }
        }
        return next
    }

    /// The taxiways' points from point `node` to `link`'s, both ends in.
    func way(from node: Int, to link: Map3DAircraft.Laid.Link) -> [Map3DPoint] {
        var path = [nodes[node]], at = node, steps = 0
        while at != link.node, link.next.indices.contains(at), link.next[at] >= 0, steps < nodes.count {
            at = Int(link.next[at])
            path.append(nodes[at])
            steps += 1
        }
        return path
    }
}
