import Foundation
import GameCore

// Decision 259: the people, scooters and cars of the 3D map's streets,
// seen only close up. Where they walk and drive is worked out with the
// still scene (``Map3DStreetLife/Lane``, ``Map3DStreetLife/Spot``); where
// each one is at a moment is worked out every frame from the clock alone,
// each from its own seed, so nothing is kept and GameCore never knows of
// them. How many there are follows the game: a station's crowd its
// passengers (waiting, and those who passed through), a street's its
// town's people and jobs.
//
// The models are this project's own block figures, sized after the
// reference's street scene (`Railway/street_scene_reference_clean`
// `street-agents.glb`: a figure 1.48–1.88 m tall, walking at 0.98–1.5 m/s;
// `scene.js`'s vehicles at 86–100% of the lane's limit) and after this
// repository's 3D city view (`Web/CityView/src/world/traffic.js`, MIT: the
// sedan's and the van's proportions, lanes 3 m wide kept to the right in
// Taiwan, a road's speed from its limit).

/// A street model and its shape.
public enum Map3DStreetModel: String, CaseIterable, Sendable {
    /// A walker mid-stride, its legs and arms swung (the walkers swap
    /// between this and ``standing`` a step at a time).
    case walking
    /// A figure standing, or the other half of a stride.
    case standing
    /// A scooter (機車) with its rider.
    case scooter
    /// A scooter carrying two.
    case scooterPair
    /// A small saloon car.
    case car
    /// A van or a tall hatchback.
    case van
    /// A 12 m city bus: shares ``Map3DLowFloorBus/routeModel()`` in the
    /// instance's paint rather than storing a duplicate mesh.
    case bus
    /// Full-size front/middle-door low-floor bus, in warm white and blue.
    case lowFloorBus
    /// A three-axle high-deck touring coach, in off-white and warm red.
    case coachBus
    /// Rounded cab-over midibus, in warm white and teal.
    case midiBus
    /// The evening garbage truck (decision 437): drawn from the Meshy
    /// model the app bundles (``Map3DGarbageTruck``); this box-built one
    /// stands in where that file cannot be read.
    case garbageTruck
    /// The recycling truck that follows it, a flatbed with low rails.
    case recyclingTruck
    /// Decision 446: the 125 cc step-through and its rider, close up
    /// (``Map3DScooter``); farther, ``scooter``.
    case stepScooter
    /// The step-through carrying two; farther, ``scooterPair``.
    case stepScooterPair
    /// The battery-swap e-scooter and its rider.
    case electricScooter
    /// The step-through with a delivery box, and its rider.
    case deliveryScooter
    /// Decision 743: Hong Kong's three-axle double-decker
    /// (``Map3DHongKongVehicles``), in the instance's colour.
    case doubleDecker
    /// Hong Kong's minibus (小巴), cream, its roof the instance's red or
    /// green.
    case minibus
    /// Hong Kong's taxi, the instance's red, green or blue, its roof
    /// silver with a lit sign.
    case taxi
    /// Decision 787: the commuter standing, close up
    /// (``Map3DCommuterFigure``); farther, ``standing``.
    case commuterStanding
    /// The commuter mid-stride; farther, ``walking``.
    case commuterWalking
    /// Decision 838: a crossover SUV (``Map3DTaiwanCars``), in the
    /// instance's colour.
    case suv
    /// Decision 838: Taiwan's yellow taxi, a saloon with its lit roof sign.
    /// Decision 2313: Japan's and Finland's too, in their own paints
    /// (``Map3DTaxis``).
    case yellowTaxi
    /// Decision 1203: Japan's tall-box kei wagon (``Map3DJapanCars``),
    /// drawn in the instance's colour.
    case keiWagon
    /// Decision 1203: Japan's cab-over kei truck (``Map3DJapanCars``),
    /// drawn in white or silver.
    case keiTruck

    /// The model's name in ``Map3DModelPack``. `.bus` reuses the tintable
    /// low-floor route bus mesh so the pack carries no duplicate geometry.
    public var modelName: String {
        self == .bus ? Map3DLowFloorBus.routeModelName : "life-" + rawValue
    }

    /// Any of the full-size buses or the midibus.
    public var isBus: Bool {
        self == .bus || self == .lowFloorBus || self == .coachBus || self == .midiBus || self == .doubleDecker
    }

    /// Decision 743: the buses of Taiwan's streets (every bus but Hong
    /// Kong's double-decker).
    static var taiwanBuses: [Map3DStreetModel] { allCases.filter { $0.isBus && $0 != .doubleDecker } }

    /// Whether it is a figure on foot.
    public var isPerson: Bool { self == .walking || self == .standing || self == .commuterStanding || self == .commuterWalking }

    /// Decision 787: what is drawn of a figure close up: the commuter
    /// (``Map3DCommuterFigure``); anything else itself.
    var closeUp: Map3DStreetModel {
        switch self {
        case .standing: .commuterStanding
        case .walking: .commuterWalking
        default: self
        }
    }

    /// Its model, in the pack's space (+x the front, +y the left, +z up,
    /// its foot or wheels at the origin). Where the colour's alpha is 0
    /// (a figure's top, a vehicle's paint) the instance's colour shows.
    func model() -> Map3DModelPack.Model {
        var mesh = Map3DMesh()
        // Built in the scene's axes: x the front, y up, −z the left.
        func box(_ x: Float, _ y: Float, _ z: Float, _ length: Float, _ width: Float, _ height: Float, _ colour: UInt32) {
            mesh.addBox(base: Map3DPoint(x, y, z), forward: Map3DPoint(1, 0, 0), length: length, width: width, height: height, top: colour,
                        side: colour)
        }
        func glowing(_ build: () -> Void) {
            let first = mesh.vertices.count
            build()
            mesh.makeGlowing(from: first)
        }
        let tinted = Map3DColor.rgb(0xFFFFFF) & 0x00FF_FFFF
        // Decision 1037: the riding scooters near and far are the
        // studio's; those built below stand in where its meshes cannot be
        // read.
        if let studio = Map3DScooterModels.model(self) { return studio }
        switch self {
        case .commuterStanding, .commuterWalking:
            // Decision 787: the commuter; the block figure, renamed, where
            // its mesh does not decode.
            if let figure = Map3DCommuterFigure.model(self) { return figure }
            let block = (self == .commuterWalking ? Map3DStreetModel.walking : .standing).model()
            return Map3DModelPack.Model(name: modelName, vertices: block.vertices, minimum: block.minimum, maximum: block.maximum)
        case .lowFloorBus: return Map3DLowFloorBus.model()
        case .coachBus: return Map3DCoachBus.model()
        case .midiBus: return Map3DMidiBus.model()
        case .stepScooter, .stepScooterPair, .electricScooter, .deliveryScooter:
            // Decision 446: Taipei's scooters, a top case on the lone
            // step-through, the rider in front and, on the pair, the one
            // behind.
            let kind: Map3DScooter.Kind = self == .electricScooter ? .electric : self == .deliveryScooter ? .delivery : .step
            Map3DScooter.addBody(&mesh, kind: kind, paint: tinted, topCase: self == .stepScooter)
            Self.addRider(to: &mesh, at: -0.2, shirt: Self.riderShirt, helmet: Self.helmets[1], reach: true)
            if self == .stepScooterPair {
                Self.addRider(to: &mesh, at: -0.62, shirt: Self.pillionShirt, helmet: Self.helmets[0], reach: false)
            }
        case .walking, .standing:
            // A block figure 1.68 m tall: legs, a body and sleeves in the
            // instance's colour, a head and its hair.
            let swing: Float = self == .walking ? 0.13 : 0
            for side: Float in [-1, 1] {
                box(swing * side, 0, side * 0.09, 0.15, 0.14, 0.8, Self.trousers)
                box(-swing * side * 0.8, 0.86, side * 0.25, 0.12, 0.1, 0.52, tinted)
            }
            box(0, 0.8, 0, 0.24, 0.4, 0.58, tinted)
            box(0, 1.38, 0, 0.24, 0.24, 0.22, Self.skin)
            box(-0.01, 1.56, 0, 0.27, 0.27, 0.11, Self.hair)
        case .scooter, .scooterPair:
            // The scooter, 1.8 m long, painted in the instance's colour.
            for x: Float in [-0.6, 0.62] { box(x, 0, 0, 0.46, 0.13, 0.46, Self.tyre) }
            box(0.02, 0.2, 0, 1.0, 0.44, 0.22, tinted)
            box(-0.38, 0.38, 0, 0.72, 0.46, 0.36, tinted)
            box(0.46, 0.26, 0, 0.2, 0.5, 0.66, tinted)
            box(-0.36, 0.74, 0, 0.66, 0.38, 0.08, Self.seat)
            box(0.5, 0.96, 0, 0.08, 0.68, 0.06, Self.steel)
            glowing { box(0.57, 0.86, 0, 0.06, 0.2, 0.1, Self.headlamp) }
            glowing { box(-0.75, 0.5, 0, 0.04, 0.24, 0.08, Self.tailLamp) }
            // The rider, seated, hands on the bars, in a helmet.
            Self.addRider(to: &mesh, at: -0.2, shirt: Self.riderShirt, helmet: Self.helmets[1], reach: true)
            if self == .scooterPair {
                Self.addRider(to: &mesh, at: -0.62, shirt: Self.pillionShirt, helmet: Self.helmets[0], reach: false)
            }
        case .car, .van, .suv, .yellowTaxi:
            // Decision 838 / 1084: Taiwan's saloon, van, SUV and yellow
            // taxi, decoded from their palette-indexed Swift meshes.
            return Map3DTaiwanCars.model(self)
        case .keiWagon, .keiTruck:
            // Decision 1203: Japan's studio-modelled kei wagon and kei truck.
            return Map3DJapanCars.model(self)
        case .bus:
            // The city's own buses in their paints: the game's low-floor
            // bus with its stripes in the instance's colour, in place of
            // the Meshy model of decision 317 (317's later note of
            // 2026-11-29).
            let bus = Map3DLowFloorBus.routeModel()
            return Map3DModelPack.Model(name: modelName, vertices: bus.vertices, minimum: bus.minimum, maximum: bus.maximum)
        case .doubleDecker, .minibus, .taxi:
            // Decision 743 / 1084: Hong Kong's double-decker, minibus and
            // taxi, decoded from their palette-indexed Swift meshes.
            return Map3DHongKongVehicles.model(self)
        case .garbageTruck, .recyclingTruck:
            // Decision 908 / 1084: Taiwan's evening garbage and recycling
            // trucks, decoded from their palette-indexed Swift meshes.
            return Map3DGarbageTruck.model(self)
        }
        return Map3DModelPack.Model.flat(named: modelName, from: mesh)
    }

    /// A seated rider whose seat is at `x`: legs on the floorboard, the
    /// body, arms to the bars when `reach`, the helmeted head.
    static func addRider(to mesh: inout Map3DMesh, at x: Float, shirt: UInt32, helmet: UInt32, reach: Bool) {
        func box(_ x: Float, _ y: Float, _ z: Float, _ length: Float, _ width: Float, _ height: Float, _ colour: UInt32) {
            mesh.addBox(base: Map3DPoint(x, y, z), forward: Map3DPoint(1, 0, 0), length: length, width: width, height: height, top: colour,
                        side: colour)
        }
        box(x + 0.22, 0.78, 0, 0.44, 0.34, 0.15, trousers)
        box(x + 0.42, 0.32, 0, 0.14, 0.3, 0.48, trousers)
        box(x - 0.04, 0.86, 0, 0.26, 0.38, 0.54, shirt)
        if reach {
            for z: Float in [-1, 1] { box(x + 0.32, 1.18, z * 0.21, 0.56, 0.1, 0.1, shirt) }
        }
        box(x - 0.02, 1.38, 0, 0.24, 0.24, 0.2, skin)
        box(x - 0.03, 1.5, 0, 0.32, 0.32, 0.18, helmet)
    }

    static let trousers = Map3DColor.rgb(0x3E4A66)
    static let skin = Map3DColor.rgb(0xEDC4A0)
    static let hair = Map3DColor.rgb(0x2C2A30)
    static let tyre = Map3DColor.rgb(0x2B2E34)
    static let seat = Map3DColor.rgb(0x33363D)
    static let steel = Map3DColor.rgb(0x9AA0A8)
    static let trim = Map3DColor.rgb(0x41464F)
    static let glass = Map3DColor.rgb(0x26313D)
    static let headlamp = Map3DTrainStyle.headlamp
    static let tailLamp = Map3DColor.rgb(0xE0402F)
    static let riderShirt = Map3DColor.rgb(0x2F6DB5)
    static let pillionShirt = Map3DColor.rgb(0xE8574A)
    /// The helmets: the app's warm yellow and white.
    static let helmets = [Map3DColor.rgb(0xFFC86B), Map3DColor.rgb(0xF2F2EE)]
}

/// How much street life a device draws (decision 259; trimmed in decision
/// 1208 to reserve GPU/CPU/thermal headroom for 3D real-world models): the
/// most figures and vehicles in a frame, the nearest first.
public enum Map3DStreetDetail: Int, CaseIterable, Comparable, Sendable {
    case off, reduced, full

    public var people: Int {
        switch self {
        case .off: 0
        case .reduced: 300
        case .full: 700
        }
    }

    public var vehicles: Int {
        switch self {
        case .off: 0
        case .reduced: 90
        case .full: 180
        }
    }

    /// One step less, when a device cannot hold its frame rate.
    public var lowered: Map3DStreetDetail { Map3DStreetDetail(rawValue: max(rawValue - 1, 0)) ?? .off }

    /// What a device whose GPU is of Apple family `family` (Metal's
    /// `MTLGPUFamily.apple1`… as a number) draws to begin with: everything
    /// from the A15 (family 8, iPhone 13) on, less on the A12–A14, nothing
    /// older.
    public static func forGPUFamily(_ family: Int) -> Map3DStreetDetail {
        family >= 8 ? .full : family >= 5 ? .reduced : .off
    }

    public static func < (a: Map3DStreetDetail, b: Map3DStreetDetail) -> Bool { a.rawValue < b.rawValue }
}

/// Where the 3D map's people walk and its vehicles drive (decision 259),
/// made with the still scene, and the figures and vehicles of a frame.
public struct Map3DStreetLife: Sendable {
    /// A line along the ground in scene metres, with the way to its right
    /// at each point and how far along each point is.
    public struct Path: Sendable {
        public let points: [Map3DPoint]
        let rights: [Map3DPoint]
        let distances: [Float]
        public var length: Float { distances.last ?? 0 }
        let minimum: (x: Float, z: Float)
        let maximum: (x: Float, z: Float)

        /// `points` (at least two, a metre or more long), or `nil`.
        public init?(_ points: [Map3DPoint]) {
            var kept: [Map3DPoint] = []
            for point in points where kept.last.map({ ($0 - point).length > 0.05 }) ?? true { kept.append(point) }
            guard kept.count >= 2 else { return nil }
            var distances: [Float] = [0]
            for index in 1..<kept.count {
                let a = kept[index - 1], b = kept[index]
                distances.append(distances[index - 1] + Map3DPoint(b.x - a.x, 0, b.z - a.z).length)
            }
            guard let total = distances.last, total >= 1 else { return nil }
            self.points = kept
            self.distances = distances
            rights = Map3DMesh.acrossDirections(kept)
            minimum = (kept.map(\.x).min() ?? 0, kept.map(\.z).min() ?? 0)
            maximum = (kept.map(\.x).max() ?? 0, kept.map(\.z).max() ?? 0)
        }

        /// The point `distance` along, the level way along there and the
        /// way to its right.
        public func at(_ distance: Float) -> (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint) {
            let d = min(max(distance, 0), length)
            var low = 0, high = distances.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if distances[middle] <= d { low = middle } else { high = middle }
            }
            let a = points[low], b = points[high]
            let span = distances[high] - distances[low]
            let t = span > 0 ? (d - distances[low]) / span : 0
            let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized ?? Map3DPoint(1, 0, 0)
            let right = Map3DPoint(-along.z, 0, along.x)
            return (a + (b - a) * t, along, right)
        }

        /// This path moved `offset` metres to its right (left when less
        /// than 0), each point along its own way to the right.
        func shifted(_ offset: Float) -> Path? {
            Path(zip(points, rights).map { $0 + $1 * offset })
        }

        /// How far it is, on the level, from point `p`, at most: the
        /// distance to its bounding box.
        func boxDistance(to p: Map3DPoint) -> Float {
            let dx = max(minimum.x - p.x, 0, p.x - maximum.x), dz = max(minimum.z - p.z, 0, p.z - maximum.z)
            return (dx * dx + dz * dz).squareRoot()
        }
    }

    /// A road's vehicles: its middle line, both ways or one, how fast and
    /// how many.
    public struct Lane: Sendable {
        public var path: Path
        /// Decision 941 (later): its path on the road as laid, when a
        /// level crossing laid after it lifts `path` over its deck.
        var ground: Path?
        /// Half the carriageway's width, metres.
        public let half: Float
        public let twoWay: Bool
        /// Metres a second, every vehicle on it alike, so none run into
        /// one another.
        public let speed: Float
        /// Vehicles each way every 100 m.
        public let perHundred: Float
        /// Whether scooters may use it (not on a motorway).
        public let scooters: Bool
        let seed: (Int32, Int32)
        /// Whether city buses run on it (a main road's).
        public var buses = false
        /// Whether the evening garbage truck collects along it (a town
        /// street's, decision 437).
        public var collects = false
        /// Decision 920's later note: a one-way city street (not a ramp
        /// or the motorway), its traffic only along its way, where a city
        /// bus may still go.
        public var oneWayStreet = false
        /// BUS-ON-ROAD-HEIGHT: a lane of a road no bus route takes
        /// (``BusRoadNetwork/takes(_:)``: a freeway's, an expressway's),
        /// which no route's bus is put on (``Map3DBuses/RoadIndex``).
        public var offBusRoads = false
        /// Decision 1037: whether its middle is in Taipei City, where
        /// fewer of its vehicles are scooters (``Map3DStreetScooters``).
        public var taipei = false
        /// Decision 2336: whether it is in Kyushu, and whether it is one of
        /// Finland's summer months, when a few motorcycles are out
        /// (``Map3DTrafficArea``).
        public var kyushu = false
        public var summer = false
        /// Decision 596: where its traffic stops for the signals.
        public var stops: [Stop] = []
        /// Decision 596: its vehicles' trips each way it has stops,
        /// worked out with the scene (``Map3DStreetLife/schedules(of:)``).
        var schedules: [Map3DStreetStops.Schedule] = []
    }

    /// Where people gather or walk.
    public struct Spot: Sendable {
        public enum Kind: Sendable {
            /// On a platform, waiting for the train: as many as are waiting.
            case platform
            /// Outside a station: as many as its passengers in a day.
            case stationFront
            /// Along a row of shops (the arcade, 騎樓).
            case shops
            /// A temple's forecourt.
            case temple
            /// A street's pavement.
            case sidewalk

            /// Whether fewer are out at night (not at a station or a
            /// temple, which stay busy).
            var thinsAtNight: Bool {
                switch self {
                case .platform, .stationFront, .temple: false
                case .shops, .sidewalk: true
                }
            }

            /// The share of its people standing still, the rest walking up
            /// and down.
            var standing: Float {
                switch self {
                case .platform: 0.85
                case .temple: 0.45
                case .stationFront: 0.3
                case .shops: 0.35
                case .sidewalk: 0
                }
            }
        }

        public let kind: Kind
        public var path: Path
        /// Decision 941 (later): its path as laid, when a level crossing
        /// laid after it lifts `path` over its deck.
        var ground: Path?
        /// How far either side of its line its people stand, metres.
        public let width: Float
        /// Its people, for a spot that is not a station's (those follow its
        /// passengers, ``Activity``).
        public let people: Int
        public let station: StationID?
        let seed: (Int32, Int32)
        /// Decision 596: where a pavement's walkers cross roads at signals.
        public var crossings: [Crossing] = []
        /// Decision 596: where its walkers wait for them, there and back.
        var route: Map3DStreetStops.Route?
        /// Decision 596: each walker's trip on `route`, by its number
        /// (``Map3DStreetLife/walks(on:)``).
        var walks: [Map3DStreetStops.Walk] = []
    }

    public internal(set) var lanes: [Lane] = []
    public internal(set) var spots: [Spot] = []
    /// Decision 732: whose streets they are: Hong Kong's traffic keeps
    /// to the left.
    public internal(set) var region: Map3DStreetRegion = .taiwan

    /// Decision 2313: how dense its traffic is (``at(density:)``).
    public internal(set) var density: Map3DTrafficDensity = .normal

    public init() {}

    /// Decision 2313: the same streets with their traffic `density`, the
    /// vehicles' trips past the signals worked out again for it. Made when
    /// the density changes, not every frame.
    public func at(density: Map3DTrafficDensity) -> Map3DStreetLife {
        guard density != self.density else { return self }
        var life = self
        life.density = density
        for index in lanes.indices where !lanes[index].stops.isEmpty {
            life.lanes[index].schedules = Self.schedules(of: lanes[index], region: region, density: density)
        }
        return life
    }

    // MARK: How many

    /// `cap` times one less e to the minus `amount` over `per`: none for
    /// nothing, rising quickly at first and never past `cap`, so a busy
    /// station shows busier without filling the screen.
    static func shown(_ amount: Double, per: Double, cap: Int) -> Int {
        guard amount > 0, per > 0 else { return 0 }
        return Int((Double(cap) * (1 - exp(-amount / per))).rounded())
    }

    /// The figures waiting on one of a station's `platforms` platforms
    /// when `waiting` people wait there.
    public static func platformCrowd(waiting: Int64, platforms: Int) -> Int {
        shown(Double(waiting) / Double(max(platforms, 1)), per: 150, cap: 36)
    }

    /// The figures outside a station `trips` people passed through in a
    /// day: a few at any station, up to 60 at a busy one.
    public static func frontCrowd(trips: Int64) -> Int {
        2 + shown(Double(trips), per: 6_000, cap: 58)
    }

    /// How lively a street is, 0–1, with `residentsAndJobs` people living
    /// and working in the nine 64 m cells round it.
    public static func townLevel(_ residentsAndJobs: Int64) -> Float {
        Float(1 - exp(-Double(max(residentsAndJobs, 0)) / 2_400))
    }

    /// The crowds at the stations now: on each platform and outside each
    /// station, by station.
    public struct Activity: Sendable {
        public var platform: [StationID: Int] = [:]
        public var front: [StationID: Int] = [:]
        /// Decision 1037: the game's hour and day, who is out by.
        public var clock: Map3DPedestrian.Clock = .morning

        public init() {}

        /// From `world`'s stations with platforms: those waiting, and the
        /// most who passed through in a day of yesterday and today so far.
        public init(world: GameWorld) {
            var platforms: [StationID: Int] = [:]
            for platform in world.network.platforms { platforms[platform.station, default: 0] += 1 }
            let seconds = world.clock.now.seconds, day = GameTime.secondsPerDay
            let today = seconds >= 0 ? seconds / day : -((-seconds + day - 1) / day)
            clock = Map3DPedestrian.Clock(minute: Int((seconds - today * day) / 60),
                                          restDay: StationDemand.isWeekend(day: today) || world.holiday(onDay: today) != nil)
            for (station, count) in platforms {
                let waiting = world.waitingPassengers(at: station).reduce(Int64(0)) { $0 + $1.count }
                let yesterday = world.stationFlow(station, onDay: today - 1)?.people ?? 0
                let sofar = world.stationFlow(station, onDay: today)?.people ?? 0
                platform[station] = Map3DStreetLife.platformCrowd(waiting: waiting, platforms: count)
                front[station] = Map3DStreetLife.frontCrowd(trips: max(yesterday, sofar))
            }
        }
    }

    // MARK: A frame

    /// BUS-ON-ROAD-HEIGHT: how far a road's bed may leave the straight
    /// between two points of a lane before a point is laid between them,
    /// metres.
    static let laneBend: Float = 0.03

    /// Within this camera distance, metres, people are drawn; within
    /// ``vehiclesFrom``, vehicles. Farther, none: a figure would be a dot.
    public static let peopleFrom: Float = 500
    public static let vehiclesFrom: Float = 1_300

    /// How far round the camera's target figures and vehicles are drawn
    /// at a camera distance, metres; they shrink away over the last
    /// ``fadeShare`` of it.
    static func peopleReach(_ distance: Float) -> Float { 120 + distance * 0.7 }
    static func vehiclesReach(_ distance: Float) -> Float { 200 + distance * 0.8 }
    static let fadeShare: Float = 0.15

    /// The models' places in ``Map3DModelPack/standard``.
    /// Decision 820: from ``Map3DModelCatalog``, not waiting for the pack.
    static let models: [Map3DStreetModel: Int] = Dictionary(uniqueKeysWithValues: Map3DStreetModel.allCases.compactMap { model in
        Map3DModelCatalog.standard.index(of: model.modelName).map { (model, $0) }
    })

    /// Decision 918: the five more close-up people's places in
    /// ``Map3DModelPack/standard``, by their names; decision 1037: and the
    /// second batch's nine.
    static let pedestrianModels: [String: Int] = Dictionary(uniqueKeysWithValues: Map3DPedestrian.names.compactMap { name -> (String, Int)? in
        Map3DModelCatalog.standard.index(of: name).map { (name, $0) }
    })

    /// Decision 1037: the triangles of each close-up figure's model (the
    /// commuter's and the other people's), by its place in the pack, so a
    /// frame's close-up people cost no more than before
    /// (``Map3DCommuterFigure/mostCloseUpTriangles(of:)``).
    static let closeUpTriangles: [Int: Int] = {
        var triangles: [Int: Int] = [:]
        for model in Map3DCommuterFigure.models {
            if let index = models[model] { triangles[index] = model.model().triangleCount }
        }
        for kind in Map3DPedestrian.Kind.allCases {
            for walking in kind == .jogger ? [false] : [false, true] {
                if let index = pedestrianModels[Map3DPedestrian.name(kind, walking: walking)],
                   let model = Map3DPedestrian.model(kind, walking: walking) { triangles[index] = model.triangleCount }
            }
        }
        return triangles
    }()

    /// The figures' tops: bright and many, as a busy Taiwanese street's.
    public static let shirts: [UInt32] = [0xE8574A, 0x3B7DD8, 0x12A08F, 0xFFC86B, 0xF2F2EE, 0x8E6CC9, 0xF29BB0, 0x6FA85A, 0x2E3550, 0xF08A3C]
        .map(Map3DColor.rgb)
    /// The cars' paint: white and silver most, then red, dark, blue and the
    /// taxis' yellow.
    public static let carPaints: [UInt32] = [0xF2F3F1, 0xF2F3F1, 0xC3C8CF, 0xC3C8CF, 0xD9473F, 0x3A4150, 0x3B6FB6, 0xF2C230]
        .map(Map3DColor.rgb)
    /// The buses' paint: the reference's street scene's (HANDOFF §4.3:
    /// teal, blue, white, green), the colours of Taiwan's city buses.
    public static let busPaints: [UInt32] = [0x3E8C8C, 0x4E78A8, 0xF2F2F0, 0x5E9A78].map(Map3DColor.rgb)
    /// No place's buses are drawn for more of its roads' places than this
    /// (decision 2336: ``Map3DTrafficMix/busDraw(scooters:beside:)``, one
    /// vehicle in twenty everywhere before); at most ``mostBuses`` are drawn
    /// (the model's budget,
    /// `docs/research/MESHY_TRIAL_MODEL_SPEC_2026-10-17.md`).
    public static let busShare: Float = 0.07
    public static let mostBuses = 30
    /// A bus takes a place only where the vehicles are this far apart, so
    /// that, with each one's start drawn up to 0.4 of it early, the car
    /// next to it never reaches it; and never right behind another bus
    /// (the place before it, round the lane), so that two buses are at
    /// least 1.6 of it apart, more than the longest bus
    /// (``Map3DCoachBus``).
    static let busSpacing: Float = 17

    /// The scooters' paint; decision 446: as many of each as on Taipei's
    /// streets (``Map3DScooter/paints``).
    public static let scooterPaints: [UInt32] = Map3DScooter.paints

    /// A frame's figures and vehicles, and how many of each.
    public struct Frame: Sendable {
        public var instances: [Map3DInstance] = []
        /// Decision 1666: Wave B1 special, logistics, heavy and far-LOD
        /// passenger vehicles drawn via dedicated lazy prototype buffers
        /// (``Map3DStreetVehiclesWaveB1/prototypes``).
        public var waveB1Vehicles: [Map3DInstance] = []
        public var people = 0
        /// Decision 787: of the people, those drawn as the commuter.
        public var closeUps = 0
        /// Decision 1037: the close-up people's triangles.
        public var closeUpTriangles = 0
        public var vehicles = 0
        /// Of the vehicles, the buses.
        public var buses = 0
        /// Total road vehicles drawn in this frame, including Wave B1 prototypes.
        public var totalVehicles: Int { vehicles + waveB1Vehicles.count }
    }

    /// The figures and vehicles at `time` (seconds of any clock) round
    /// `target` seen from `distance` away, at most `detail`'s, the nearest
    /// spots and roads first. When `still` (Reduce Motion) nobody moves:
    /// everyone stands where they would be at the clock's start. With the
    /// city's `lights` on (``Map3DLighting/lights``, 0–1), the streets and
    /// shops have up to half their people.
    /// Decision 400, 10i-6: the player's route `buses` come first, counted
    /// with the vehicles and the buses, and the road's own vehicles give
    /// way where one stands. Decision 417: at most `limits` (what the
    /// budget leaves, ``Map3DMotionBudget/limits(routeBuses:)``) when given,
    /// else `detail`'s with ``mostBuses``.
    /// Decision 596: with `signals` (the game second, while the signals
    /// change: ``Map3DSignalTiming/Clock/changes``) the vehicles and the
    /// pavements' walkers go by it, the vehicles waiting at red and amber
    /// and the walkers while the little green man is red or flashing;
    /// without it (or `still`) as before, by `time`.
    public func frame(target: Map3DPoint, distance: Float, time: Double, still: Bool = false, lights: Float = 0, detail: Map3DStreetDetail,
                      activity: Activity, buses: Map3DBuses.Frame = .init(), limits: Map3DStreetLimits? = nil, signals: Double? = nil,
                      useFarPassengerLOD: Bool = false) -> Frame {
        var frame = Frame()
        frame.instances = buses.instances
        frame.vehicles = buses.instances.count
        frame.buses = buses.instances.count
        // Decision 580 (續): the player's buses given are drawn even with
        // the streets off (then only the bus the camera follows).
        guard detail != .off, Self.models.count == Map3DStreetModel.allCases.count else { return frame }
        let most = limits ?? Map3DStreetLimits(detail)
        let clock = still ? 0 : time
        let signals = still ? nil : signals
        if distance <= Self.peopleFrom {
            let reach = Self.peopleReach(distance)
            let near = spots.indices.compactMap { index -> (Int, Float)? in
                let away = spots[index].path.boxDistance(to: target)
                return away < reach ? (index, away) : nil
            }.sorted { $0.1 < $1.1 }
            for (index, _) in near where frame.people < most.people {
                addPeople(of: spots[index], to: &frame, target: target, reach: reach, time: clock, still: still, lights: lights,
                          budget: most.people, activity: activity, signals: signals, eye: distance,
                          closeUps: Map3DCommuterFigure.mostCloseUp(of: most.people),
                          closeUpTriangles: Map3DCommuterFigure.mostCloseUpTriangles(of: most.people))
            }
        }
        if distance <= Self.vehiclesFrom {
            let reach = Self.vehiclesReach(distance)
            let near = lanes.indices.compactMap { index -> (Int, Float)? in
                let away = lanes[index].path.boxDistance(to: target)
                return away < reach ? (index, away) : nil
            }.sorted { $0.1 < $1.1 }
            for (index, _) in near where frame.totalVehicles < most.vehicles {
                addVehicles(of: lanes[index], to: &frame, target: target, reach: reach, time: clock, budget: most.vehicles,
                            mostBuses: most.buses, clearOf: buses.clear, eye: distance, signals: signals,
                            useFarPassengerLOD: useFarPassengerLOD)
            }
        }
        return frame
    }

    /// How big something `away` metres from the target is drawn when
    /// things are drawn within `reach`: whole, shrinking to nothing over
    /// the last ``fadeShare``.
    static func fade(_ away: Float, reach: Float) -> Float {
        min(max((reach - away) / (reach * fadeShare), 0), 1)
    }

    private func addPeople(of spot: Spot, to frame: inout Frame, target: Map3DPoint, reach: Float, time: Double, still: Bool, lights: Float,
                           budget: Int, activity: Activity, signals: Double? = nil, eye: Float = 0, closeUps: Int = 0,
                           closeUpTriangles: Int = 0) {
        var count: Int
        switch spot.kind {
        case .platform: count = spot.station.flatMap { activity.platform[$0] } ?? 0
        case .stationFront: count = spot.station.flatMap { activity.front[$0] } ?? 0
        default: count = spot.people
        }
        if spot.kind.thinsAtNight { count = Int((Float(count) * (1 - 0.5 * min(max(lights, 0), 1))).rounded()) }
        let length = spot.path.length
        for index in 0..<count where frame.people < budget {
            let r = { (salt: Int32) in map3DRandom(spot.seed.0 &+ Int32(index), spot.seed.1, salt: salt) }
            let scale = 0.88 + 0.24 * r(3)
            let tint = Self.shirts[min(Int(r(4) * Float(Self.shirts.count)), Self.shirts.count - 1)]
            let across = (r(2) * 2 - 1) * spot.width
            let at: Float, facing: Map3DPoint, model: Map3DStreetModel
            if r(1) < spot.kind.standing {
                at = r(5) * length
                let place = spot.path.at(at)
                // Turned some way, more often across the line (to a train,
                // a shop window, the temple) than along it.
                let turn = (r(6) - 0.5) * Float.pi * 1.2
                let base = r(7) < 0.5 ? place.right : -place.right
                facing = base * cosf(turn) + place.along * sinf(turn)
                model = .standing
            } else if let second = signals, index < spot.walks.count {
                // Decision 596: waiting at the crossings while the little
                // green man is not lit (the trip worked out with the scene).
                let walk = spot.walks[index], phase = walk.phase
                let into = Map3DStreetStops.Lane.wrapped(second - phase, walk.lap)
                let place = walk.place(at: into, phase: phase)
                let outward = place.at < Double(length)
                at = Float(outward ? place.at : 2 * Double(length) - place.at)
                let along = spot.path.at(at).along
                facing = outward ? along : -along
                // The legs by the real clock, so that they do not flicker
                // when the game runs fast.
                let step = Int((time * walk.pace / (0.72 * Double(scale))).rounded(.down))
                model = place.walking && !step.isMultiple(of: 2) ? .walking : .standing
            } else {
                // Up and down the line at its own pace.
                let pace = Double(0.98 + 0.52 * r(6))
                let travelled = Double(r(5)) * 2 * Double(length) + pace * (signals ?? time)
                let lap = travelled.truncatingRemainder(dividingBy: 2 * Double(length))
                let outward = lap < Double(length)
                at = Float(outward ? lap : 2 * Double(length) - lap)
                let along = spot.path.at(at).along
                facing = outward ? along : -along
                // Decision 596: by the game's clock, the legs by the real one.
                let step = Int(((signals == nil ? travelled : pace * time) / (0.72 * Double(scale))).rounded(.down))
                model = still || step.isMultiple(of: 2) ? .standing : .walking
            }
            let place = spot.path.at(at)
            let foot = place.point + place.right * across
            let away = Map3DPoint(foot.x - target.x, 0, foot.z - target.z).length
            let size = Self.fade(away, reach: reach)
            // Decision 787: the commuter within its reach of the eye, the
            // nearest first, as many as the frame allows; the block farther.
            guard size > 0, var index = Self.models[model] else { continue }
            if frame.closeUps < closeUps, (eye * eye + away * away).squareRoot() < Map3DCommuterFigure.detailReach,
               var near = Self.models[model.closeUp] {
                // Decision 918: close up, one of the people, the same one
                // every frame; decision 1037: by the place's table, the
                // hour and the day, while the frame's close-up triangles
                // stay within what the six cost (the block beyond them).
                let slot = Int(min(max(r(12), 0), 0.999_999) * Float(Map3DPedestrian.slots))
                if let kind = Map3DPedestrian.kind(slot: slot, at: spot.kind, clock: activity.clock, region: region),
                   let other = Self.pedestrianModels[Map3DPedestrian.name(kind, walking: model == .walking)] {
                    near = other
                }
                let triangles = Self.closeUpTriangles[near] ?? 0
                if frame.closeUpTriangles + triangles <= closeUpTriangles {
                    index = near
                    frame.closeUps += 1
                    frame.closeUpTriangles += triangles
                }
            }
            var person = Map3DInstance.prop(index, at: foot, forward: facing, scale: scale * size, tint: tint)
            person.materialFlags = [.protectSkinHair]
            person.paint = Map3DPedestrian.outfitSlot(pick: r(13))
            frame.instances.append(person)
            frame.people += 1
        }
    }

    private func addVehicles(of lane: Lane, to frame: inout Frame, target: Map3DPoint, reach: Float, time: Double, budget: Int,
                             mostBuses: Int = Self.mostBuses, clearOf buses: [(point: Map3DPoint, along: Map3DPoint)] = [], eye: Float = 0,
                             signals: Double? = nil, useFarPassengerLOD: Bool = false) {
        // Decision 400, 10i-6: only the player's buses near this road.
        let buses = buses.filter { lane.path.boxDistance(to: $0.point) < Self.busClearance.along + lane.half }
        let length = lane.path.length
        guard let (count, spacing, besides) = Self.places(on: lane, density: density) else { return }
        // Kept to the right (Taiwan): a car in the middle of its half, a
        // scooter nearer the kerb where there is room. Decision 732: to
        // the left in Hong Kong.
        let keep = region.trafficSide
        let (carSide, scooterSide) = Self.sides(of: lane)
        let besideSide = scooterSide - Self.beside.across
        /// Decision 2351: a vehicle of a lane with signals where its trip has
        /// it, turned the way it goes across the lane.
        func draw(_ vehicle: Vehicle, isBeside: Bool, at spot: Map3DStreetStops.Place, direction: Float) {
            let along = direction > 0 ? Float(spot.along) : length - Float(spot.along)
            let place = lane.path.at(along), outward = place.right * (direction * keep)
            let foot = place.point + outward * (carSide + Float(spot.out))
            let forward = place.along * direction + outward * Float(spot.turn)
            func ends(_ size: Float) -> Float { min(max(min(along, length - along) / size, 0), 1) }
            if isBeside, let beside = vehicle.beside {
                add(beside.model, at: foot, forward: forward, tint: beside.tint, ends: ends(4), to: &frame, target: target, reach: reach, eye: eye,
                    clearOf: buses, useFarPassengerLOD: useFarPassengerLOD)
            } else if let prototype = vehicle.prototype {
                addWaveB1(prototype, at: foot, forward: forward, tint: vehicle.tint, ends: ends(max(prototype.size(far: false).length, 4)), to: &frame,
                          target: target, reach: reach, eye: eye, clearOf: buses)
            } else {
                add(vehicle.model, at: foot, forward: forward, tint: vehicle.tint, ends: ends(vehicle.model.isBus ? 2 * vehicle.model.half : 4), to: &frame,
                    target: target, reach: reach, eye: eye, clearOf: buses, useFarPassengerLOD: useFarPassengerLOD)
            }
        }
        /// The vehicle `along` the lane's path going `direction`, and the
        /// one beside it.
        func draw(_ vehicle: Vehicle, along: Float, direction: Float) {
            let place = lane.path.at(along)
            if let prototype = vehicle.prototype {
                let foot = place.point + place.right * (carSide * direction * keep)
                let ends = min(max(min(along, length - along) / max(prototype.size(far: false).length, 4), 0), 1)
                addWaveB1(prototype, at: foot, forward: place.along * direction, tint: vehicle.tint, ends: ends, to: &frame,
                          target: target, reach: reach, eye: eye, clearOf: buses)
                return
            }
            let side = vehicle.model.isScooter ? scooterSide : carSide
            let foot = place.point + place.right * (side * direction * keep)
            // Coming out of and going into the road's ends.
            // Use the chosen bus body length, rather than the car fade distance.
            let ends = min(max(min(along, length - along) / (vehicle.model.isBus ? 2 * vehicle.model.half : 4), 0), 1)
            add(vehicle.model, at: foot, forward: place.along * direction, tint: vehicle.tint, ends: ends, to: &frame, target: target, reach: reach,
                eye: eye, clearOf: buses, useFarPassengerLOD: useFarPassengerLOD)
            // Decision 446: the one beside it.
            guard let beside = vehicle.beside, frame.totalVehicles < budget else { return }
            let behind = along - Self.beside.behind * direction
            guard behind > 0, behind < length else { return }
            let next = lane.path.at(behind)
            add(beside.model, at: next.point + next.right * (besideSide * direction * keep), forward: next.along * direction,
                tint: beside.tint, ends: min(max(min(behind, length - behind) / 4, 0), 1), to: &frame, target: target, reach: reach, eye: eye,
                clearOf: buses, useFarPassengerLOD: useFarPassengerLOD)
        }
        for direction: Float in lane.twoWay ? [1, -1] : [1] {
            // Decision 596: by the game's clock, waiting at the signals.
            if let second = signals, let schedule = lane.schedules.first(where: { $0.direction == direction }) {
                var shownBuses = frame.buses
                for (rider, place) in schedule.slots.enumerated() where frame.totalVehicles < budget {
                    guard let spot = schedule.place(rider, at: second) else { continue }
                    var vehicle = Self.vehicle(Int(place.slot), of: schedule.count, lane: lane, direction: direction, spacing: spacing, buses: true,
                                               besides: besides, region: region)
                    if vehicle.model.isBus {
                        // Past the budget's buses, a car in its place.
                        if shownBuses >= mostBuses { vehicle = Vehicle(kind: .saloon, model: .car, tint: vehicle.tint, jitter: vehicle.jitter) }
                        shownBuses += 1
                    }
                    draw(vehicle, isBeside: place.isBeside, at: spot, direction: direction)
                }
                continue
            }
            for index in 0..<count where frame.totalVehicles < budget {
                let vehicle = Self.vehicle(index, of: count, lane: lane, direction: direction, spacing: spacing, buses: frame.buses < mostBuses,
                                           besides: besides, region: region)
                let start = (Float(index) + 0.4 * vehicle.jitter) * spacing
                let travelled = (Double(start) + Double(lane.speed) * (signals ?? time)).truncatingRemainder(dividingBy: Double(length))
                draw(vehicle, along: direction > 0 ? Float(travelled) : length - Float(travelled), direction: direction)
            }
        }
    }

    /// How far from the road's middle `lane`'s cars go, in the middle of
    /// their half, and its scooters, nearer the kerb where there is room.
    static func sides(of lane: Lane) -> (car: Float, scooter: Float) {
        let car: Float = lane.twoWay ? max(lane.half * 0.5, 1.2) : 0
        return (car, car + max(min(1.1, lane.half - car - 0.5), 0))
    }

    /// How many vehicles `lane` has each way, how far apart, and whether
    /// a scooter may ride beside a lone one (decision 446: a second one
    /// beside and behind it, nearer the middle, where the places are far
    /// enough apart that it never reaches the vehicle behind); `nil` for
    /// none.
    /// Decision 2313: `density` times as many as the road's own; where the
    /// road's own leave room for buses, no closer than they need.
    static func places(on lane: Lane, density: Map3DTrafficDensity = .normal) -> (count: Int, spacing: Float, besides: Bool)? {
        let length = lane.path.length
        // At least 9 m from one to the next: a car and its gap.
        var count = min(Int((length / 100 * lane.perHundred * density.multiplier).rounded()), Int(length / 9))
        if lane.buses, density.multiplier > 1, let normal = places(on: lane), normal.spacing >= busSpacing {
            count = min(count, Int(length / busSpacing))
        }
        guard count > 0 else { return nil }
        let spacing = length / Float(count)
        let besideSide = sides(of: lane).scooter - Self.beside.across
        return (count, spacing, spacing >= Self.beside.spacing && (!lane.twoWay || besideSide >= 0.45))
    }

    /// Decision 596: the trips of `spot`'s walkers on its route, by their
    /// number: a whole number of the signals' cycles, waiting at the
    /// crossings while the little green man is not lit, each setting out
    /// short of any crossing. The walkers' own draws (`frame`'s).
    static func walks(on spot: Spot) -> [Map3DStreetStops.Walk] {
        guard let route = spot.route else { return [] }
        let length = Double(spot.path.length), cycle = Double(Map3DSignalTiming.cycle), gap = Double(Map3DStreetStops.kerbGap)
        return (0..<spot.people).map { index in
            let r = { (salt: Int32) in Double(map3DRandom(spot.seed.0 &+ Int32(index), spot.seed.1, salt: salt)) }
            let pace = 0.98 + 0.52 * r(6)
            var start = r(5) * 2 * length
            for crossing in spot.crossings {
                let from = Double(crossing.from), to = Double(crossing.to)
                if start > from - gap && start < to { start = max(from - gap, 0) }
                if start > 2 * length - to - gap && start < 2 * length - from { start = max(2 * length - to - gap, 0) }
            }
            let stepOff = Map3DStreetStops.stepOff.least + r(10) * (Map3DStreetStops.stepOff.most - Map3DStreetStops.stepOff.least)
            return Map3DStreetStops.Walk(route: route, start: start, pace: pace, phase: r(9) * cycle, stepOff: stepOff)
        }
    }

    /// Decision 596: `lane`'s vehicles' trips each way it has stop lines:
    /// as many as come by in a trip, each queueing behind the one ahead.
    /// Decision 2351: by decision 2345's queue, no more than a green clears
    /// of what these are
    /// (``Map3DTrafficSignalQueue/effectiveHeadway(speed:classes:)``), a
    /// scooter beside another counted as one of its own.
    static func schedules(of lane: Lane, region: Map3DStreetRegion = .taiwan, density: Map3DTrafficDensity = .normal) -> [Map3DStreetStops.Schedule] {
        guard let (_, spacing, besides) = places(on: lane, density: density) else { return [] }
        let length = lane.path.length
        var schedules: [Map3DStreetStops.Schedule] = []
        for direction: Float in lane.twoWay ? [1, -1] : [1] {
            let speed = Double(max(lane.speed, 0.5))
            let met = lane.stops.map { stop in (at: Double(direction > 0 ? stop.at : length - stop.at), stop: stop) }.sorted { $0.at < $1.at }
            let lines = met.filter { $0.stop.direction == direction }.map { at, stop in
                // The junction's other line, of the traffic that comes the other way.
                let opposite = met.first { $0.at > at && $0.stop.direction != direction && $0.stop.group == stop.group && $0.at - at < Self.widestJunction }
                return Map3DStreetStops.Line(at: at, opposite: opposite?.at, kind: stop.kind, region: region, window: .driving(stop.road, group: stop.group),
                                             speed: speed)
            }
            guard !lines.isEmpty else { continue }
            var schedule = schedule(lane, direction: direction, lines: lines, spacing: spacing, besides: besides, region: region, cycles: 0)
            // A trip that would not be over before its next begins: longer.
            for cycles in 1...mostCycles where !schedule.fits {
                schedule = Self.schedule(lane, direction: direction, lines: lines, spacing: spacing, besides: besides, region: region, cycles: cycles)
            }
            schedules.append(schedule)
        }
        return schedules
    }

    /// How many cycles longer than it need be a trip may get.
    private static let mostCycles = 4
    /// From one of a junction's stop lines to the other, at the most, metres.
    private static let widestJunction = 100.0

    /// The trips of `lane`'s traffic going `direction` past `lines`, each
    /// `cycles` of the signals longer than it need be.
    private static func schedule(_ lane: Lane, direction: Float, lines: [Map3DStreetStops.Line], spacing: Float, besides: Bool,
                                 region: Map3DStreetRegion, cycles: Int) -> Map3DStreetStops.Schedule {
        let (carSide, scooterSide) = sides(of: lane)
        let way = Map3DStreetStops.Lane(lines: lines, speed: lane.speed, length: lane.path.length, room: Double(lane.half - carSide), cycles: cycles)
        let scooterOut = way.track ?? Double(scooterSide - carSide)
        var slots = max(1, Int((way.lap / Double(spacing / lane.speed)).rounded()))
        while true {
            let vehicles = (0..<slots).map {
                vehicle($0, of: slots, lane: lane, direction: direction, spacing: spacing, buses: true, besides: besides, region: region)
            }
            var places: [(slot: Int32, isBeside: Bool)] = [], riders: [Map3DStreetStops.Rider] = []
            for (slot, vehicle) in vehicles.enumerated() {
                let entry = -(Double(slot) + 0.4 * Double(vehicle.jitter)) * way.lap / Double(slots)
                places.append((Int32(slot), false))
                riders.append(Map3DStreetStops.Rider(kind: vehicle.queueClass, half: Double(vehicle.half), entry: entry,
                                                     out: vehicle.queueClass == .scooter ? scooterOut : 0))
                guard let beside = vehicle.beside else { continue }
                places.append((Int32(slot), true))
                riders.append(Map3DStreetStops.Rider(kind: .scooter, half: Double(beside.model.half), entry: entry + Double(Self.beside.behind) / way.speed,
                                                     out: scooterOut - Double(Self.beside.across)))
            }
            let headway = Map3DTrafficSignalQueue.effectiveHeadway(speed: way.speed, classes: riders.map(\.kind))
            let most = max(1, Int((way.lap / headway * Double(slots) / Double(riders.count)).rounded(.down)))
            guard slots <= most else {
                slots = most
                continue
            }
            let schedule = Map3DStreetStops.Schedule(direction: direction, way: way, count: slots, slots: places, riders: riders)
            if slots == 1 || schedule.keepsClear && (cycles < mostCycles || schedule.fits) { return schedule }
            // Fewer, until each queue has room before the junction behind it
            // (and every trip is over in time).
            slots = slots * 7 / 8
        }
    }

    /// A lane's vehicle: what it is, its paint and the scooter beside it.
    struct Vehicle {
        /// Decision 2336: what the place's table counts it as.
        let kind: Map3DTrafficKind
        /// Its model in the pack: with a `prototype`, what it would be
        /// without.
        let model: Map3DStreetModel
        /// Decision 2336: the prototype it is drawn as instead, if any (a
        /// lorry, Japan's or Finland's taxi, one of decision 1666's).
        var prototype: Map3DStreetVehiclesWaveB1.Kind?
        let tint: UInt32
        var beside: (model: Map3DStreetModel, tint: UInt32)?
        /// How far after its place it starts, as a share of the spacing.
        let jitter: Float

        /// Half its length as drawn, metres.
        var half: Float { prototype?.halfLength ?? model.half }
        /// Decision 2351: how it stands and goes at a signal.
        var queueClass: Map3DTrafficSignalQueue.QueueClass {
            prototype.map { Map3DTrafficSignalQueue.queueClass(ofLength: Double($0.size(far: false).length)) }
                ?? Map3DTrafficSignalQueue.queueClass(of: model) ?? .car
        }
    }

    /// Place `index` of `count` on `lane` going `direction`, its places
    /// `spacing` apart: a bus where `buses` allow one, a scooter beside a
    /// lone one where `besides` allow it.
    /// Decision 2336: what each is, by ``Map3DTrafficMix``'s table of the
    /// place `region` and `lane` are in.
    static func vehicle(_ index: Int, of count: Int, lane: Lane, direction: Float, spacing: Float, buses: Bool, besides: Bool,
                        region: Map3DStreetRegion = .taiwan) -> Vehicle {
        let draw = { (index: Int, salt: Int32) in map3DRandom(lane.seed.0 &+ Int32(index), lane.seed.1 &+ Int32(direction), salt: salt) }
        let r = { (salt: Int32) in draw(index, salt) }
        func paint(of paints: some RandomAccessCollection<UInt32>, _ salt: Int32 = 3) -> UInt32 {
            paints[paints.index(paints.startIndex, offsetBy: min(Int(r(salt) * Float(paints.count)), paints.count - 1))]
        }
        let area = Map3DTrafficArea(region, lane: lane), mix = area.mix
        let extra = besides && area.ridesBeside ? Map3DStreetScooters.beside : 0
        let busDraw = mix.busDraw(scooters: lane.scooters, beside: extra)
        let previous = (index + count - 1) % count
        if lane.buses, spacing >= Self.busSpacing, buses, r(5) < busDraw, count == 1 || draw(previous, 5) >= busDraw {
            let variant = r(6)
            // Hong Kong's: seventeen in twenty double-deckers.
            let model: Map3DStreetModel = region == .hongKong ? (variant < 0.85 ? .doubleDecker : .midiBus)
                : variant < 0.40 ? .lowFloorBus : variant < 0.60 ? .coachBus : variant < 0.90 ? .midiBus : .bus
            return Vehicle(kind: .bus, model: model, tint: Map3DHongKongVehicles.paint(model, pick: r(3)) ?? paint(of: Self.busPaints), jitter: r(1))
        }
        // Private cars without Taiwan's taxi yellow (the last).
        let privatePaint = paint(of: Self.carPaints.dropLast())
        func car(_ kind: Map3DTrafficKind, _ model: Map3DStreetModel, _ prototype: Map3DStreetVehiclesWaveB1.Kind? = nil, tint: UInt32? = nil) -> Vehicle {
            Vehicle(kind: kind, model: model, prototype: prototype, tint: tint ?? privatePaint, jitter: r(1))
        }
        func van() -> Vehicle {
            let special = Map3DStreetVehiclesWaveB1.streetSelection(index: index, count: count, lane: lane, direction: direction, spacing: spacing, baseModel: .van)
            return car(.van, .van, special?.kind, tint: special?.tint)
        }
        let (kind, within) = mix.vehicle(r(2), scooters: lane.scooters, beside: extra)
        switch kind {
        case .saloon, .bus: return car(.saloon, .car)
        case .suv: return car(.suv, .suv)
        case .keiWagon: return car(.keiWagon, .keiWagon)
        case .keiTruck: return car(.keiTruck, .keiTruck, tint: Map3DJapanCars.paint(.keiTruck, pick: r(3)))
        case .minibus: return car(.minibus, .minibus, tint: Map3DHongKongVehicles.paint(.minibus, pick: r(3)))
        case .van: return van()
        case .taxi:
            switch region {
            // Decision 838: Taiwan's in its yellow, with its sign.
            case .taiwan: return car(.taxi, .yellowTaxi, tint: Self.carPaints[Self.carPaints.count - 1])
            case .hongKong: return car(.taxi, .taxi, tint: Map3DHongKongVehicles.paint(.taxi, pick: r(3)))
            case .japan: return car(.taxi, .yellowTaxi, .japanTaxi, tint: Map3DTaxis.paint(region, pick: r(3)))
            case .finland: return car(.taxi, .yellowTaxi, .finlandTaxi, tint: Map3DTaxis.paint(region, pick: r(3)))
            }
        case .heavyTruck:
            // Not down a side street 5 m wide, nor where the places are too
            // close for it: a van there. Beside a place that may be a bus's,
            // or behind another lorry, only where both have room.
            let longNext = [previous, (index + 1) % count].contains { draw($0, 5) < Self.busShare }
                || mix.vehicle(draw(previous, 2), scooters: lane.scooters, beside: extra).kind == .heavyTruck
            func fits(_ lorry: Map3DStreetVehiclesWaveB1.Kind) -> Bool {
                spacing >= lorry.minimumSpacing && (!longNext || 0.6 * spacing > lorry.halfLength + Self.longestHalf)
            }
            guard lane.half >= 3.5, fits(area.heavyTruck) else { return van() }
            if let special = Map3DStreetVehiclesWaveB1.streetSelection(index: index, count: count, lane: lane, direction: direction, spacing: spacing, baseModel: .van, heavyTruck: true),
               fits(special.kind) {
                return car(.heavyTruck, .van, special.kind, tint: special.tint)
            }
            return car(.heavyTruck, .van, area.heavyTruck, tint: Map3DStreetVehiclesWaveB1.fleetTint(for: area.heavyTruck, pick: r(3)))
        case .scooter:
            let paint = paint(of: Self.scooterPaints)
            // Decision 1037: elsewhere than in Taiwan the 125 cc step-through
            // alone, none riding beside another or two up.
            guard area.ridesBeside else { return car(.scooter, .stepScooter, tint: paint) }
            let lone = within < 1 - Map3DStreetScooters.pairShare
            var scooter = car(.scooter, Self.scooter(lone ? .scooter : .scooterPair, pick: r(7)), tint: paint)
            if lone, besides, r(8) < Self.beside.share {
                scooter.beside = (Self.scooter(.scooter, pick: r(10)), Self.scooterPaints[min(Int(r(9) * Float(Self.scooterPaints.count)), Self.scooterPaints.count - 1)])
            }
            return scooter
        }
    }

    /// Decision 2336: half the longest vehicle of the streets and a gap,
    /// metres (decision 1666's flatbed, 13.2 m).
    static let longestHalf: Float = 6.8

    /// One vehicle of `model` at `foot`: shrinking away at the edge of
    /// `reach` and the road's `ends`, and beside the player's buses;
    /// decision 446: a scooter in full within ``Map3DScooter/detailReach(in:)``
    /// of the eye (`eye` the camera's distance), its block one farther.
    private func add(_ model: Map3DStreetModel, at foot: Map3DPoint, forward: Map3DPoint, tint: UInt32, ends: Float, to frame: inout Frame,
                     target: Map3DPoint, reach: Float, eye: Float, clearOf buses: [(point: Map3DPoint, along: Map3DPoint)],
                     useFarPassengerLOD: Bool = false) {
        let away = Map3DPoint(foot.x - target.x, 0, foot.z - target.z).length
        let size = Self.fade(away, reach: reach) * ends * Self.giveWay(at: foot, to: buses)
        let eyeDistance = (eye * eye + away * away).squareRoot()
        if useFarPassengerLOD, eyeDistance >= Map3DStreetVehiclesWaveB1.passengerFarReach,
           let farKind = Map3DStreetVehiclesWaveB1.farPassengerKind(for: model) {
            guard size > 0 else { return }
            let prototype = Map3DStreetVehiclesWaveB1.prototypeIndex(for: farKind, far: true)
            frame.waveB1Vehicles.append(.prop(prototype, at: foot, forward: forward, scale: size, tint: tint))
            return
        }
        let drawn = eyeDistance < Map3DScooter.detailReach(in: region) ? model : model.far
        guard size > 0, let index = Self.models[drawn] else { return }
        frame.instances.append(.prop(index, at: foot, forward: forward, scale: size, tint: tint))
        frame.vehicles += 1
        if model.isBus { frame.buses += 1 }
    }

    /// Decision 1666: adds one Wave B1 street vehicle prototype instance at
    /// `foot`, fading cleanly at road ends, reach edge, and beside player buses,
    /// with near/far LOD switched by distance from the camera eye.
    private func addWaveB1(_ kind: Map3DStreetVehiclesWaveB1.Kind, at foot: Map3DPoint, forward: Map3DPoint, tint: UInt32, ends: Float,
                           to frame: inout Frame, target: Map3DPoint, reach: Float, eye: Float,
                           clearOf buses: [(point: Map3DPoint, along: Map3DPoint)]) {
        let away = Map3DPoint(foot.x - target.x, 0, foot.z - target.z).length
        let size = Self.fade(away, reach: reach) * ends * Self.giveWay(at: foot, half: kind.halfLength, to: buses)
        guard size > 0 else { return }
        let far = kind.isFarPassengerLOD || (eye * eye + away * away).squareRoot() >= Map3DStreetVehiclesWaveB1.specialFarReach
        let prototype = Map3DStreetVehiclesWaveB1.prototypeIndex(for: kind, far: far)
        frame.waveB1Vehicles.append(.prop(prototype, at: foot, forward: forward, scale: size, tint: tint))
    }

    /// Decision 446: which of the three a scooter is, by `pick`: of the
    /// lone ones three in five the step-through, a quarter the e-scooter,
    /// the rest delivering (one scooter in eight on Taipei's streets
    /// carries a box: slop-taipei's `traffic.js`, 14%); two up, the
    /// step-through.
    static func scooter(_ model: Map3DStreetModel, pick: Float) -> Map3DStreetModel {
        guard model == .scooter else { return model == .scooterPair ? .stepScooterPair : model }
        return pick < 0.6 ? .stepScooter : pick < 0.85 ? .electricScooter : .deliveryScooter
    }

    /// Decision 446: the scooter riding beside a lone one: this far nearer
    /// the middle and behind it, metres; on this share of them; only where
    /// the places are at least `spacing` apart (the one behind starts at
    /// least 0.6 of it back: room for a car's half, this one's and a gap).
    static let beside: (across: Float, behind: Float, share: Float, spacing: Float) = (0.7, 2.3, 0.45, 10)
}

extension Map3DStreetLife {
    /// Decision 400, 10i-6: how near a player's bus a road's vehicle is
    /// not drawn, along the bus and across it (a 12 m bus and a car's
    /// half), metres; it shrinks away over ``busClearance`` `fade` more.
    static let busClearance: (along: Float, across: Float, fade: Float) = (8.5, 2.2, 5)

    /// How much of a road's vehicle at `foot` is drawn beside the player's
    /// `buses`: none over one, shrinking as one comes near along its way;
    /// decision 2336: from farther off the longer than a car it is (`half`
    /// its length, metres).
    static func giveWay(at foot: Map3DPoint, half: Float = 2.3, to buses: [(point: Map3DPoint, along: Map3DPoint)]) -> Float {
        var size: Float = 1
        for bus in buses {
            let offset = Map3DPoint(foot.x - bus.point.x, 0, foot.z - bus.point.z)
            let across = abs(offset.x * -bus.along.z + offset.z * bus.along.x)
            guard across < busClearance.across else { continue }
            let along = abs(offset.x * bus.along.x + offset.z * bus.along.z)
            size = min(size, min(max((along - busClearance.along - max(half - 2.3, 0)) / busClearance.fade, 0), 1))
        }
        return size
    }
}

extension Map3DStreetModel {
    var isScooter: Bool {
        switch self {
        case .scooter, .scooterPair, .stepScooter, .stepScooterPair, .electricScooter, .deliveryScooter: true
        default: false
        }
    }

    /// Half its length, metres (a scooter's, a car's, a van's, each bus's).
    var half: Float {
        switch self {
        case .lowFloorBus, .bus: Map3DLowFloorBus.length / 2
        case .coachBus: Map3DCoachBus.length / 2
        case .midiBus: Map3DMidiBus.length / 2
        case .car: 2.2
        case .van: 2.3
        case .suv, .yellowTaxi: Map3DTaiwanCars.size(self).length / 2
        case .keiWagon, .keiTruck: Map3DJapanCars.size(self).length / 2
        case .garbageTruck, .recyclingTruck: Map3DGarbageTruck.size.length / 2
        case .doubleDecker, .minibus, .taxi: Map3DHongKongVehicles.size(self).length / 2
        case .walking, .standing, .commuterStanding, .commuterWalking: 0.2
        default: 0.9
        }
    }

    /// Decision 446: what is drawn of it far from the eye: a close-up
    /// scooter's block (decision 259's), any other itself.
    var far: Map3DStreetModel {
        switch self {
        case .stepScooterPair: .scooterPair
        case .stepScooter, .electricScooter, .deliveryScooter: .scooter
        default: self
        }
    }
}

// MARK: - Incremental rebuild road sources (decision 2489)

extension Map3DStreetLife {
    /// Decision 2489: a road's unlifted street-life geometry captured on a
    /// streaming map so incremental rebuilds can re-evaluate only the segments
    /// entering rebuilt chunks, using each rebuilt block's road bed, road
    /// bridges, trenches and drawn ground, matching a whole-scene build bit
    /// for bit.
    struct RoadSource: Sendable {
        struct Segment: Sendable {
            /// Emitted points for `vertices[i] -> vertices[i + 1]`; `nil` marks
            /// a trench break where `givesWay` splits the line.
            var points: [Map3DPoint?]
        }

        struct Run: Sendable {
            let vertices: [Map3DBaseMap.Point]
            /// Emitted point for `vertices[0]`, or `nil` if broken by a trench.
            var first: Map3DPoint?
            /// One segment per edge `vertices[i] -> vertices[i + 1]`.
            var segments: [Segment]
        }

        let kind: Map3DBaseMap.RoadKind
        let isRamp: Bool
        let bridgeLevel: Int
        let oneway: Bool
        var runs: [Run]
        let minX: Float, minZ: Float, maxX: Float, maxZ: Float
        var laneCount: Int
        var sidewalkCount: Int

        /// Reassembles the road's unbroken lines across trench gaps, matching
        /// ``Map3DScene/Builder/addStreetLife(_:markings:)`` identically.
        func assembledLines() -> [[Map3DPoint]] {
            var lines: [[Map3DPoint]] = []
            for run in runs {
                var points: [Map3DPoint] = []
                func feed(_ item: Map3DPoint?) {
                    if let item {
                        points.append(item)
                    } else {
                        if points.count > 1 { lines.append(points) }
                        points = []
                    }
                }
                feed(run.first)
                for segment in run.segments {
                    for item in segment.points { feed(item) }
                }
                if points.count > 1 { lines.append(points) }
            }
            return lines
        }
    }

    struct RoadBatch: Sendable {
        struct Stop: Sendable {
            let point: Map3DBaseMap.Point
            let along: Map3DBaseMap.Point
            let road: Map3DSignalTiming.Road
            let group: Int
            let kind: Map3DBaseMap.RoadKind

            init(_ s: Map3DRoadMarkings.Stop) {
                (point, along, road, group, kind) = (s.point, s.along, s.road, s.group, s.kind)
            }

            var marking: Map3DRoadMarkings.Stop {
                Map3DRoadMarkings.Stop(point: point, along: along, road: road, group: group, kind: kind)
            }
        }

        struct Crossing: Sendable {
            let centre: Map3DBaseMap.Point
            let out: Map3DBaseMap.Point
            let half: Double
            let road: Map3DSignalTiming.Road
            let group: Int

            init(_ c: Map3DRoadMarkings.Crossing) {
                (centre, out, half, road, group) = (c.centre, c.out, c.half, c.road, c.group)
            }

            var marking: Map3DRoadMarkings.Crossing {
                Map3DRoadMarkings.Crossing(centre: centre, out: out, half: half, road: road, group: group)
            }
        }

        var isOwnRoads: Bool
        let stops: [Stop]?
        let crossings: [Crossing]?
        var roads: [RoadSource]

        var markingStops: [Map3DRoadMarkings.Stop]? { stops?.map(\.marking) }
        var markingCrossings: [Map3DRoadMarkings.Crossing]? { crossings?.map(\.marking) }
    }
}

// MARK: - Laying them out with the scene

extension Map3DScene.Builder {
    /// A seed from where a scene point is in the world, the same however
    /// the scene's origin moves as track is laid.
    func lifeSeed(_ point: Map3DPoint, salt: Int32) -> (Int32, Int32) {
        let x = Int((Double(point.x) + originX / Self.metre).rounded()), z = Int((Double(point.z) + originY / Self.metre).rounded())
        return (Int32(truncatingIfNeeded: x) &* 31 &+ salt, Int32(truncatingIfNeeded: z))
    }

    /// The people living and working in the nine 64 m cells round scene
    /// point `point`.
    func residentsAndJobs(near point: Map3DPoint) -> Int64 {
        let column = gridCell(Double(point.x), origin: originX), row = gridCell(Double(point.z), origin: originY)
        var total: Int64 = 0
        for dr in -1...1 {
            for dc in -1...1 {
                if let cell = world.land.cell(row: row + dr, column: column + dc) { total += cell.residents + cell.jobs }
            }
        }
        return total
    }

    /// Decision 259: a road of the base map as lanes and, where it has
    /// them, pavements: each kept to its tile, at the road's height.
    /// Decision 596: with `markings`' stop lines and crossings on its lanes
    /// and pavements.
    mutating func addStreetLife(_ road: Map3DBaseMap.Road, markings: Map3DRoadMarkings? = nil) {
        let lift = Self.lift(of: road.kind) + 0.02
        // The road's runs inside its tile.
        var runs: [[Map3DBaseMap.Point]] = []
        for index in 1..<road.points.count {
            guard let (a, b) = Self.clipSegment(road.points[index - 1], road.points[index], to: road.bounds) else { continue }
            if let last = runs.last?.last, abs(last.x - a.x) < 0.01, abs(last.z - a.z) < 0.01 {
                runs[runs.count - 1].append(b)
            } else {
                runs.append([a, b])
            }
        }
        let kind = road.kind
        let records = state.streets.recordsRoadSources && !runs.isEmpty
            && (Self.traffic(kind) != nil || (Self.sidewalk(of: kind) > 0 && !road.isRamp))
        // Every 16 m at most, so the line keeps to the ground; decision
        // 375: in pieces, apart where the road gives way to a trench
        // (looked at every 2 m near one, and near a bridge, decision 391).
        var lines: [[Map3DPoint]] = []
        var recordedRuns: [Map3DStreetLife.RoadSource.Run] = []
        if records { recordedRuns.reserveCapacity(runs.count) }
        for run in runs {
            var points: [Map3DPoint] = []
            func feed(_ item: Map3DPoint?) {
                if let item {
                    points.append(item)
                } else {
                    if points.count > 1 { lines.append(points) }
                    points = []
                }
            }
            var recordedFirst: Map3DPoint?
            var recordedSegments: [Map3DStreetLife.RoadSource.Segment] = []
            if records, run.count > 1 { recordedSegments.reserveCapacity(run.count - 1) }
            for (index, point) in run.enumerated() {
                guard index > 0 else {
                    let next = run.count > 1 ? run[1] : point
                    let length = max(0.01, ((next.x - point.x) * (next.x - point.x) + (next.z - point.z) * (next.z - point.z)).squareRoot())
                    let height = streetLifeSurface(x: point.x, z: point.z, along: ((next.x - point.x) / length, (next.z - point.z) / length),
                                                   bridgeLevel: road.bridgeLevel, lift: lift)
                    let item = height.map { Map3DPoint(Float(point.x), $0, Float(point.z)) }
                    recordedFirst = item
                    feed(item)
                    continue
                }
                let previous = run[index - 1]
                let emitted = streetLifeSegmentPoints(from: previous, to: point, startY: points.last?.y,
                                                      bridgeLevel: road.bridgeLevel, lift: lift) { builder, x, z, along in
                    builder.streetLifeSurface(x: x, z: z, along: along, bridgeLevel: road.bridgeLevel, lift: lift)
                }
                for item in emitted { feed(item) }
                if records { recordedSegments.append(Map3DStreetLife.RoadSource.Segment(points: emitted)) }
            }
            if points.count > 1 { lines.append(points) }
            if records { recordedRuns.append(Map3DStreetLife.RoadSource.Run(vertices: run, first: recordedFirst, segments: recordedSegments)) }
        }
        let counts = appendStreetLife(lines: lines, kind: kind, isRamp: road.isRamp, oneway: road.oneway, lift: lift,
                                      stops: markings?.stops, crossings: markings?.crossings)
        guard records else { return }
        var minX = Float.infinity, minZ = Float.infinity, maxX = -Float.infinity, maxZ = -Float.infinity
        for run in runs {
            for p in run {
                let x = Float(p.x), z = Float(p.z)
                minX = min(minX, x); maxX = max(maxX, x)
                minZ = min(minZ, z); maxZ = max(maxZ, z)
            }
        }
        if state.streets.currentRoadBatch == nil {
            state.streets.currentRoadBatch = Map3DStreetLife.RoadBatch(
                isOwnRoads: false,
                stops: markings?.stops.map(Map3DStreetLife.RoadBatch.Stop.init),
                crossings: markings?.crossings.map(Map3DStreetLife.RoadBatch.Crossing.init),
                roads: []
            )
        }
        state.streets.currentRoadBatch?.roads.append(Map3DStreetLife.RoadSource(
            kind: kind, isRamp: road.isRamp, bridgeLevel: road.bridgeLevel, oneway: road.oneway,
            runs: recordedRuns, minX: minX, minZ: minZ, maxX: maxX, maxZ: maxZ,
            laneCount: counts.lanes, sidewalkCount: counts.sidewalks
        ))
    }

    /// Decision 2489: closes the current recorded road-life batch (base map or
    /// player-built roads) so incremental rebuilds can re-evaluate it against
    /// the matching builder state.
    mutating func finishStreetLifeBatch(isOwnRoads: Bool) {
        guard var batch = state.streets.currentRoadBatch else { return }
        state.streets.currentRoadBatch = nil
        guard !batch.roads.isEmpty else { return }
        batch.isOwnRoads = isOwnRoads
        state.streets.roadBatches.append(batch)
    }

    /// The lane's height at a point, `nil` where the road gives way to a trench.
    private mutating func streetLifeSurface(x: Double, z: Double, along: (x: Double, z: Double), bridgeLevel: Int, lift: Float) -> Float? {
        // Decision 391: at the road's height on a bridge or its
        // ramp, over any trench.
        let raised = roadRise(at: Map3DBaseMap.Point(x: x, z: z), along: along, onDeck: bridgeLevel > 0,
                              level: bridgeLevel > 0 ? bridgeLevel : nil)
        if !raised.onBridge && givesWay(at: Map3DBaseMap.Point(x: x, z: z), along: along) { return nil }
        // Decision 865: on the road's bed.
        let bed = roadGround(at: Map3DBaseMap.Point(x: x, z: z), along: along, onDeck: bridgeLevel > 0, beyond: 2.5)
        return bed + lift + crossingLift(x: Float(x), z: Float(z)) + raised.rise
    }

    /// Samples one clipped road segment `(previous -> point)` using `eval` for
    /// surface heights, matching ``addStreetLife(_:markings:)`` bit for bit.
    private mutating func streetLifeSegmentPoints(
        from previous: Map3DBaseMap.Point,
        to point: Map3DBaseMap.Point,
        startY: Float?,
        bridgeLevel: Int,
        lift: Float,
        eval: (inout Self, Double, Double, (x: Double, z: Double)) -> Float?
    ) -> [Map3DPoint?] {
        var emitted: [Map3DPoint?] = []
        func put(_ x: Double, _ z: Double, _ height: Float?) {
            emitted.append(height.map { Map3DPoint(Float(x), $0, Float(z)) })
        }
        // Decision 2358: where the road's height leaps between two
        // points (a side street at the mouth of a ramp it is not lifted
        // to), the lane leaps where the road drawn does, cut on both
        // sides of it (decision 1764, ``raisedCuts(from:to:anchor:along:onDeck:deckLevel:)``):
        // the leap found, and there a point at each height, one over the
        // other. Laid straight from one to the next, the lane and the
        // buses on it climbed 9 m of air in 2 m.
        func leap(from: Map3DBaseMap.Point, to: Map3DBaseMap.Point, low: Float?, high: Float?, span: Double, along: (x: Double, z: Double), builder: inout Self) {
            guard var before = low, var after = high, abs(after - before) > Self.leapRise else { return }
            func at(_ t: Double) -> Map3DBaseMap.Point { Map3DBaseMap.Point(x: from.x + (to.x - from.x) * t, z: from.z + (to.z - from.z) * t) }
            var near = 0.0, far = 1.0
            while (far - near) * span > Self.leapFound {
                let middle = (near + far) / 2, p = at(middle)
                guard let found = eval(&builder, p.x, p.z, along) else { return }
                if abs(found - before) <= abs(found - after) { (near, before) = (middle, found) } else { (far, after) = (middle, found) }
            }
            guard abs(after - before) > Self.leapRise else { return }
            let p = at((near + far) / 2)
            put(p.x, p.z, before)
            put(p.x, p.z, after)
        }
        // BUS-ON-ROAD-HEIGHT: the points between two (`from` and `to`,
        // `span` metres apart, at `low` and `high`) where the road's
        // bed bends between them: a lane laid straight over 16 m of a
        // hill road stood up to a metre and a half off the road drawn
        // (the height audit of 2026-11-29, its ticket F), and its cars
        // and buses with it. Halved while the middle leaves the
        // straight by more than ``Map3DStreetLife/laneBend``, down to
        // 2 m.
        func bends(from: Map3DBaseMap.Point, to: Map3DBaseMap.Point, low: Float?, high: Float?, span: Double, along: (x: Double, z: Double), builder: inout Self) {
            guard span > 2.001 else { return }
            let x = (from.x + to.x) / 2, z = (from.z + to.z) / 2, middle = eval(&builder, x, z, along)
            if let low, let high, let middle, abs(middle - (low + high) / 2) <= Map3DStreetLife.laneBend { return }
            bends(from: from, to: Map3DBaseMap.Point(x: x, z: z), low: low, high: middle, span: span / 2, along: along, builder: &builder)
            put(x, z, middle)
            bends(from: Map3DBaseMap.Point(x: x, z: z), to: to, low: middle, high: high, span: span / 2, along: along, builder: &builder)
        }
        let length = ((point.x - previous.x) * (point.x - previous.x) + (point.z - previous.z) * (point.z - previous.z)).squareRoot()
        let near = !trackCover.trenches.pieces(minX: min(previous.x, point.x), minZ: min(previous.z, point.z),
                                               maxX: max(previous.x, point.x), maxZ: max(previous.z, point.z)).isEmpty
            || nearRaisedRoad(from: previous, to: point)
        let along = length > 0.01 ? ((point.x - previous.x) / length, (point.z - previous.z) / length) : (1.0, 0.0)
        let steps = max(1, Int((length / (near ? 2 : 16)).rounded(.up)))
        var from = previous, low = startY
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let to = Map3DBaseMap.Point(x: previous.x + (point.x - previous.x) * t, z: previous.z + (point.z - previous.z) * t)
            let high = eval(&self, to.x, to.z, along)
            if near {
                leap(from: from, to: to, low: low, high: high, span: length / Double(steps), along: along, builder: &self)
            } else {
                bends(from: from, to: to, low: low, high: high, span: length / Double(steps), along: along, builder: &self)
            }
            put(to.x, to.z, high)
            (from, low) = (to, high)
        }
        return emitted
    }

    /// Appends lanes and sidewalk spots for `lines` of one road; returns how
    /// many lanes and sidewalk spots were added.
    @discardableResult
    mutating func appendStreetLife(
        lines: [[Map3DPoint]],
        kind: Map3DBaseMap.RoadKind,
        isRamp: Bool,
        oneway: Bool,
        lift: Float,
        stops: [Map3DRoadMarkings.Stop]?,
        crossings: [Map3DRoadMarkings.Crossing]?
    ) -> (lanes: Int, sidewalks: Int) {
        let lanesBefore = streetLife.lanes.count
        let spotsBefore = streetLife.spots.count
        for points in lines {
            guard let path = Map3DStreetLife.Path(points) else { continue }
            let middle = path.at(path.length / 2).point
            let level = Map3DStreetLife.townLevel(residentsAndJobs(near: middle))
            let half = kind.width(ramp: isRamp) / 2
            if let traffic = Self.traffic(kind) {
                var lane = Map3DStreetLife.Lane(
                    path: path, half: half, twoWay: !isRamp && kind != .motorway && !oneway, speed: traffic.speed,
                    perHundred: traffic.perHundred * (0.25 + 0.75 * level), scooters: kind != .motorway && kind != .trunk || level > 0.5,
                    seed: lifeSeed(path.points[0], salt: 256), buses: !isRamp && Self.busRoutes.contains(kind))
                lane.collects = !isRamp && Self.collectionRounds.contains(kind)
                lane.oneWayStreet = oneway && !isRamp && kind != .motorway
                lane.offBusRoads = !BusRoadNetwork.takes(kind)
                if let outline = state.streets.taipeiOutline {
                    let metre = Double(WorldCoordinate.unitsPerMetre)
                    lane.taipei = Map3DStreetScooters.contains(outline, x: Double(middle.x) * metre + originX, y: Double(middle.z) * metre + originY)
                }
                lane.kyushu = state.streets.kyushu
                lane.summer = state.streets.summer
                if let stops {
                    lane.stops = Self.laneStops(path, stops: stops)
                    lane.schedules = Map3DStreetLife.schedules(of: lane, region: streetLife.region, density: streetLife.density)
                }
                streetLife.lanes.append(lane)
            }
            let sidewalk = Self.sidewalk(of: kind)
            guard sidewalk > 0, !isRamp else { continue }
            let people = Int((path.length / 100 * 4 * level).rounded())
            guard people > 0 else { continue }
            for side: Float in [1, -1] {
                guard let walk = path.shifted(side * (half + sidewalk / 2)) else { continue }
                // On the pavement, which lies lower than the road.
                let lowered = walk.points.map { Map3DPoint($0.x, $0.y - lift + Self.sidewalkLift + 0.02, $0.z) }
                guard let pavement = Map3DStreetLife.Path(lowered) else { continue }
                var spot = Map3DStreetLife.Spot(kind: .sidewalk, path: pavement, width: sidewalk * 0.3, people: people, station: nil,
                                                seed: lifeSeed(pavement.points[0], salt: side > 0 ? 257 : 258))
                if let crossings {
                    spot.crossings = Self.pavementCrossings(pavement, crossings: crossings)
                    if !spot.crossings.isEmpty {
                        spot.route = Map3DStreetStops.Route(length: pavement.length, crossings: spot.crossings)
                        spot.walks = Map3DStreetLife.walks(on: spot)
                    }
                }
                streetLife.spots.append(spot)
            }
        }
        return (streetLife.lanes.count - lanesBefore, streetLife.spots.count - spotsBefore)
    }

    /// Decision 2489: re-evaluates only the road segments in `batches`
    /// (matching `isOwnRoads`) that touch any chunk in `wanted`, using this
    /// rebuilt block's road bed, road bridges, trenches and drawn ground.
    mutating func updateStreetLifeRoadBatches(
        _ batches: inout [Map3DStreetLife.RoadBatch],
        dirty: inout [Set<Int>],
        isOwnRoads: Bool,
        wanted: Set<Map3DStreaming.Key>,
        grid: Map3DStreaming
    ) {
        guard !wanted.isEmpty, let box = grid.region(of: wanted) else { return }
        let boxMinX = Float((box.minX - originX) / Self.metre)
        let boxMaxX = Float((box.maxX - originX) / Self.metre)
        let boxMinZ = Float((box.minY - originY) / Self.metre)
        let boxMaxZ = Float((box.maxY - originY) / Self.metre)
        let areaBounds = Map3DBaseMap.Bounds(
            minX: (region.minX - originX) / Self.metre,
            minZ: (region.minY - originY) / Self.metre,
            maxX: (region.maxX - originX) / Self.metre,
            maxZ: (region.maxY - originY) / Self.metre
        )
        let chunkSide = Double(Map3DScene.chunkSize)
        func inArea(_ x: Double, _ z: Double) -> Bool {
            x >= areaBounds.minX - 1e-6 && x <= areaBounds.maxX + 1e-6
                && z >= areaBounds.minZ - 1e-6 && z <= areaBounds.maxZ + 1e-6
        }
        func pointTouchesWanted(_ p: Map3DBaseMap.Point) -> Bool {
            let c0 = Int(((p.x - 1e-5) / chunkSide).rounded(.down)), c1 = Int(((p.x + 1e-5) / chunkSide).rounded(.down))
            let r0 = Int(((p.z - 1e-5) / chunkSide).rounded(.down)), r1 = Int(((p.z + 1e-5) / chunkSide).rounded(.down))
            for row in r0...r1 {
                for column in c0...c1 where wanted.contains(Map3DStreaming.Key(column: column, row: row)) { return true }
            }
            return false
        }
        func segmentTouchesBounds(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point, _ bounds: Map3DBaseMap.Bounds) -> Bool {
            var t0 = 0.0, t1 = 1.0
            let dx = b.x - a.x, dz = b.z - a.z
            for (p, q) in [(-dx, a.x - bounds.minX), (dx, bounds.maxX - a.x), (-dz, a.z - bounds.minZ), (dz, bounds.maxZ - a.z)] {
                if p == 0 {
                    if q < 0 { return false }
                    continue
                }
                let r = q / p
                if p < 0 {
                    if r > t1 { return false }
                    t0 = max(t0, r)
                } else {
                    if r < t0 { return false }
                    t1 = min(t1, r)
                }
            }
            return t0 <= t1
        }
        func segmentTouchesWanted(_ a: Map3DBaseMap.Point, _ b: Map3DBaseMap.Point) -> Bool {
            let minX = min(a.x, b.x), maxX = max(a.x, b.x)
            let minZ = min(a.z, b.z), maxZ = max(a.z, b.z)
            guard Float(maxX) >= boxMinX - 1e-4, Float(minX) <= boxMaxX + 1e-4,
                  Float(maxZ) >= boxMinZ - 1e-4, Float(minZ) <= boxMaxZ + 1e-4 else { return false }
            let c0 = Int(((minX - 1e-5) / chunkSide).rounded(.down)), c1 = Int(((maxX + 1e-5) / chunkSide).rounded(.down))
            let r0 = Int(((minZ - 1e-5) / chunkSide).rounded(.down)), r1 = Int(((maxZ + 1e-5) / chunkSide).rounded(.down))
            for row in r0...r1 {
                for column in c0...c1 where wanted.contains(Map3DStreaming.Key(column: column, row: row)) {
                    let bounds = Map3DBaseMap.Bounds(
                        minX: Double(column) * chunkSide - 1e-5, minZ: Double(row) * chunkSide - 1e-5,
                        maxX: Double(column + 1) * chunkSide + 1e-5, maxZ: Double(row + 1) * chunkSide + 1e-5
                    )
                    if segmentTouchesBounds(a, b, bounds) { return true }
                }
            }
            return false
        }
        func oldHeight(at x: Double, _ z: Double, alongSegment from: Map3DBaseMap.Point, to: Map3DBaseMap.Point,
                       oldPoints: [Map3DPoint?], prevPoint: Map3DPoint?) -> Float? {
            for case let p? in oldPoints where abs(Double(p.x) - x) < 1e-3 && abs(Double(p.z) - z) < 1e-3 {
                return p.y
            }
            let dx = to.x - from.x, dz = to.z - from.z, lenSq = dx * dx + dz * dz
            guard lenSq > 1e-9 else { return oldPoints.compactMap({ $0 }).first?.y ?? prevPoint?.y }
            let target = ((x - from.x) * dx + (z - from.z) * dz) / lenSq
            var previous: (t: Double, y: Float)? = prevPoint.map { (((Double($0.x) - from.x) * dx + (Double($0.z) - from.z) * dz) / lenSq, $0.y) }
            for entry in oldPoints {
                guard let p = entry else {
                    previous = nil
                    continue
                }
                let t = ((Double(p.x) - from.x) * dx + (Double(p.z) - from.z) * dz) / lenSq
                if let prev = previous, target >= prev.t - 1e-6 && target <= t + 1e-6 {
                    let span = t - prev.t
                    let share = span > 1e-9 ? Float(min(max((target - prev.t) / span, 0), 1)) : 0
                    return prev.y + (p.y - prev.y) * share
                }
                previous = (t, p.y)
            }
            return nil
        }

        for batchIndex in batches.indices where batches[batchIndex].isOwnRoads == isOwnRoads {
            for roadIndex in batches[batchIndex].roads.indices {
                let road = batches[batchIndex].roads[roadIndex]
                guard road.maxX >= boxMinX - 1e-4, road.minX <= boxMaxX + 1e-4,
                      road.maxZ >= boxMinZ - 1e-4, road.minZ <= boxMaxZ + 1e-4 else { continue }
                let lift = Self.lift(of: road.kind) + 0.02
                let bridgeLevel = road.bridgeLevel
                var changed = false
                for runIndex in road.runs.indices {
                    let vertices = batches[batchIndex].roads[roadIndex].runs[runIndex].vertices
                    guard !vertices.isEmpty else { continue }
                    if pointTouchesWanted(vertices[0]) {
                        let next = vertices.count > 1 ? vertices[1] : vertices[0]
                        let len = max(0.01, ((next.x - vertices[0].x) * (next.x - vertices[0].x) + (next.z - vertices[0].z) * (next.z - vertices[0].z)).squareRoot())
                        let along = ((next.x - vertices[0].x) / len, (next.z - vertices[0].z) / len)
                        let h = streetLifeSurface(x: vertices[0].x, z: vertices[0].z, along: along, bridgeLevel: bridgeLevel, lift: lift)
                        batches[batchIndex].roads[roadIndex].runs[runIndex].first = h.map { Map3DPoint(Float(vertices[0].x), $0, Float(vertices[0].z)) }
                        changed = true
                    }
                    for index in 1..<vertices.count {
                        let previous = vertices[index - 1], point = vertices[index]
                        guard segmentTouchesWanted(previous, point) else { continue }
                        let oldSegment = batches[batchIndex].roads[roadIndex].runs[runIndex].segments[index - 1]
                        let prevStoredPoint: Map3DPoint? = index == 1
                            ? batches[batchIndex].roads[roadIndex].runs[runIndex].first
                            : (batches[batchIndex].roads[roadIndex].runs[runIndex].segments[index - 2].points.last ?? nil)
                        let startY: Float?
                        if inArea(previous.x, previous.z) {
                            if index == 1 {
                                let len = max(0.01, ((point.x - previous.x) * (point.x - previous.x) + (point.z - previous.z) * (point.z - previous.z)).squareRoot())
                                let along0 = ((point.x - previous.x) / len, (point.z - previous.z) / len)
                                startY = streetLifeSurface(x: previous.x, z: previous.z, along: along0, bridgeLevel: bridgeLevel, lift: lift)
                            } else {
                                let before = vertices[index - 2]
                                let prevLen = ((previous.x - before.x) * (previous.x - before.x) + (previous.z - before.z) * (previous.z - before.z)).squareRoot()
                                let prevAlong = prevLen > 0.01 ? ((previous.x - before.x) / prevLen, (previous.z - before.z) / prevLen) : (1.0, 0.0)
                                let endPrev = Map3DBaseMap.Point(x: before.x + (previous.x - before.x) * 1.0, z: before.z + (previous.z - before.z) * 1.0)
                                startY = streetLifeSurface(x: endPrev.x, z: endPrev.z, along: prevAlong, bridgeLevel: bridgeLevel, lift: lift)
                            }
                        } else {
                            startY = prevStoredPoint?.y
                        }
                        let bothInsideArea = inArea(previous.x, previous.z) && inArea(point.x, point.z)
                        let updated = streetLifeSegmentPoints(from: previous, to: point, startY: startY, bridgeLevel: bridgeLevel, lift: lift) { builder, x, z, along in
                            if bothInsideArea || inArea(x, z) {
                                return builder.streetLifeSurface(x: x, z: z, along: along, bridgeLevel: bridgeLevel, lift: lift)
                            }
                            return oldHeight(at: x, z, alongSegment: previous, to: point, oldPoints: oldSegment.points, prevPoint: prevStoredPoint)
                        }
                        batches[batchIndex].roads[roadIndex].runs[runIndex].segments[index - 1].points = updated
                        changed = true
                    }
                }
                if changed { dirty[batchIndex].insert(roadIndex) }
            }
        }
    }

    /// A point on the drawn ground `lift` over it, and (decision 263) over
    /// a level crossing's deck where one is.
    mutating func groundPoint(x: Double, z: Double, lift: Float) -> Map3DPoint {
        let ground = roadGround(at: Map3DBaseMap.Point(x: x, z: z), onDeck: false, beyond: 0)
        return Map3DPoint(Float(x), ground + lift + crossingLift(x: Float(x), z: Float(z)), Float(z))
    }

    /// The roads city buses run on: the main ones, through towns, not
    /// the motorways or the side streets.
    static let busRoutes: Set<Map3DBaseMap.RoadKind> = [.trunk, .primary, .secondary]

    /// The streets the evening garbage truck works (decision 437): the
    /// towns' own, not the main roads or the service ways.
    static let collectionRounds: Set<Map3DBaseMap.RoadKind> = [.secondary, .tertiary, .minor]

    /// How fast a road's vehicles go (`traffic.js`: its limit, 0.8 of it
    /// on a main road and 0.6 on a minor one, kept to 4.5–15 m/s; Taiwan's
    /// limits) and how many it has every 100 m each way in a busy town;
    /// `nil` for a road with none.
    static func traffic(_ kind: Map3DBaseMap.RoadKind) -> (speed: Float, perHundred: Float)? {
        func speed(_ limit: Float, minor: Bool) -> Float { min(15, max(4.5, limit * (minor ? 0.6 : 0.8) / 3.6)) }
        switch kind {
        case .motorway: return (speed(100, minor: false), 3)
        case .trunk: return (speed(70, minor: false), 4)
        case .primary: return (speed(50, minor: false), 4)
        case .secondary: return (speed(50, minor: false), 3.2)
        case .tertiary: return (speed(50, minor: false), 2.4)
        case .minor: return (speed(40, minor: true), 1.2)
        case .service: return nil
        }
    }

    /// Decision 259: a platform's waiting crowd on it, and outside it, on
    /// the side away from the track, the station's passengers coming and
    /// going.
    /// Decision 860: none outside an underground platform (`outside`
    /// false), over which the street runs.
    mutating func addStationLife(line: [Map3DPoint], offset: Float, width: Float, station: StationID, outside: Bool = true) {
        let top = line.map { $0 + Map3DPoint(0, Self.platformHeight + 0.01, 0) }
        guard let middle = Map3DStreetLife.Path(top), let platform = middle.shifted(offset) else { return }
        streetLife.spots.append(Map3DStreetLife.Spot(kind: .platform, path: platform, width: max(width / 2 - 0.6, 0.2), people: 0, station: station,
                                                     seed: lifeSeed(platform.points[0], salt: 262)))
        let side: Float = offset >= 0 ? 1 : -1
        guard outside, let outside = middle.shifted(offset + side * (width / 2 + 5)) else { return }
        // On the ground beside the station.
        var ground: [Map3DPoint] = []
        for point in outside.points { ground.append(groundPoint(x: Double(point.x), z: Double(point.z), lift: 0.05)) }
        guard let front = Map3DStreetLife.Path(ground) else { return }
        streetLife.spots.append(Map3DStreetLife.Spot(kind: .stationFront, path: front, width: 2.5, people: 0, station: station,
                                                     seed: lifeSeed(front.points[0], salt: 263)))
    }

    /// Decision 259: shoppers along a row of shops from `from` to `to`,
    /// more where the town is denser.
    mutating func addShopLife(from: Map3DPoint, to: Map3DPoint, density: Int) {
        guard target == .near, let path = Map3DStreetLife.Path([from, to]) else { return }
        let people = Int((path.length / 40 * Float(3 + 2 * density)).rounded())
        streetLife.spots.append(Map3DStreetLife.Spot(kind: .shops, path: path, width: 1.2, people: people, station: nil,
                                                     seed: lifeSeed(from, salt: 264)))
    }

    /// Decision 259: worshippers and visitors on a temple's forecourt.
    /// Decision 268: as wide and as many as the forecourt holds.
    mutating func addTempleLife(from: Map3DPoint, to: Map3DPoint, width: Float = 3, people: Int = 12) {
        guard target == .near, let path = Map3DStreetLife.Path([from, to]) else { return }
        streetLife.spots.append(Map3DStreetLife.Spot(kind: .temple, path: path, width: width, people: people, station: nil, seed: lifeSeed(from, salt: 265)))
    }
}
