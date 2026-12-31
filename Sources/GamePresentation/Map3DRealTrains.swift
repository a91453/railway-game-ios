import GameCore

/// Decision 339: the real timetables' trains (decision 304) on the 3D map
/// of a real-world game, on real track of their own.
///
/// Where they run is the 2D map's: ``RealTrainTraffic`` places each train
/// along its line's shape (``RealLineShape``) at a second of the game day,
/// from the same timetables, the High Speed Rail's day of trains and
/// Taiwan Railway's headways. The scene lays each line's shape where it
/// comes within its region, every ``spacing``, at the height of track along
/// it (``TrackRise``, decision 132) kept to the line's real bridges and
/// tunnels (``RealRailStructures``, decision 279): on viaducts over the
/// ground, out of sight in tunnels, and on the ground elsewhere. Each
/// frame, a train's cars are laid back from the place the timetable gives
/// along that track; a car in a tunnel, past the scene's edge or beside
/// the player's own track is not drawn.
///
/// The cars are decision 318's sets (``Map3DTrainSet``), each line's the
/// stock its trains are, as many cars as its trains have; within
/// ``Map3DTrainSet/reach(of:)`` of the eye a model, farther a box with a
/// band in the line's colour, as the player's trains. No label, follow or
/// ring: those stay the player's own trains' (decisions 314, 333, 334).
public struct Map3DRealTrains: Sendable {
    /// A train of a line: its set's key and how many cars.
    struct Formation: Hashable, Sendable {
        let key: String
        let cars: Int
        /// Decision 461: the set the line's odd-numbered trains are drawn
        /// as, a line two fleets share (the Songshan-Xindian line's C371
        /// and C381); `nil` for a line of one.
        var alternate: String? = nil
        /// Decision 1152 (continued): the formations some of the line's
        /// runs are drawn as instead, by the run's number in its set (the
        /// Hohi Line's ASO BOY! among its Kyushu Odan Limited Expresses);
        /// empty for a line whose runs all run its stock.
        var runs: [Int: Formation] = [:]
        /// Decision 1596: whether ``runs`` also picks the set a train of
        /// the line drawn after it is bought runs as, by the train's own
        /// number (``RealLineStock/setKeys(in:)``): Kansai's lines whose
        /// every fourth train runs a third fleet (decisions 1467, 1473,
        /// 1474). `false` where ``runs`` holds the runs of the line's day
        /// (the Hohi Line's, the Sanyo Shinkansen's), which a bought
        /// train's number is not.
        var runsFollowTrainNumber: Bool = false
    }

    /// A stretch of a line within the scene: how far along the line's
    /// shape each sample is (rising), where the rails a train runs on are
    /// there each way (``lanes``: the first for a train going up the
    /// line's km, the second down it; one and the same on single track),
    /// and whether a car there shows.
    struct Track: Sendable {
        let km: [Double]
        let lanes: [[Map3DPoint]]
        let shown: [[Bool]]
        /// Decision 1096: whether each sample lies inside a tunnel, for
        /// per-car sequential tunnel lighting near real-line portals.
        let tunnels: [[Bool]]
        let hasTunnels: Bool
        /// Decision 600: where each path of the trains' assignment
        /// (``RealRailDispatch/paths``) the line's trains take within the
        /// stretch runs, at the samples it spans.
        let routes: [Int: Route]
        /// From the first sample a car shows at to the last, if any.
        let shownKm: ClosedRange<Double>?

        /// Decision 600: a path at samples `start` on: its rails at each,
        /// and whether a car there shows; `nil` where it is not laid.
        struct Route: Sendable {
            let start: Int
            let points: [Map3DPoint?]
            let shown: [Bool]
            let tunnels: [Bool]

            init(start: Int, points: [Map3DPoint?], shown: [Bool], tunnels: [Bool]? = nil) {
                self.start = start
                self.points = points
                self.shown = shown
                self.tunnels = tunnels ?? Array(repeating: false, count: points.count)
            }

            func at(_ sample: Int) -> (point: Map3DPoint, shown: Bool, isTunnel: Bool)? {
                let index = sample - start
                guard points.indices.contains(index), let point = points[index] else { return nil }
                return (point, shown[index], tunnels[index])
            }
        }

        init(km: [Double], lanes: [[Map3DPoint]], shown: [[Bool]], routes: [Int: Route] = [:], tunnels: [[Bool]]? = nil) {
            self.km = km
            self.lanes = lanes
            self.shown = shown
            let resolvedTunnels = tunnels ?? shown.map { Array(repeating: false, count: $0.count) }
            self.tunnels = resolvedTunnels
            self.hasTunnels = resolvedTunnels.contains { $0.contains(true) } || routes.values.contains { $0.tunnels.contains(true) }
            self.routes = routes
            let any = km.indices.map { index in shown.contains { $0[index] } || routes.values.contains { $0.at(index)?.shown ?? false } }
            shownKm = any.firstIndex(of: true).flatMap { first in any.lastIndex(of: true).map { km[first]...km[$0] } }
        }

        /// One track both ways.
        init(km: [Double], points: [Map3DPoint], shown: [Bool], tunnels: [Bool]? = nil) {
            let resolved = tunnels ?? Array(repeating: false, count: shown.count)
            self.init(km: km, lanes: [points, points], shown: [shown, shown], tunnels: [resolved, resolved])
        }

        /// Whether the rails `km` along the line lie inside a tunnel.
        func isInTunnel(atKm km: Double, way: Double = 1, route: Int? = nil) -> Bool {
            guard hasTunnels, let first = self.km.first, let last = self.km.last, km >= first, km <= last else { return false }
            var lo = 0, hi = self.km.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if self.km[mid] <= km { lo = mid } else { hi = mid }
            }
            if let route, let path = routes[route], let a = path.at(lo), let b = path.at(hi) {
                return a.isTunnel || b.isTunnel
            }
            let lane = way >= 0 ? 0 : 1
            let laneTunnels = tunnels[lane]
            return laneTunnels[lo] || laneTunnels[hi]
        }

        /// The rails `km` along the line a train going `way` (up the km
        /// at 0 or more) runs on, if this stretch has it and a car there
        /// shows. Decision 600: on `route`, the path the train is assigned
        /// there, where the stretch has it; elsewhere on its side's.
        func point(atKm km: Double, way: Double = 1, route: Int? = nil) -> Map3DPoint? {
            guard let first = self.km.first, let last = self.km.last, km >= first, km <= last else { return nil }
            var lo = 0, hi = self.km.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if self.km[mid] <= km { lo = mid } else { hi = mid }
            }
            let span = self.km[hi] - self.km[lo]
            let share = Float(span > 0 ? (km - self.km[lo]) / span : 0)
            if let route, let path = routes[route], let a = path.at(lo), let b = path.at(hi) {
                guard a.shown, b.shown else { return nil }
                return a.point + (b.point - a.point) * share
            }
            let lane = way >= 0 ? 0 : 1
            let points = lanes[lane], shown = self.shown[lane]
            guard shown[lo], shown[hi] else { return nil }
            return points[lo] + (points[hi] - points[lo]) * share
        }
    }

    let traffic: RealTrainTraffic
    /// By line, as ``RealTrainTraffic/lines``.
    let tracks: [[Track]]
    /// Decision 600: by line, each train's legs on it the trains'
    /// assignment gives (``RealRailDispatch``), by its place's key
    /// (without the day before's `-`).
    let legs: [[String: [Leg]]]

    /// Decision 600: a stretch of a line, `km`, a train takes path `path`
    /// (``RealRailDispatch/paths``) over.
    struct Leg: Sendable, Equatable {
        let km: ClosedRange<Double>
        let path: Int
        /// Decision 2463: whether the path runs up the line's km.
        let isUp: Bool
    }
    let formations: [Formation]
    let stripes: [UInt32]

    /// How far apart the track's samples are, metres: ``TrackRise``'s.
    static let spacing = 8.0
    /// How far past the scene's region a line is laid, metres: a train
    /// coming into it shows whole.
    static let margin = 400.0
    /// How close to a line the player bought (decision 315) its real
    /// track is not laid, nor a car drawn, metres: there the player's
    /// track is the line, and the player's own trains run on it. Without
    /// the real tracks (``RealRailTracks``), how close to any of the
    /// player's track: the TRA demo's track, traced from another survey of
    /// the Yilan Line, lies up to 16 m from the timetables' shape of it,
    /// and none 16 to 32 m.
    static let playerClearance: Float = 16
    /// Decision 402: how close to the player's track a real track is not
    /// laid, nor a car drawn on it, metres: their beds would lie one on
    /// the other (``Map3DScene/Builder/bedTop``). The real line's other
    /// track, 4 m or more beside, is.
    static let overlap: Float = Map3DScene.Builder.bedTop
    /// Decision 742: how far beside the player's track a real track that
    /// runs the same way (within ``alongCosine``) is not laid, nor a car
    /// drawn on it, metres: the player's track, however it was laid (by
    /// hand, traced along the real line, or with a real station bought),
    /// stands for the real line's whole corridor there, as a bought line
    /// does (``playerClearance``). A real line's tracks lie up to 16 m
    /// from its centre line (the bought station's track) at most of the
    /// TRA's stations.
    static let corridor: Float = playerClearance
    /// Decision 742: and beside the player's platforms, where a real
    /// station's tracks spread wider: 32 m, all of the real tracks round
    /// 174 of the 182 TRA stations measured.
    static let stationCorridor: Float = 32
    /// Decision 742: how nearly the same way a real track runs as the
    /// player's to be beside it rather than crossing it: within 30°.
    static let alongCosine: Float = 0.866
    /// Decision 402: how far from a line's shape its real tracks are
    /// looked for, metres, at most how far apart the tracks of one line
    /// are (a line beside it, farther, is another), and how nearly along
    /// the shape a track runs to be the line's (the cosine of the angle).
    static let laneReach: Float = 30
    static let laneSpread: Float = 12
    static let laneAlong: Float = 0.866
    /// Decision 406: how far a train's track may move across from one
    /// sample to the next, metres: more is another track, which it keeps
    /// off while its own runs on (a sample along, 8 m, and a little).
    static let laneStep: Float = 10
    /// Decision 2418: a line's two tracks one over the other, as the
    /// Circular Line's two decks from Zhongyuan to Zhonghe: at most how
    /// far apart across they lie and at least how far one is over the
    /// other, metres, and how nearly the same way they run (the cosine of
    /// the angle, some 3.6°: a track crossing over another is no deck).
    static let stackAcross: Float = 1.5
    static let stackRise: Float = 3
    static let stackAlong: Float = 0.998
    /// Decision 402: the systems whose trains keep to the right, the
    /// metros and light rails (each of the site's `metro-network.json`
    /// routes runs on the right of its other way's); the TRA's, the High
    /// Speed Rail's and the forest railway's keep to the left. Decision
    /// 789: Finland's VR keeps to the right on its double track too.
    static let rightHand: Set<String> = ["mrt", "tymc", "ntdlrt", "ntalrt", "sanying", "krtc", "tmrt", "vr"]
    /// How far under the ground the track is in a tunnel, and over it on a
    /// viaduct, metres.
    static let tunnelDepth: Float = 3
    static let viaductHeight: Float = 4
    static let embankmentHeight: Float = 1.2
    /// A car, as the player's (``TrainCars/drawnCarLength``), in the
    /// line's km.
    static let carPitch = 0.020
    static let carLength = carPitch - Double(Map3DTrains.carGap) / 1_000

    /// CAR-GAP (decision 399, later): how long a car of `formation` is
    /// laid, in the line's km: the whole ``carPitch`` where it is drawn
    /// with `models` whose cars reach their couplers
    /// (``Map3DModelPack/touches(forType:count:)``), so two bodies stand
    /// the models' own gap apart (some 0.7 m an EMU's, 0.4 m the High
    /// Speed Rail's), not that and ``Map3DTrains/carGap`` more; otherwise
    /// ``carLength``, the boxes ``Map3DTrains/carGap`` apart.
    static func carLength(of formation: Formation, hasModels: Bool, models: Map3DModelPack?) -> Double {
        guard hasModels, let models, models.touches(forType: formation.key, count: formation.cars) else { return carLength }
        return carPitch
    }

    /// REAL-CAR-LENGTH (decision 399, later): a car of a real train as it
    /// is laid: how far back from the train's front it starts and how long
    /// it is, in the line's km, and its model in the pack where its set is
    /// drawn at its models' own lengths.
    struct LaidCar: Equatable, Sendable {
        let start: Double
        let length: Double
        let model: Int?
    }

    /// REAL-CAR-LENGTH (decision 399, later): the cars of `formation`
    /// front to back and the train's length end to end, in the line's km.
    /// Drawn with `models` whose set has its own lengths
    /// (``Map3DModelPack/layout(forType:count:)``), each car its model's
    /// own length, end to end, as the player's trains are: a High Speed
    /// Rail car 25.5 m, a Taipei Metro car 23.6 m, a Wenhu line car
    /// 13.8 m, not all stretched or squeezed to ``carPitch`` (a 12-car
    /// 700T 305 m, not 240). Otherwise a car each ``carPitch``,
    /// ``carLength(of:hasModels:models:)`` long, as before.
    static func cars(of formation: Formation, hasModels: Bool, models: Map3DModelPack?) -> (cars: [LaidCar], length: Double) {
        if hasModels, let models, let laid = models.layout(forType: formation.key, count: formation.cars), !laid.isEmpty {
            var cars: [LaidCar] = [], start = 0.0
            for car in laid {
                let length = Double(car.length) / 1_000
                cars.append(LaidCar(start: start, length: length, model: car.model))
                start += length + Double(car.gap) / 1_000
            }
            return (cars, start)
        }
        let length = carLength(of: formation, hasModels: hasModels, models: models)
        return ((0..<formation.cars).map { LaidCar(start: Double($0) * carPitch, length: length, model: nil) }, Double(formation.cars) * carPitch)
    }

    /// Decision 2463: whether a real train `km` along `line` going `way` runs
    /// with its locomotive behind (``RealForestRailway/isPushed(line:km:way:)``):
    /// the forest railway's alone.
    static func isPushed(_ line: RealTrainTraffic.Line, km: Double, way: Double) -> Bool {
        line.system == RealForestRailway.system && RealForestRailway.isPushed(line: line.line, km: km, way: way)
    }

    /// Decision 2463: `cars` as a pushed train has them, the last car first,
    /// over the same length.
    static func lastFirst(_ cars: [LaidCar]) -> [LaidCar] {
        let end = cars.last.map { $0.start + $0.length } ?? 0
        return cars.reversed().map { LaidCar(start: end - $0.start - $0.length, length: $0.length, model: $0.model) }
    }

    /// Decision 433: the key a train of `system`'s `key` set is drawn as,
    /// ``Map3DTrainSet/variant(of:number:locked:)``, but the C341 only on
    /// Taipei Metro's lines: Kaohsiung's, Taoyuan's and Taichung's metro
    /// trains are not C341s. Decision 461: the Taipei Metro's lines are
    /// drawn as their own fleets (``formation(system:line:)``), not split
    /// as the player's metro is; the other cities' are their own sets
    /// (decision 483: Kaohsiung's and Taichung's) or `metroGeneric`,
    /// which no variant splits.
    /// Decision 558: but the Wenhu line's trains split between its two
    /// fleets (``Map3DTrainSet/wenhuLine(number:)``).
    static func variantKey(system: String, key: String, number: Int, locked: Set<String> = []) -> String {
        if key == Map3DTrainSet.wenhu370Key { return Map3DTrainSet.wenhuLine(number: number) }
        return system == "trtc" ? key : Map3DTrainSet.variant(of: key, number: number, locked: locked)
    }

    /// Decision 435: the formation a train of a line of `system` whose
    /// trains are `line`, numbered `number`, is drawn as: its set
    /// ``variantKey(system:key:number:locked:)``, as many cars as the line's,
    /// but the EMU900 ten, as it always runs. Decision 560: and the EMU700
    /// eight, as it always runs.
    /// Decision 461: and a line's ``Formation/alternate`` for its
    /// odd-numbered trains. Decision 978: and the Kyushu Shinkansen's
    /// 800 series six, as it always runs. Decision 1152 (continued): and
    /// a run of its own (``Formation/runs``), as that run's. Decision
    /// 1457: and the Hanshin 5700 series four, as it always runs.
    /// Decision 1755: and the sets whose cars are fixed, as they always
    /// run (``fixedCars``): the 883 series' seven, the Kintetsu 9020's two.
    static func formation(of line: Formation, system: String, number: Int, locked: Set<String> = []) -> Formation {
        if let own = line.runs[number] { return own }
        let key = line.alternate.map { number % 2 != 0 ? $0 : line.key }
            ?? variantKey(system: system, key: line.key, number: number, locked: locked)
        let cars = key == "emu900" ? Map3DEMU900.sequence.count : key == "emu700" ? Map3DEMU700.formationCars
            : fixedCars[key] ?? line.cars
        return Formation(key: key, cars: cars)
    }

    /// The sets drawn with as many cars as they always run, whatever the
    /// line's formation: decision 978's 800 series, decision 1457's
    /// Hanshin 5700, and decision 1755's 883 series (a seven-car AO set
    /// on the Nippo Line, where the 885's six stood) and Kintetsu 9020.
    static let fixedCars: [String: Int] = [
        Map3DKyushu800.key: Map3DKyushu800.cars,
        Map3DHanshin5700.key: Map3DHanshin5700.cars,
        Map3DKyushu883.key: Map3DKyushu883.cars,
        Map3DKyushu783.key: Map3DKyushu783.cars,
        Map3DKeihan3000.key: Map3DKeihan3000.cars,
        Map3DKeihan13000.key: Map3DKeihan13000.cars,
        Map3DKintetsu9020.key: Map3DKintetsu9020.cars,
        Map3DNankai12000.key: Map3DNankai12000.cars,
        Map3DN700A.key: Map3DN700A.cars,
        Map3DKagoshimaTram9500.key: Map3DKagoshimaTram9500.cars,
        Map3DKumamotoTram1200.key: Map3DKumamotoTram1200.cars,
        Map3DNagasakiTram300.key: Map3DNagasakiTram300.cars,
        Map3DKyushu305.key: Map3DKyushu305.cars,
    ]

    /// The formation the train at `place` (its key in
    /// ``RealTrainTraffic/places(of:at:on:dayBefore:)``) of a line whose
    /// trains are `line` is drawn as: decision 532, a Taiwan Railway
    /// train's by its model (``traFormation(model:)``); any other
    /// ``formation(of:system:number:locked:)`` by its number.
    /// Decision 561: and a Taoyuan Airport MRT express trip
    /// (``RealTrainTraffic/isExpress(place:)``), the 2000's five cars.
    static func formation(of line: Formation, system: String, place: String, train: String? = nil, locked: Set<String> = []) -> Formation {
        if system == "vr", let train { return finland(train: train) }
        let number = Map3DTrainSet.number(ofRealTrain: place)
        if system == "tymc", RealTrainTraffic.isExpress(place: place) {
            return Formation(key: Map3DTrainSet.taoyuanAirport2000Key, cars: 5)
        }
        if system == "tra", let model = RealTrainTraffic.traModel(ofPlace: place), let own = traFormation(model: model) {
            return formation(of: own, system: system, number: number, locked: locked)
        }
        return formation(of: line, system: system, number: number, locked: locked)
    }

    /// Each line's trains (decision 339): as many cars as `Railway/`
    /// rail-3d's formations give its trains (`integration/formations.js`
    /// `baseFormation`), each the game's set for that stock, or the nearest
    /// set it has.
    static func formation(system: String, line: RealOperationLine) -> Formation {
        formation(system: system, id: line.id, name: line.name)
    }

    /// Decision 536: the same, of a line known by its id (`R_XBT`) and
    /// name (`內灣線`) alone: a real line the company bought
    /// (``RealLineStock``), drawn as the trains it had before.
    static func formation(system: String, id: String, name: String) -> Formation {
        // SPLIT-HOTSPOTS-2: each place's systems in a file of its own,
        // Map3DRealTrainsTaiwan.swift, …HongKong, …Japan and …Finland.
        taiwanFormation(system: system, id: id, name: name)
            ?? hongKongFormation(system: system, id: id, name: name)
            ?? japanFormation(system: system, id: id, name: name)
            ?? finlandFormation(system: system, id: id, name: name)
            // A system the game has no set for: boxes.
            ?? Formation(key: "", cars: 3)
    }

    /// The lines of `traffic` laid in the scene `builder` builds, clear of
    /// `snapshot`'s track (all of it: the real lines are laid past the
    /// scene's edge). Decision 402: with `railTracks`, each real track of
    /// their systems as it runs, at its height, but within ``overlap`` of
    /// the player's track or ``playerClearance`` of a line in `bought`
    /// (its system, as `traffic`'s lines name it, and shape); without,
    /// one track along each line's shape (decision 339).
    /// Decision 600: with `railTracks`' assignment (``RealRailTracks/dispatch``)
    /// and `operations`' timetables, each bound train on the path it is
    /// assigned from station to station.
    init(traffic: RealTrainTraffic, structures: RealRailStructures?, railTracks: RealRailTracks? = nil,
         operations: RealRailwayOperations? = nil,
         bought: [(system: String, shape: [RealRailways.Coordinate])] = [], frame: RealWorldFrame, snapshot: RailwaySnapshot,
         builder: inout Map3DScene.Builder, key: Map3DSharedBuild.RealKey? = nil) {
        self.traffic = traffic
        formations = traffic.lines.map { Self.formation(system: $0.system, line: $0.line) }
        stripes = traffic.lines.map { Map3DColor.rgb(UInt32($0.color.red) << 16 | UInt32($0.color.green) << 8 | UInt32($0.color.blue)) }
        // Decision 876: the network's edges by their boxes (the scene's
        // builds keep them), each hashed only when a real track comes
        // near it: a block no longer hashes every point of the network.
        let shared = builder.shared, originX = builder.originX, originY = builder.originY
        func scene(_ c: WorldCoordinate) -> Map3DPoint {
            Map3DScene.Builder.point(x: Double(c.x), y: Double(c.y), height: Double(c.z), originX: originX, originY: originY)
        }
        let edges = snapshot.edges
        let player = PlayerTrack(boxes: shared.edgeBoxes(of: snapshot, originX: originX, originY: originY, point: scene)) { edge in
            edges[edge].geometry.points.map(scene)
        }
        let platforms = PlayerTrack(snapshot.platforms.map { $0.points.map(builder.point) })
        func site(_ system: String) -> String { RealRailwayOperations.siteSystems[system] ?? system }
        guard let railTracks else {
            legs = traffic.lines.map { _ in [:] }
            tracks = traffic.lines.map { line in
                Self.stretches(of: line, frame: frame, region: builder.region).compactMap { stretch in
                    builder.realTrack(stretch, system: site(line.system), structures: structures, frame: frame, clearOf: player)
                }
            }
            return
        }
        var boughtTrack: [String: PlayerTrack] = [:]
        for line in bought {
            let points = line.shape.map { coordinate in
                let at = frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude)
                return builder.point(x: at.x, y: at.y, height: 0)
            }
            boughtTrack[site(line.system), default: PlayerTrack([])].add(points)
        }
        let laid = builder.realTracks(railTracks, systems: Set(traffic.lines.map { site($0.system) }), frame: frame, clearOf: player,
                                      platforms: platforms, bought: boughtTrack,
                                      boxes: key.map { shared.trackBoxes(of: railTracks, key: $0, frame: frame) })
        let dispatch = railTracks.dispatch
        let legs = traffic.lines.map { line -> [String: [Leg]] in
            guard let dispatch, let operations else { return [:] }
            // Decision 876: a line's trains' legs are the same whatever
            // the region.
            func made() -> [String: [Leg]] { Self.legs(of: line, traffic: traffic, dispatch: dispatch, operations: operations) }
            return key.map { shared.legs(of: line, key: $0, make: made) } ?? made()
        }
        self.legs = legs
        tracks = traffic.lines.enumerated().map { index, line in
            let system = site(line.system)
            // Each path the line's trains take, over the stretch of the
            // line they take it.
            var spans: [Int: ClosedRange<Double>] = [:]
            for leg in legs[index].values.joined() {
                spans[leg.path] = spans[leg.path].map { min($0.lowerBound, leg.km.lowerBound)...max($0.upperBound, leg.km.upperBound) } ?? leg.km
            }
            let routes = dispatch.map { dispatch in
                spans.sorted { $0.key < $1.key }.map { path, km in
                    (path: path, km: km, runs: Dictionary(grouping: dispatch.paths[path], by: \.track).mapValues { runs in
                        runs.map { Float(min($0.from, $0.to))...Float(max($0.from, $0.to)) }
                    }, course: line.system == RealForestRailway.system
                        ? Course(dispatch.paths[path], of: railTracks, up: legs[index].values.joined().first { $0.path == path }?.isUp ?? true) : nil)
                }
            } ?? []
            let courseSegments = routes.contains { $0.course != nil } ? laid.segments(ofSystem: system) : [:]
            return Self.stretches(of: line, frame: frame, region: builder.region).compactMap { stretch in
                laid.track(along: stretch, system: system, routes: routes, courseSegments: courseSegments, builder: builder)
            }
        }
    }

    /// Decision 600: the legs of each train of `line` the assignment binds
    /// (``RealRailDispatch/legs(system:number:stops:first:last:)``) on the
    /// line: from one of its stations to the next, both the line's.
    /// Taiwan Railway's trains by their model and number, the High Speed
    /// Rail's by their run.
    static func legs(of line: RealTrainTraffic.Line, traffic: RealTrainTraffic, dispatch: RealRailDispatch,
                     operations: RealRailwayOperations) -> [String: [Leg]] {
        let system = RealRailwayOperations.siteSystems[line.system] ?? line.system
        var kmByName: [String: Double] = [:]
        for (station, km) in zip(line.line.stations, line.stationKm) where kmByName[RealRailDispatch.key(station.name)] == nil {
            kmByName[RealRailDispatch.key(station.name)] = km
        }
        func onLine(_ legs: [RealRailDispatch.Leg]?) -> [Leg]? {
            let found = (legs ?? []).compactMap { leg -> Leg? in
                guard let a = kmByName[leg.from], let b = kmByName[leg.to], a != b else { return nil }
                return Leg(km: min(a, b)...max(a, b), path: leg.path, isUp: a < b)
            }
            return found.isEmpty ? nil : found
        }
        var found: [String: [Leg]] = [:]
        switch line.schedule {
        case .week:
            guard let week = operations.weekSchedule(forSystem: RealTrainTraffic.traSchedule) else { break }
            var lineKm: [String: Double] = [:]
            for (station, km) in zip(line.line.stations, line.stationKm) where lineKm[station.name] == nil { lineKm[station.name] = km }
            for train in week.trains {
                let key = RealTrainTraffic.traKey(model: train.model, number: train.number)
                guard found[key] == nil, RealTrainTraffic.traRun(train, kmByName: lineKm) != nil, let first = train.stops.first,
                      let last = train.stops.last else { continue }
                found[key] = onLine(dispatch.legs(system: system, number: train.number, stops: train.stops.map { ($0.name, $0.stops) },
                                                  first: first.departure, last: last.arrival))
            }
        case .daily(let runs):
            guard let numbers = runs.numbers, let day = operations.schedule(forSystem: line.system) else { break }
            var trains: [String: RealDailySchedule.Train] = [:]
            for train in day.trains where trains[train.number] == nil { trains[train.number] = train }
            for (index, number) in numbers.enumerated() {
                guard let train = trains[number], let first = train.stops.first, let last = train.stops.last else { continue }
                found[runs.key(index)] = onLine(dispatch.legs(system: system, number: number, stops: train.stops.map { ($0.name, $0.stops) },
                                                              first: first.departureSecond, last: last.arrivalSecond))
            }
        default:
            break
        }
        return found
    }

    /// Decision 358: a real line is laid in windows of this many
    /// kilometres along it, each the same whatever the region asking for
    /// it, so chunks built apart (``Map3DStreaming``) meet as the whole
    /// scene's do; and its heights found over this much more of the line
    /// either side of a window, so a window's ends rise and fall as its
    /// neighbours' do.
    static let window = 4.0
    static let windowContext = 0.5

    /// A window of a line's shape: its points (world points, and how far
    /// along the shape each is), no closer than a centimetre, reaching
    /// ``windowContext`` past `core`, the kilometres it is laid over.
    struct Stretch {
        let points: [(point: WorldVector, km: Double)]
        let core: ClosedRange<Double>
    }

    /// The windows of `line`'s shape (``window``) with a point within
    /// ``margin`` of `region`, or next to one, or that run through there.
    static func stretches(of line: RealTrainTraffic.Line, frame: RealWorldFrame, region: WorldRegion) -> [Stretch] {
        let margin = Self.margin * Double(WorldCoordinate.unitsPerMetre)
        func near(_ p: WorldVector) -> Bool {
            p.x >= region.minX - margin && p.x <= region.maxX + margin && p.y >= region.minY - margin && p.y <= region.maxY + margin
        }
        let points = line.shape.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
        let km = line.shape.cumulativeKm
        func window(_ index: Int) -> Int { Int((km[index] / Self.window).rounded(.down)) }
        // A point is wanted beside one that is near, so the line runs to
        // the margin's edge.
        var windows = Set<Int>()
        for index in points.indices where near(points[index]) {
            for neighbour in max(0, index - 1)...min(points.count - 1, index + 1) { windows.insert(window(neighbour)) }
        }
        // Decision 2275 (2244 did it only of points two windows apart): and
        // each one a straight stretch between two points crosses near the
        // region, neither of which need be near: the High Speed Rail's shape
        // has none for kilometres either side of seven of its stations.
        let box = Map3DBaseMap.Bounds(minX: region.minX - margin, minZ: region.minY - margin, maxX: region.maxX + margin, maxZ: region.maxY + margin)
        for index in points.indices.dropLast() {
            let a = points[index], b = points[index + 1], length = (b - a).length
            // Two points in one place, as real shapes have, are no stretch.
            guard length > 0, let (from, to) = Map3DScene.Builder.clipSegment(.init(x: a.x, z: a.y), .init(x: b.x, z: b.y), to: box) else { continue }
            func at(_ p: Map3DBaseMap.Point) -> Int {
                Int(((km[index] + (km[index + 1] - km[index]) * (WorldVector(x: p.x, y: p.z) - a).length / length) / Self.window).rounded(.down))
            }
            windows.formUnion(at(from)...max(at(from), at(to)))
        }
        return windows.sorted().compactMap { window in
            let core = Double(window) * Self.window...Double(window + 1) * Self.window
            let reach = (core.lowerBound - Self.windowContext)...(core.upperBound + Self.windowContext)
            var stretch: [(point: WorldVector, km: Double)] = []
            for index in points.indices {
                // The points within reach, and the one either side, so
                // the stretch spans it.
                let kept = reach.contains(km[index]) || (index + 1 < points.count && km[index] < reach.lowerBound && km[index + 1] >= reach.lowerBound)
                    || (index > 0 && km[index] > reach.upperBound && km[index - 1] <= reach.upperBound)
                guard kept else { continue }
                if stretch.last.map({ (points[index] - $0.point).length >= 0.64 }) ?? true { stretch.append((points[index], km[index])) }
            }
            return stretch.count > 1 ? Stretch(points: stretch, core: core) : nil
        }
    }

    /// Where the player's track runs, for what stays clear of it.
    struct PlayerTrack {
        static let cell: Float = 32
        var segments: [Int64: [(Map3DPoint, Map3DPoint)]] = [:]
        /// Decision 876: the lines hashed only when something asks near
        /// them; `nil` when every line is in ``segments``.
        private var lines: Lines?

        init(_ lines: [[Map3DPoint]]) {
            for line in lines { add(line) }
        }

        /// Decision 876: the lines `line` gives (as many as `boxes`, each
        /// within its box), a line hashed when a point within ``square``
        /// of its box is first asked about, so what is asked of a few
        /// places reads the lines near them, not all. The answers are
        /// those of ``init(_:)`` with every line.
        init(boxes: [Box], line: @escaping (Int) -> [Map3DPoint]) {
            lines = Lines(boxes: boxes, line: line)
        }

        /// The box of a line's points, seen from above; none of no points.
        struct Box: Sendable {
            var minX = Float.infinity, minZ = Float.infinity, maxX = -Float.infinity, maxZ = -Float.infinity

            init(_ line: [Map3DPoint]) {
                for point in line {
                    minX = min(minX, point.x); maxX = max(maxX, point.x)
                    minZ = min(minZ, point.z); maxZ = max(maxZ, point.z)
                }
            }
        }

        /// Decision 876: lines hashed a square of the map at a time.
        final class Lines {
            /// How many cells (``PlayerTrack/cell``) a square is across:
            /// 512 m, a chunk's side.
            static let cells = 16
            let boxes: [Box]
            let line: (Int) -> [Map3DPoint]
            private var hashed: [Bool]
            private var squares = Set<Int64>()
            private var track = PlayerTrack([])

            init(boxes: [Box], line: @escaping (Int) -> [Map3DPoint]) {
                self.boxes = boxes
                self.line = line
                hashed = Array(repeating: false, count: boxes.count)
            }

            /// The segments through cell (`column`, `row`): every line
            /// whose box touches the cell's square is hashed first. A
            /// segment through the cell is of a line whose box holds it.
            func segments(_ column: Int, _ row: Int) -> [(Map3DPoint, Map3DPoint)] {
                let squareColumn = Int((Double(column) / Double(Self.cells)).rounded(.down))
                let squareRow = Int((Double(row) / Double(Self.cells)).rounded(.down))
                if squares.insert(PlayerTrack.key(squareColumn, squareRow)).inserted {
                    let side = Float(Self.cells) * PlayerTrack.cell
                    let minX = Float(squareColumn) * side, minZ = Float(squareRow) * side
                    for index in boxes.indices where !hashed[index] {
                        let box = boxes[index]
                        guard box.maxX >= minX, box.minX <= minX + side, box.maxZ >= minZ, box.minZ <= minZ + side else { continue }
                        hashed[index] = true
                        track.add(line(index))
                    }
                }
                return track.segments[PlayerTrack.key(column, row)] ?? []
            }
        }

        /// The segments through cell (`column`, `row`).
        private func through(_ column: Int, _ row: Int) -> [(Map3DPoint, Map3DPoint)] {
            lines?.segments(column, row) ?? segments[Self.key(column, row)] ?? []
        }

        mutating func add(_ line: [Map3DPoint]) {
            for (a, b) in zip(line, line.dropFirst()) {
                let low = (x: min(a.x, b.x), z: min(a.z, b.z)), high = (x: max(a.x, b.x), z: max(a.z, b.z))
                for column in Self.index(low.x)...Self.index(high.x) {
                    for row in Self.index(low.z)...Self.index(high.z) {
                        segments[Self.key(column, row), default: []].append((a, b))
                    }
                }
            }
        }

        static func index(_ v: Float) -> Int { Int((v / cell).rounded(.down)) }
        static func key(_ column: Int, _ row: Int) -> Int64 { Int64(column) << 32 | Int64(UInt32(bitPattern: Int32(row))) }

        /// Whether scene point `p` is within `reach` of the track, seen
        /// from above (`reach` at most ``cell``).
        func isNear(_ p: Map3DPoint, within reach: Float) -> Bool {
            let column = Self.index(p.x), row = Self.index(p.z)
            for c in column - 1...column + 1 {
                for r in row - 1...row + 1 {
                    for (a, b) in through(c, r) {
                        let ax = b.x - a.x, az = b.z - a.z
                        let squared = ax * ax + az * az
                        let t = squared > 0 ? max(0, min(1, ((p.x - a.x) * ax + (p.z - a.z) * az) / squared)) : 0
                        let dx = a.x + ax * t - p.x, dz = a.z + az * t - p.z
                        if dx * dx + dz * dz < reach * reach { return true }
                    }
                }
            }
            return false
        }

        /// Whether scene point `p`, on a track running `dx`, `dz` (seen
        /// from above, either way), lies within `reach` of a piece of the
        /// track that runs nearly the same way (within ``alongCosine``):
        /// beside it along the same corridor, not crossing it.
        func runsAlong(_ p: Map3DPoint, dx: Float, dz: Float, within reach: Float) -> Bool {
            let way = (dx * dx + dz * dz).squareRoot()
            guard way > 0 else { return false }
            let column = Self.index(p.x), row = Self.index(p.z)
            for c in column - 1...column + 1 {
                for r in row - 1...row + 1 {
                    for (a, b) in through(c, r) {
                        let ax = b.x - a.x, az = b.z - a.z
                        let squared = ax * ax + az * az
                        guard squared > 0, abs(ax * dx + az * dz) >= Map3DRealTrains.alongCosine * squared.squareRoot() * way else { continue }
                        let t = max(0, min(1, ((p.x - a.x) * ax + (p.z - a.z) * az) / squared))
                        let ex = a.x + ax * t - p.x, ez = a.z + az * t - p.z
                        if ex * ex + ez * ez < reach * reach { return true }
                    }
                }
            }
            return false
        }
    }

    // MARK: - Each frame

    /// Where the rails of line `index` a train going `way` (1 up the
    /// line's km, -1 down) runs on are `km` along it, on the path its
    /// assignment binds it to there (`bound`, decision 600); `ring`: the
    /// ring's length, round which `km` is taken. `nil` where no car
    /// shows (a tunnel, past the scene, beside the player's track).
    func railPoint(line index: Int, atKm km: Double, way: Double, ring: Double?, bound: [Leg]?) -> Map3DPoint? {
        var km = km
        if let ring, ring > 0 { km = (km.truncatingRemainder(dividingBy: ring) + ring).truncatingRemainder(dividingBy: ring) }
        let route = bound?.first { $0.km.contains(km) }?.path
        for track in tracks[index] {
            if let point = track.point(atKm: km, way: way, route: route) { return point }
        }
        return nil
    }

    func isInTunnel(line index: Int, atKm km: Double, way: Double, ring: Double?, bound: [Leg]?) -> Bool {
        var km = km
        if let ring, ring > 0 { km = (km.truncatingRemainder(dividingBy: ring) + ring).truncatingRemainder(dividingBy: ring) }
        let route = bound?.first { $0.km.contains(km) }?.path
        for track in tracks[index] where track.hasTunnels {
            if track.isInTunnel(atKm: km, way: way, route: route) { return true }
        }
        return false
    }

    /// The real trains at second `second` of the game day `day` seen from
    /// `eye`, added to `frame`: the models of `models` within reach, the
    /// rest boxes; at most ``RealTrainTraffic/mostDrawn`` trains. Decision
    /// 417: the far models and boxes from `reach` of their distances.
    /// Decision 1864: with `sight`, a train the camera cannot show is left
    /// out whole; it still counts toward the most drawn, so the others are
    /// the same ones.
    public func add(to frame: inout Map3DTrains.Frame, second: Double, day: RealServiceDay, dayBefore: RealServiceDay,
                    models: Map3DModelPack?, eye: Map3DPoint?, reach: Map3DModelReach = .standard,
                    sight: Map3DTrains.Sight? = nil) {
        var drawn = 0
        for (index, line) in traffic.lines.enumerated() where !tracks[index].isEmpty {
            let lineFormation = formations[index], stripe = stripes[index]
            let hasModels = models?.models(forType: lineFormation.key) != nil
            let hasTrackTunnels = tracks[index].contains(where: \.hasTunnels)
            let ring = line.ringKm ?? line.shape.lengthKm
            let isRing = line.ringKm != nil
            for place in traffic.places(of: line, at: second, on: day, dayBefore: dayBefore) {
                guard drawn < RealTrainTraffic.mostDrawn else { return }
                // Decision 408: half the high-speed trains the N700S-G
                // (decision 979: the owner's old N700S), by their run on
                // the day's timetable.
                // Decision 338 (second later): none while the pack is locked.
                // Decision 433: and half the Taipei Metro's the C341.
                // Decision 435: and the Taiwan Railway's local trains three
                // ways.
                // Decision 511: and the DR3100's trains its own.
                let formation = Self.formation(of: lineFormation, system: line.system, place: place.key,
                                               train: traffic.trainName(of: line, place: place.key), locked: models?.locked ?? [])
                let hasModels = formation.key == lineFormation.key ? hasModels : models?.models(forType: formation.key) != nil
                let way: Double = RealTrainRun.way(from: place.km, to: place.towardKm, ringKm: isRing ? ring : nil) >= 0 ? 1 : -1
                // CAR-GAP: a set whose models reach their couplers end to
                // end, the gap between two bodies the models' own.
                // REAL-CAR-LENGTH: and each car its model's own length.
                let (inOrder, length) = Self.cars(of: formation, hasModels: hasModels, models: models)
                // Decision 2463: last car first, each turned round, where
                // the locomotive pushes.
                let pushed = Self.isPushed(line, km: place.km, way: way)
                let cars = pushed ? Self.lastFirst(inOrder) : inOrder
                // Its middle where the timetable has it; held at the line's
                // end, its front there.
                var front = place.km + way * length / 2
                if !isRing { front = min(max(front, 0), ring) }
                // Most are in a tunnel or off the scene: those, at once.
                let span = min(front, front - way * length)...max(front, front - way * length)
                guard isRing || tracks[index].contains(where: { $0.shownKm?.overlaps(span) ?? false }) else { continue }
                var shown = false
                // Decision 600: its legs, where the assignment binds it.
                let bound = legs[index][place.key.hasPrefix("-") ? String(place.key.dropFirst()) : place.key]
                for (car, laid) in cars.enumerated() {
                    func at(_ km: Double) -> Map3DPoint? {
                        railPoint(line: index, atKm: km, way: way, ring: isRing ? ring : nil, bound: bound)
                    }
                    let start = front - way * laid.start
                    guard let a = at(start), let b = at(start - way * laid.length) else { continue }
                    let along = (a - b).length
                    guard along > 1 else { continue }
                    if !shown, let sight, !sight.mayShow(a, length: Float(length * 1_000)) {
                        shown = true
                        break
                    }
                    if car == 0 {
                        frame.passingTargets.append(TrainPassingTarget(
                            id: "real:\(index):\(place.key)",
                            nose: a,
                            forward: a - b
                        ))
                    }
                    shown = true
                    let base = (a + b) * 0.5
                    let bed = Map3DPoint(0, 0.05 - Map3DScene.Builder.bedDrop, 0)
                    frame.shadows.addShadow(
                        inner: Map3DMesh.footprint(centre: base + bed, forward: a - b, length: along, width: Map3DTrains.carWidth),
                        outer: Map3DMesh.footprint(centre: base + bed, forward: a - b, length: along + 1, width: Map3DTrains.carWidth + 1),
                        darkness: 0.38)
                    let unit = pushed ? cars.count - 1 - car : car
                    if let models, hasModels, let eye,
                       let near = laid.model ?? models.modelIndex(forType: formation.key, carIndex: unit, count: formation.cars),
                       // Decision 408: past its set's reach, its far set's car.
                       let model = models.model(near, forType: formation.key, count: formation.cars, at: (base - eye).length, reach: reach) {
                        let turned = models.isTurned(forType: formation.key, carIndex: unit, count: cars.count) != pushed
                        var carInstance = Map3DTrains.instance(of: models.models[model], index: model, from: turned ? a : b, to: turned ? b : a,
                                                               stripe: stripe)
                        if hasTrackTunnels {
                            carInstance.tunnelImmersion = Map3DTrainTunnelLighting.carImmersion(
                                frontKm: start,
                                backKm: start - way * laid.length,
                                way: way,
                                lineLengthKm: ring,
                                isRing: isRing
                            ) { sampleKm in
                                isInTunnel(line: index, atKm: sampleKm, way: way, ring: isRing ? ring : nil, bound: bound)
                            }
                        }
                        frame.instances.append(carInstance)
                        frame.addEnds(ofCar: car, count: cars.count, turned: turned)
                        frame.addBoardCar(of: .real(line: index, key: place.key, km: place.km, towardKm: place.towardKm), distance: (base - eye).length)
                        continue
                    }
                    frame.boxes.addBox(base: base + Map3DPoint(0, 0.3, 0), forward: a - b, length: along, width: Map3DTrains.carWidth,
                                       height: Map3DTrains.carHeight - 0.3, top: Map3DTrains.roof, side: Map3DTrains.body)
                    frame.boxes.addBox(base: base + Map3DPoint(0, 1.0, 0), forward: a - b, length: along + 0.04,
                                       width: Map3DTrains.carWidth + 0.04, height: 0.45, top: stripe, side: stripe)
                }
                if shown { drawn += 1 }
            }
        }
    }
}

// MARK: - The real track

extension Map3DScene.Builder {
    /// Decision 976: the real lines' track drawn, kept while the scene is
    /// built (``LayerStates/realTrains``).
    struct RealTrainState {
        /// Decision 941 (later, LEVEL-CROSSING-REAL-MAP): the real lines'
        /// track laid on the ground, for where a road crosses it on the
        /// level (``addRealLevelCrossings()``).
        var realSurfaceLines: [[Map3DPoint]] = []
        /// Decision 1901: the light rails' and street trams'
        /// (``embeddedRealSystems``), apart from the railways': where a
        /// road crosses them there are no barriers and no bells.
        var realLightRailLines: [[Map3DPoint]] = []
        /// Decision 339: the 64 m cells the real lines' track runs through
        /// above the ground, which keep no city lot.
        var realTrackCells = Set<ChunkKey>()
        /// Decision 625: the real lines' track drawn (decision 402), each
        /// lane where a car shows, for the room the exterior studies keep.
        var realTrackLines: [[Map3DPoint]] = []
    }

    /// Decisions 941 (later) and 1901: keeps `line`, a real line's track
    /// laid on the ground, for where a road crosses it on the level: a
    /// light rail's or a street tram's apart from a railway's.
    private mutating func recordRealSurfaceLine(_ line: [Map3DPoint], isLightRail: Bool) {
        if isLightRail {
            state.realTrains.realLightRailLines.append(line)
        } else {
            state.realTrains.realSurfaceLines.append(line)
        }
    }

    /// Decision 339: the real line through `stretch` (world points and how
    /// far along the line each is), every ``Map3DRealTrains/spacing``
    /// metres at the height ``TrackRise`` gives it, kept to `system`'s
    /// structures; laid as track (its viaducts, its surface and nothing in
    /// its tunnels) but within ``Map3DRealTrains/playerClearance`` of
    /// `player`'s track. Returns where cars on it are drawn, or `nil` for
    /// a stretch too short to lay.
    mutating func realTrack(_ window: Map3DRealTrains.Stretch, system: String, structures: RealRailStructures?,
                            frame: RealWorldFrame, clearOf player: Map3DRealTrains.PlayerTrack) -> Map3DRealTrains.Track? {
        let stretch = window.points
        let path = WorldPath(stretch.map(\.point))
        guard path.points.count == stretch.count, path.length > 0 else { return nil }
        let carried = structures?.stretches(along: path, frame: frame, system: system) ?? []
        let viaduct = Map3DViaduct(system: system)
        let gauges = Map3DTrackGauge.drawn(realLine: system, map: look.gauge)
        // HIGH-SPEED-PROFILE (decision 1045): a high-speed line's smoothed
        // as it is laid when bought, at its grades in turn; not taut, as
        // each window would be pulled between its own ends.
        let smooth = viaduct == .highSpeed
        let embedded = Self.embeddedRealSystems.contains(system)
        let grades = system == "sanyoshinkansen" || system == "tokaidoshinkansen" ? [0.015, RealWorldDemo.rulingGrade] : [RealWorldDemo.rulingGrade]
        var rise: TrackRise?
        for grade in grades where rise == nil {
            rise = TrackRise(path: path, ground: { Double(ground(x: $0.x, y: $0.y)) * Self.metre }, water: { _ in false }, levels: [],
                             grade: grade, carried: carried, smooth: smooth)
        }
        let spacing = Map3DRealTrains.spacing * Self.metre
        let sampled = rise?.distances ?? stride(from: 0, through: path.length, by: spacing).map { $0 } + [path.length]
        // How far along the line each sample is.
        var along: [Double] = []
        var segment = 0
        for distance in sampled {
            while segment + 1 < path.distances.count - 1, path.distances[segment + 1] < distance { segment += 1 }
            let a = path.distances[segment], b = path.distances[segment + 1]
            let share = b > a ? min(max((distance - a) / (b - a), 0), 1) : 0
            along.append(stretch[segment].km + (stretch[segment + 1].km - stretch[segment].km) * share)
        }
        // Decision 358: laid over the window's core, from the last sample
        // at or before its start to the first at or after its end, so the
        // windows either side meet it.
        let first = along.lastIndex { $0 <= window.core.lowerBound } ?? 0
        let last = along.firstIndex { $0 >= window.core.upperBound } ?? (along.count - 1)
        guard first < last else { return nil }
        let laid = first...last
        let distances = Array(sampled[laid])
        var km: [Double] = [], points: [Map3DPoint] = [], kinds: [TrackSectionKind] = [], shown: [Bool] = []
        for (index, distance) in zip(laid, distances) {
            km.append(along[index])
            let at = path.point(at: distance)
            let flat = point(x: at.x, y: at.y, height: 0)
            let drawn = drawnGround(x: flat.x, z: flat.z)
            let height = rise.map { Float($0.heights[index] / Self.metre) } ?? drawn
            let under = rise.map { Float($0.ground[index] / Self.metre) } ?? drawn
            let inTunnel = height < under - Map3DRealTrains.tunnelDepth
                || carried.contains { $0.kind == .tunnel && $0.range.contains(distance) && height < under }
            var rail = Map3DPoint(flat.x, max(height, drawn), flat.z) + Self.lifted
            let lift = max(height, drawn) - drawn
            var kind: TrackSectionKind = inTunnel ? .tunnel : lift > Map3DRealTrains.viaductHeight ? .viaduct
                : lift > Map3DRealTrains.embankmentHeight ? .embankment : .surface
            // Decision 1055 / 1196: a street tram's rails on the level lie flush
            // in the unified roadbed's surface.
            if embedded, kind.isGroundLevel,
               let top = streetFlushTop(at: Map3DBaseMap.Point(x: Double(flat.x), z: Double(flat.z)), near: rail.y) {
                rail.y = top + Self.embeddedFlushLift
                kind = .surface
            }
            // Decision 407: a railway's bridge over a river, its truss.
            if viaduct == .railway, kind == .viaduct || kind == .embankment, isOverWater(rail) { kind = .bridge }
            kinds.append(kind)
            points.append(rail)
            shown.append(!inTunnel && !player.isNear(rail, within: Map3DRealTrains.playerClearance))
        }
        // Laid in runs of one kind, every other sample, where a car shows.
        var run: [Int] = []
        func lay() {
            defer { run = [] }
            guard run.count > 1, let first = run.first else { return }
            let kind = kinds[first]
            guard kind != .tunnel else { return }
            var laidLine = run.map { points[$0] }
            if embedded, kind.isGroundLevel, !state.roadBed.isEmpty {
                let flushed = flushEmbeddedLine(laidLine, isOnGround: true)
                laidLine = flushed.points
                if flushed.inStreet.contains(true) {
                    for sub in Self.splitEmbeddedStreetRuns(points: flushed.points, inStreet: flushed.inStreet) {
                        for piece in Self.pieces(of: sub.points) {
                            addTrackPiece(piece, kind: sub.inStreet ? .surface : kind, viaduct: viaduct, track: .embedded,
                                          gauges: gauges, flushInStreet: sub.inStreet)
                        }
                    }
                } else {
                    var kept = stride(from: 0, to: run.count, by: 2).map { points[run[$0]] }
                    if run.count % 2 == 0, let last = run.last { kept.append(points[last]) }
                    for piece in Self.pieces(of: kept) { addTrackPiece(piece, kind: kind, viaduct: viaduct, track: .embedded, gauges: gauges) }
                }
            } else {
                var kept = stride(from: 0, to: run.count, by: 2).map { points[run[$0]] }
                if run.count % 2 == 0, let last = run.last { kept.append(points[last]) }
                // Decision 984: at the real line's gauge.
                let track = Self.realTrackKind(viaduct, on: kind)
                for piece in Self.pieces(of: kept) { addTrackPiece(piece, kind: kind, viaduct: viaduct, track: track, gauges: gauges) }
            }
            // Decision 941 (later): where a road may cross it on the level.
            if kind == .surface { recordRealSurfaceLine(laidLine, isLightRail: embedded) }
            let cell = Double(Land.cellLength)
            for index in run {
                let at = path.point(at: distances[index])
                state.realTrains.realTrackCells.insert(Map3DScene.ChunkKey(column: Int((at.x / cell).rounded(.down)), row: Int((at.y / cell).rounded(.down))))
            }
        }
        for index in distances.indices {
            if let last = run.last, !shown[index] || kinds[index] != kinds[last] {
                // A run ends where the next begins, so they meet.
                if shown[index] { run.append(index) }
                lay()
            }
            if shown[index] { run.append(index) }
        }
        lay()
        return Map3DRealTrains.Track(km: km, points: points, shown: shown, tunnels: kinds.map { $0 == .tunnel })
    }
}

// MARK: - Decision 402: the real tracks as they run

extension Map3DRealTrains {
    /// The real tracks laid in a scene, as segments between their samples,
    /// by system: where a line's trains find the track they run on.
    struct Laid {
        static let cell: Float = 48

        struct Segment {
            let a: Map3DPoint
            let b: Map3DPoint
            /// Whether a car shows on it: out of a tunnel, clear of the
            /// player's track.
            let shown: Bool
            /// Which track it is of (``RealRailTracks/tracks``).
            let track: Int
            /// Decision 600: where along the track its ends are, as the
            /// track's points (2.5 halfway from its third to its fourth).
            var from: Float = 0
            var to: Float = 0
            /// Decision 600: of a siding, crossover or yard track
            /// (``RealRailTracks/Track/isService``), which only a train
            /// assigned it runs on.
            var isService = false
            /// Decision 1096: whether this segment lies inside a tunnel.
            var isTunnel = false
        }

        var segments: [String: [Int64: [Segment]]] = [:]

        mutating func add(_ segment: Segment, system: String) {
            let low = (x: min(segment.a.x, segment.b.x), z: min(segment.a.z, segment.b.z))
            let high = (x: max(segment.a.x, segment.b.x), z: max(segment.a.z, segment.b.z))
            for column in Self.index(low.x)...Self.index(high.x) {
                for row in Self.index(low.z)...Self.index(high.z) {
                    segments[system, default: [:]][PlayerTrack.key(column, row), default: []].append(segment)
                }
            }
        }

        static func index(_ v: Float) -> Int { Int((v / cell).rounded(.down)) }

        /// The nearest point of a track to where its trains are looked for.
        private struct Candidate {
            /// How far across the line it is, left of its way positive.
            let across: Float
            let off: Float
            let point: Map3DPoint
            let shown: Bool
            let isTunnel: Bool
            /// Decision 2418: the way the track is drawn there, a unit long.
            let wayX: Float
            let wayZ: Float
        }

        /// Decision 2418: the track running along (`tx`, `tz`) and the one
        /// running back where, of `found` (nearest first), the nearest has
        /// another drawn the other way right over or under it; `nil`
        /// elsewhere. Every track of `found` is looked at, not the two
        /// nearest: where two ways of one deck meet, those are the two
        /// nearest. The two run nearly the same way
        /// (``Map3DRealTrains/stackAlong``), or `previous`, the rails each
        /// way a sample before, already lay one over the other, each way at
        /// the height it would go on at: a bend in one of them does not end
        /// the stack. Each is drawn one way: none
        /// where a deck's own two ways meet drawn opposite ways, which says
        /// nothing of whose deck it is.
        private static func decks(of found: [Candidate], tx: Float, tz: Float,
                                  after previous: [Map3DPoint?]) -> (along: Candidate, back: Candidate)? {
            guard let closest = found.first else { return nil }
            func isAlong(_ candidate: Candidate) -> Bool { candidate.wayX * tx + candidate.wayZ * tz > 0 }
            func pair(_ other: Candidate) -> (along: Candidate, back: Candidate) { isAlong(closest) ? (closest, other) : (other, closest) }
            func runsOn(_ decks: (along: Candidate, back: Candidate)) -> Bool {
                guard let a = previous[0], let b = previous[1] else { return false }
                return across(a, b) <= Map3DRealTrains.stackAcross && abs(a.y - b.y) > Map3DRealTrains.stackRise
                    && abs(decks.along.point.y - a.y) < Map3DRealTrains.stackRise && abs(decks.back.point.y - b.y) < Map3DRealTrains.stackRise
            }
            var other: Candidate?
            for candidate in found where abs(candidate.across - closest.across) <= Map3DRealTrains.stackAcross
                // Beside it, not a way that ended some way back.
                && candidate.off - closest.off <= Map3DRealTrains.stackAcross {
                let isOther = abs(candidate.point.y - closest.point.y) > Map3DRealTrains.stackRise
                guard isOther == (isAlong(candidate) != isAlong(closest)) else { return nil }
                if isOther, other == nil,
                   abs(candidate.wayX * closest.wayX + candidate.wayZ * closest.wayZ) >= Map3DRealTrains.stackAlong || runsOn(pair(candidate)) {
                    other = candidate
                }
            }
            return other.map(pair)
        }

        /// The rails a train of `system` at scene point `p` (on the
        /// ground), its line running along `along` (across the ground),
        /// runs on each way, and whether a car there shows: of the tracks
        /// of `system` within ``Map3DRealTrains/laneReach`` running along
        /// it, those within ``Map3DRealTrains/laneSpread`` of the nearest
        /// across it are the line's; a train going along takes the
        /// nearest the middle on the side its system keeps to
        /// (``Map3DRealTrains/rightHand``), the other way the other side's;
        /// on single track, both the one. Decision 2418: where the line's
        /// two tracks lie one over the other (``decks(of:tx:tz:after:)``),
        /// neither is on a side: a train going along takes the one drawn
        /// that way, the other way the other. `nil` with no track there.
        func lanes(at p: Map3DPoint, along: Map3DPoint, system: String,
                   after previous: [Map3DPoint?] = [nil, nil]) -> [(point: Map3DPoint, shown: Bool, isTunnel: Bool)]? {
            guard let cells = segments[system] else { return nil }
            let length = (along.x * along.x + along.z * along.z).squareRoot()
            guard length > 0 else { return nil }
            let tx = along.x / length, tz = along.z / length
            // The nearest point of each track: how far across (left of
            // `along` positive; the scene's z is south), how far off.
            var nearest: [Int: Candidate] = [:]
            let column = Self.index(p.x), row = Self.index(p.z)
            for c in column - 1...column + 1 {
                for r in row - 1...row + 1 {
                    for segment in cells[PlayerTrack.key(c, r)] ?? [] where !segment.isService {
                        let dx = segment.b.x - segment.a.x, dz = segment.b.z - segment.a.z
                        let squared = dx * dx + dz * dz, run = squared.squareRoot()
                        guard squared > 0, abs(dx * tx + dz * tz) >= Map3DRealTrains.laneAlong * run else { continue }
                        let t = max(0, min(1, ((p.x - segment.a.x) * dx + (p.z - segment.a.z) * dz) / squared))
                        let q = segment.a + (segment.b - segment.a) * t
                        let ox = q.x - p.x, oz = q.z - p.z
                        let off = (ox * ox + oz * oz).squareRoot()
                        guard off <= Map3DRealTrains.laneReach else { continue }
                        if let known = nearest[segment.track], known.off <= off { continue }
                        nearest[segment.track] = Candidate(across: -(tx * oz - tz * ox), off: off, point: q, shown: segment.shown,
                                                           isTunnel: segment.isTunnel, wayX: dx / run, wayZ: dz / run)
                    }
                }
            }
            // Ties by track, so the choice is the same whatever order the
            // cells hold them in.
            let found = nearest.sorted { $0.value.off != $1.value.off ? $0.value.off < $1.value.off : $0.key < $1.key }.map(\.value)
            guard let closest = found.first else { return nil }
            // Decision 406: a train stays on the track it was on a
            // sample before while that runs on (where another line's
            // track, or a station's next, comes nearer the middle),
            // rather than stepping across to it.
            func staying(_ pick: Candidate, after previous: Map3DPoint?) -> (point: Map3DPoint, shown: Bool, isTunnel: Bool) {
                if let previous, Self.across(pick.point, previous) > Map3DRealTrains.laneStep,
                   let kept = found.min(by: { Self.across($0.point, previous) < Self.across($1.point, previous) }),
                   Self.across(kept.point, previous) <= Map3DRealTrains.laneStep {
                    return (kept.point, kept.shown, kept.isTunnel)
                }
                return (pick.point, pick.shown, pick.isTunnel)
            }
            if let decks = Self.decks(of: found, tx: tx, tz: tz, after: previous) {
                return [staying(decks.along, after: previous[0]), staying(decks.back, after: previous[1])]
            }
            // The line's tracks, one each (two ways meeting at a node are
            // one track there).
            var line: [Candidate] = []
            for candidate in found where abs(candidate.across - closest.across) <= Map3DRealTrains.laneSpread {
                if !line.contains(where: { abs($0.across - candidate.across) < 1.5 }) { line.append(candidate) }
            }
            let middle = (line.map(\.across).min()! + line.map(\.across).max()!) / 2
            let keepsRight = Map3DRealTrains.rightHand.contains(system)
            func lane(leftward: Bool, after previous: Map3DPoint?) -> (point: Map3DPoint, shown: Bool, isTunnel: Bool) {
                let side = line.filter { leftward ? $0.across > middle : $0.across < middle }
                let pick = (side.isEmpty ? line : side).min { abs($0.across - middle) < abs($1.across - middle) }!
                return staying(pick, after: previous)
            }
            // Going along, a train keeping to the left runs left of the
            // middle; going back, right of it (left of its own way).
            return [lane(leftward: !keepsRight, after: previous[0]), lane(leftward: keepsRight, after: previous[1])]
        }

        /// Decision 600: the rails nearest scene point `p` (on the ground)
        /// within ``Map3DRealTrains/laneReach`` of a path of `system`'s
        /// assignment, `runs` (its stretches, by track, as the track's
        /// points), and whether a car there shows; `nil` with none there.
        func routePoint(at p: Map3DPoint, system: String, runs: [Int: [ClosedRange<Float>]]) -> (point: Map3DPoint, shown: Bool, isTunnel: Bool)? {
            guard let cells = segments[system] else { return nil }
            var best: (off: Float, point: Map3DPoint, shown: Bool, isTunnel: Bool)?
            let column = Self.index(p.x), row = Self.index(p.z)
            for c in column - 1...column + 1 {
                for r in row - 1...row + 1 {
                    for segment in cells[PlayerTrack.key(c, r)] ?? [] {
                        guard let stretches = runs[segment.track] else { continue }
                        let low = min(segment.from, segment.to), high = max(segment.from, segment.to)
                        guard stretches.contains(where: { high > $0.lowerBound + 0.001 && low < $0.upperBound - 0.001 }) else { continue }
                        let dx = segment.b.x - segment.a.x, dz = segment.b.z - segment.a.z
                        let squared = dx * dx + dz * dz
                        guard squared > 0 else { continue }
                        let t = max(0, min(1, ((p.x - segment.a.x) * dx + (p.z - segment.a.z) * dz) / squared))
                        let q = segment.a + (segment.b - segment.a) * t
                        let off = Self.across(q, p)
                        guard off <= Map3DRealTrains.laneReach, best.map({ off < $0.off }) ?? true else { continue }
                        best = (off, q, segment.shown, segment.isTunnel)
                    }
                }
            }
            return best.map { ($0.point, $0.shown, $0.isTunnel) }
        }

        /// Decision 2463: every segment of `system`'s by its track, each
        /// track's in its own order.
        func segments(ofSystem system: String) -> [Int: [Segment]] {
            var byTrack: [Int: [Float: Segment]] = [:]
            for segment in (segments[system] ?? [:]).values.joined() { byTrack[segment.track, default: [:]][segment.from] = segment }
            return byTrack.mapValues { $0.values.sorted { $0.from < $1.from } }
        }

        /// Decision 2463: the rails at `at`, a place along a track, among
        /// that track's `segments` (``segments(ofSystem:)``); `nil` where
        /// they are not laid.
        static func point(at: Float, in segments: [Segment]) -> (point: Map3DPoint, shown: Bool, isTunnel: Bool)? {
            var low = 0, high = segments.count
            while low < high {
                let middle = (low + high) / 2
                if segments[middle].to < at { low = middle + 1 } else { high = middle }
            }
            guard low < segments.count, segments[low].from <= at, segments[low].to > segments[low].from else { return nil }
            let segment = segments[low]
            return (segment.a + (segment.b - segment.a) * ((at - segment.from) / (segment.to - segment.from)), segment.shown, segment.isTunnel)
        }

        /// How far apart `a` and `b` are, seen from above.
        static func across(_ a: Map3DPoint, _ b: Map3DPoint) -> Float {
            ((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)).squareRoot()
        }

        /// `window` of a line of `system` (``Map3DRealTrains/stretches``),
        /// every ``Map3DRealTrains/spacing`` metres of its core, on the
        /// tracks its trains run on each way (``lanes``); `nil` for a
        /// window too short, or with none of `system`'s tracks. Decision
        /// 600: and on each of `routes` (a path of the trains'
        /// assignment, the stretch of the line it is taken over, and its
        /// stretches by track) at the samples within that stretch. Decision
        /// 2463: a route with a `course` by how much of its stretch is
        /// behind (`courseSegments`, ``segments(ofSystem:)``), and a sample
        /// at each of its ends.
        func track(along window: Map3DRealTrains.Stretch, system: String,
                   routes: [(path: Int, km: ClosedRange<Double>, runs: [Int: [ClosedRange<Float>]], course: Course?)] = [],
                   courseSegments: [Int: [Segment]] = [:],
                   builder: Map3DScene.Builder) -> Map3DRealTrains.Track? {
            guard segments[system] != nil else { return nil }
            let stretch = window.points
            let path = WorldPath(stretch.map(\.point))
            guard path.points.count == stretch.count, path.length > 0 else { return nil }
            let metre = Map3DScene.Builder.metre
            var sampled = stride(from: 0, through: path.length, by: Map3DRealTrains.spacing * metre).map { $0 } + [path.length]
            for route in routes where route.course != nil {
                for end in [route.km.lowerBound, route.km.upperBound] {
                    guard let next = stretch.firstIndex(where: { $0.km > end }), next > 0 else { continue }
                    let a = stretch[next - 1].km, b = stretch[next].km
                    sampled.append(path.distances[next - 1] + (path.distances[next] - path.distances[next - 1]) * (end - a) / (b - a))
                }
            }
            if routes.contains(where: { $0.course != nil }) { sampled = Set(sampled).sorted() }
            var along: [Double] = []
            var segment = 0
            for distance in sampled {
                while segment + 1 < path.distances.count - 1, path.distances[segment + 1] < distance { segment += 1 }
                let a = path.distances[segment], b = path.distances[segment + 1]
                let share = b > a ? min(max((distance - a) / (b - a), 0), 1) : 0
                along.append(stretch[segment].km + (stretch[segment + 1].km - stretch[segment].km) * share)
            }
            let first = along.lastIndex { $0 <= window.core.lowerBound } ?? 0
            let last = along.firstIndex { $0 >= window.core.upperBound } ?? (along.count - 1)
            guard first < last else { return nil }
            var km: [Double] = [], lanes: [[Map3DPoint]] = [[], []], shown: [[Bool]] = [[], []], tunnels: [[Bool]] = [[], []]
            var previous: [Map3DPoint?] = [nil, nil]
            let windowKm = min(along[first], along[last])...max(along[first], along[last])
            let wanted = routes.filter { $0.km.overlaps(windowKm) }
            var found: [Int: (start: Int, points: [Map3DPoint?], shown: [Bool], tunnels: [Bool])] = [:]
            for index in first...last {
                let at = path.point(at: sampled[index])
                let ahead = path.point(at: min(sampled[index] + metre, path.length)), behind = path.point(at: max(sampled[index] - metre, 0))
                let p = builder.point(x: at.x, y: at.y, height: 0)
                let direction = builder.point(x: ahead.x, y: ahead.y, height: 0) - builder.point(x: behind.x, y: behind.y, height: 0)
                km.append(along[index])
                let side = self.lanes(at: p, along: direction, system: system, after: previous)
                for lane in 0..<2 {
                    lanes[lane].append(side?[lane].point ?? p)
                    shown[lane].append(side?[lane].shown ?? false)
                    tunnels[lane].append(side?[lane].isTunnel ?? false)
                    previous[lane] = side?[lane].point
                }
                // A sample a path is wanted at: within its stretch, and a
                // sample beyond, so a car between two samples finds it.
                let sample = index - first
                for route in wanted where route.km.lowerBound - Map3DRealTrains.spacing / 1_000 <= along[index]
                    && along[index] <= route.km.upperBound + Map3DRealTrains.spacing / 1_000 {
                    let point: (point: Map3DPoint, shown: Bool, isTunnel: Bool)?
                    if let course = route.course {
                        let span = route.km.upperBound - route.km.lowerBound
                        let place = course.place(at: span > 0 ? (along[index] - route.km.lowerBound) / span : 0)
                        point = Self.point(at: place.at, in: courseSegments[place.track] ?? [])
                    } else {
                        point = routePoint(at: p, system: system, runs: route.runs)
                    }
                    var entry = found[route.path] ?? (sample, [], [], [])
                    while entry.start + entry.points.count < sample {
                        entry.points.append(nil)
                        entry.shown.append(false)
                        entry.tunnels.append(false)
                    }
                    entry.points.append(point?.point)
                    entry.shown.append(point?.shown ?? false)
                    entry.tunnels.append(point?.isTunnel ?? false)
                    found[route.path] = entry
                }
            }
            let routes = found.mapValues { Map3DRealTrains.Track.Route(start: $0.start, points: $0.points, shown: $0.shown, tunnels: $0.tunnels) }
            return Map3DRealTrains.Track(km: km, lanes: lanes, shown: shown, routes: routes.filter { $0.value.points.contains { $0 != nil } }, tunnels: tunnels)
        }
    }
}

extension Map3DScene.Builder {
    /// Decision 402: each track of `tracks` of `systems` within
    /// ``Map3DRealTrains/margin`` of the region, every
    /// ``Map3DRealTrains/spacing`` metres (and at each of its points) at
    /// its height over the ground: on its viaducts and banks, on the
    /// ground, nothing in its tunnels; laid in windows of
    /// ``Map3DRealTrains/window`` km of its own length, the same whatever
    /// the region (decision 358). Not where it lies within
    /// ``Map3DRealTrains/overlap`` of `player`'s track, nor (decision 742)
    /// where it runs along it within ``Map3DRealTrains/corridor``, or along
    /// a platform of the player's (`platforms`) within
    /// ``Map3DRealTrains/stationCorridor``, nor within
    /// ``Map3DRealTrains/playerClearance`` of a line of its system the
    /// player bought (`bought`). Decision 2424: level through the stations
    /// of `landmarks` its viaducts carry (``Map3DStationLevels``). Returns
    /// where they are laid, for the trains.
    mutating func realTracks(_ tracks: RealRailTracks, systems: Set<String>, frame: RealWorldFrame,
                             clearOf player: Map3DRealTrains.PlayerTrack,
                             platforms: Map3DRealTrains.PlayerTrack = .init([]),
                             bought: [String: Map3DRealTrains.PlayerTrack] = [:],
                             boxes: [Map3DSharedBuild.Box]? = nil,
                             landmarks: [Map3DLandmarkRegistration] = Map3DLandmarkRegistry.landmarks) -> Map3DRealTrains.Laid {
        var laid = Map3DRealTrains.Laid()
        // Decision 2424: level through the stations on viaducts.
        let levels = stationLevels(of: tracks, frame: frame, boxes: boxes, landmarks: landmarks)
        let margin = Map3DRealTrains.margin * Self.metre
        let near = (minX: region.minX - margin, minY: region.minY - margin, maxX: region.maxX + margin, maxY: region.maxY + margin)
        let windowLength = Map3DRealTrains.window * 1_000
        let reach = windowLength * Self.metre
        for (number, track) in tracks.tracks.enumerated() where systems.contains(track.system) {
            // Decision 876: with the tracks' boxes on the map (`boxes`),
            // a track whose box is clear of the region by more than a
            // window is not read: it has no point that near.
            if let boxes, !boxes[number].meets(minX: near.minX - reach, minY: near.minY - reach, maxX: near.maxX + reach, maxY: near.maxY + reach) {
                continue
            }
            let world = track.points.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            guard world.contains(where: { $0.x >= near.minX - windowLength * Self.metre && $0.x <= near.maxX + windowLength * Self.metre
                && $0.y >= near.minY - windowLength * Self.metre && $0.y <= near.maxY + windowLength * Self.metre }) else { continue }
            // Its samples: each point, and every 8 m between; how far
            // along it each is, metres.
            var samples: [(x: Double, y: Double, height: Double, along: Double)] = []
            // Decision 600: where along the track each sample is, as its
            // points.
            var at: [Float] = []
            var travelled = 0.0
            for index in world.indices {
                guard index > 0 else {
                    samples.append((world[0].x, world[0].y, track.heights[0], 0))
                    at.append(0)
                    continue
                }
                let a = world[index - 1], b = world[index]
                let length = ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot() / Self.metre
                let steps = max(1, Int((length / Map3DRealTrains.spacing).rounded(.up)))
                for step in 1...steps {
                    let share = Double(step) / Double(steps)
                    samples.append((a.x + (b.x - a.x) * share, a.y + (b.y - a.y) * share,
                                    track.heights[index - 1] + (track.heights[index] - track.heights[index - 1]) * share, travelled + length * share))
                    at.append(Float(index - 1) + Float(share))
                }
                travelled += length
            }
            // The windows with a sample near the region, each laid to the
            // next's first sample, so they meet.
            func window(_ sample: Int) -> Int { Int((samples[sample].along / windowLength).rounded(.down)) }
            var wanted = Set<Int>()
            for index in samples.indices
            where samples[index].x >= near.minX && samples[index].x <= near.maxX && samples[index].y >= near.minY && samples[index].y <= near.maxY {
                wanted.insert(window(index))
            }
            guard !wanted.isEmpty else { continue }
            // Decision 406: a tunnel the site draws at the ground (its
            // flat map has no hills: a mountain's, not a subway's) bored
            // straight from one mouth to the other, under the game's own
            // ground only where that rises over it; its mouths' ground as
            // any region round them draws it, so chunks built apart agree.
            var bore: ((Double) -> Float)?
            if track.kind == .tunnel, track.heights.allSatisfy({ $0 > -Double(Map3DRealTrains.tunnelDepth) }),
               let start = samples.first, let end = samples.last, end.along > 0 {
                let from = point(x: start.x, y: start.y, height: 0), to = point(x: end.x, y: end.y, height: 0)
                let a = steadyGround(x: from.x, z: from.z) + Float(start.height), b = steadyGround(x: to.x, z: to.z) + Float(end.height)
                bore = { a + (b - a) * Float($0 / end.along) }
            }
            let siteBought = bought[track.system]
            // Decision 2254: the high-speed stations' own heights.
            let stations = HighSpeedStationHeights.placed(in: frame, system: track.system)
            let isLevelled = track.kind != .tunnel && levels.holds(number)
            let viaduct = Map3DViaduct(system: track.system)
            let embedded = Self.embeddedRealSystems.contains(track.system)
            // Decision 984: at the real line's gauge.
            let gauges = Map3DTrackGauge.drawn(realLine: track.system, map: look.gauge)
            // Decision 2466: how high the whole track is by the map alone, not
            // by the ground drawn or the levels asked round this region, so
            // blocks of chunks built apart count the same spans.
            let spans = track.kind == .tunnel ? nil : Map3DPierCount.spans(
                along: samples.map(\.along),
                railHeights: samples.map { sample in
                    let height = stations.isEmpty || sample.height <= 0 ? sample.height : HighSpeedStationHeights.raised(sample.height, near: stations.map {
                        ((WorldVector(x: sample.x, y: sample.y) - $0.place).length / Self.metre, $0.track)
                    })
                    return Float(max(height, 0)) + Self.lifted.y
                },
                base: viaduct.look().span
            )
            var points: [Map3DPoint?] = Array(repeating: nil, count: samples.count)
            var kinds: [TrackSectionKind] = Array(repeating: .tunnel, count: samples.count)
            var shown: [Bool] = Array(repeating: false, count: samples.count)
            var first = 0
            while first < samples.count {
                var end = first
                while end + 1 < samples.count, window(end + 1) == window(first) { end += 1 }
                let range = first...min(end + 1, samples.count - 1)
                defer { first = end + 1 }
                guard wanted.contains(window(first)) else { continue }
                for index in range where points[index] == nil {
                    let sample = samples[index]
                    let flat = point(x: sample.x, y: sample.y, height: 0)
                    let drawn = drawnGround(x: flat.x, z: flat.z)
                    var height = Float(sample.height)
                    if !stations.isEmpty, track.kind != .tunnel, sample.height > 0 {
                        height = Float(HighSpeedStationHeights.raised(sample.height, near: stations.map {
                            ((WorldVector(x: sample.x, y: sample.y) - $0.place).length / Self.metre, $0.track)
                        }))
                    }
                    if isLevelled, height > 0 {
                        height = Float(levels.raised(Double(height), track: number, at: sample.along, ground: Double(drawn)))
                    }
                    let inTunnel: Bool
                    if let bore {
                        height = bore(sample.along) - drawn
                        inTunnel = height < -Map3DRealTrains.tunnelDepth
                    } else {
                        inTunnel = track.kind == .tunnel || height < -Map3DRealTrains.tunnelDepth
                    }
                    var rail = Map3DPoint(flat.x, drawn + (inTunnel ? height : max(height, 0)), flat.z) + Self.lifted
                    var kind: TrackSectionKind = inTunnel ? .tunnel : height > Map3DRealTrains.viaductHeight ? .viaduct
                        : height > Map3DRealTrains.embankmentHeight ? .embankment : .surface
                    // Decision 1196: flush unbought street-running tram/LRT
                    // tracks and their moving scenery trains to Map3DRoadBed.
                    if embedded, kind.isGroundLevel,
                       let top = streetFlushTop(at: Map3DBaseMap.Point(x: Double(flat.x), z: Double(flat.z)), near: rail.y) {
                        rail.y = top + Self.embeddedFlushLift
                        kind = .surface
                    }
                    points[index] = rail
                    kinds[index] = kind
                    // Decision 407: a railway's bridge over a river, its truss.
                    if viaduct == .railway, kinds[index] == .viaduct || kinds[index] == .embankment, isOverWater(rail) { kinds[index] = .bridge }
                    // Decision 742: the way the real track runs here.
                    let before = samples[max(index - 1, 0)], after = samples[min(index + 1, samples.count - 1)]
                    let dx = Float((after.x - before.x) / Self.metre), dz = Float((after.y - before.y) / Self.metre)
                    shown[index] = !inTunnel && !player.isNear(rail, within: Map3DRealTrains.overlap)
                        && !player.runsAlong(rail, dx: dx, dz: dz, within: Map3DRealTrains.corridor)
                        && !platforms.runsAlong(rail, dx: dx, dz: dz, within: Map3DRealTrains.stationCorridor)
                        && !(siteBought?.isNear(rail, within: Map3DRealTrains.playerClearance) ?? false)
                }
                for index in range.dropFirst() {
                    guard let a = points[index - 1], let b = points[index] else { continue }
                    laid.add(.init(a: a, b: b, shown: shown[index - 1] && shown[index], track: number, from: at[index - 1], to: at[index],
                                   isService: track.isService, isTunnel: kinds[index - 1] == .tunnel || kinds[index] == .tunnel), system: track.system)
                }
                layRealRun(range, points: points, kinds: kinds, shown: shown, cells: samples.map { ($0.x, $0.y) },
                           along: samples.map(\.along), spans: spans, viaduct: viaduct, gauges: gauges, embedded: embedded, isService: track.isService)
            }
        }
        return laid
    }

    /// Decision 2445: what a real line's own track is laid as where it has
    /// not been bought: a high-speed line's a slab, as when it is, but its
    /// yards' (`isService`) on the ground ballast; the others' as it was.
    static func realTrackKind(_ viaduct: Map3DViaduct, on kind: TrackSectionKind, isService: Bool = false) -> Map3DTrackKind {
        viaduct == .highSpeed && !(isService && kind.isGroundLevel) ? .slab : .ballast
    }

    /// Decision 402: the samples `range` of a real track laid as track in
    /// runs of one kind, every other sample, where a car shows; the city
    /// grid's cells it crosses kept clear of the seeded city.
    ///
    /// Review L11-1 (decision 517 續): which samples are kept and where the
    /// pieces are cut go by the sample's place on the whole track (`along`,
    /// metres), not by where its run starts, so a stretch hidden under the
    /// player's track (or brought back) changes only the pieces either side
    /// of it, which stand within ``Map3DSceneRebuild/reach`` of the change:
    /// the rest of the track, kilometres on, is laid as before.
    private mutating func layRealRun(_ range: ClosedRange<Int>, points: [Map3DPoint?], kinds: [TrackSectionKind], shown: [Bool],
                                     cells: [(x: Double, y: Double)], along: [Double], spans: [Double]?, viaduct: Map3DViaduct, gauges: [Float],
                                     embedded: Bool = false, isService: Bool = false) {
        var run: [Int] = []
        func lay() {
            defer { run = [] }
            guard run.count > 1, let first = run.first, let last = run.last else { return }
            let kind = kinds[first]
            guard kind != .tunnel else { return }
            var laidLine = run.compactMap { points[$0] }
            if embedded, kind.isGroundLevel, !state.roadBed.isEmpty {
                let flushed = flushEmbeddedLine(laidLine, isOnGround: true)
                laidLine = flushed.points
                if flushed.inStreet.contains(true) {
                    for sub in Self.splitEmbeddedStreetRuns(points: flushed.points, inStreet: flushed.inStreet) {
                        for piece in Self.pieces(of: sub.points) {
                            addTrackPiece(piece, kind: sub.inStreet ? .surface : kind, viaduct: viaduct, railsNear: true,
                                          track: .embedded, gauges: gauges, flushInStreet: sub.inStreet)
                        }
                    }
                } else {
                    let kept = run.filter { $0 == first || $0 == last || $0 % 2 == 0 }.filter { points[$0] != nil }
                    for piece in Self.pieces(of: kept, along: along) {
                        addTrackPiece(piece.compactMap { points[$0] }, kind: kind, viaduct: viaduct, railsNear: true, from: Float(along[piece[0]]),
                                      spans: spans.map { spans in piece.map { spans[$0] } }, track: .embedded, gauges: gauges)
                    }
                }
            } else {
                // Its ends, and every even sample of the track between.
                let kept = run.filter { $0 == first || $0 == last || $0 % 2 == 0 }.filter { points[$0] != nil }
                let track = Self.realTrackKind(viaduct, on: kind, isService: isService)
                // Decision 600: the rails near only.
                for piece in Self.pieces(of: kept, along: along) {
                    addTrackPiece(piece.compactMap { points[$0] }, kind: kind, viaduct: viaduct, railsNear: true, from: Float(along[piece[0]]),
                                  spans: spans.map { spans in piece.map { spans[$0] } }, track: track, gauges: gauges)
                }
            }
            // Decision 941 (later): where a road may cross it on the level.
            if kind == .surface { recordRealSurfaceLine(laidLine, isLightRail: embedded) }
            let cell = Double(Land.cellLength)
            for index in run {
                state.realTrains.realTrackCells.insert(Map3DScene.ChunkKey(column: Int((cells[index].x / cell).rounded(.down)),
                                                          row: Int((cells[index].y / cell).rounded(.down))))
            }
        }
        for index in range {
            if let last = run.last, !shown[index] || kinds[index] != kinds[last] {
                if shown[index] { run.append(index) }
                lay()
            }
            if shown[index] { run.append(index) }
        }
        lay()
    }

    /// Review L11-1: the samples `kept` (indices, along the track) in
    /// pieces cut at the first kept sample at or past each 256 m of the
    /// whole track (`along`, metres), each sharing its first sample with
    /// the last's end: cut where the whole track is, wherever the run
    /// starts.
    static func pieces(of kept: [Int], along: [Double]) -> [[Int]] {
        func stretch(_ index: Int) -> Int { Int((along[index] / 256).rounded(.down)) }
        var pieces: [[Int]] = []
        var current: [Int] = []
        for index in kept {
            current.append(index)
            if current.count > 1, stretch(index) > stretch(current[0]) {
                pieces.append(current)
                current = [index]
            }
        }
        if current.count > 1 { pieces.append(current) }
        return pieces
    }
}
