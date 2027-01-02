import Foundation
import GameCore

// Decision 2258: riding in the seat the player picked. The seat arithmetic is
// decision 2064's (`Map3DPassengerWindowSeatEngine`), unchanged; here is what
// it needs of a running train: which of its cars carry passengers and which
// way they stand now, where a seat is in its car, and on which side the sea
// and the evening sun will be. Only drawing: nothing here is written back
// into the world or saved.

/// Decision 2258: a train's cars as its seats need them.
public struct Map3DWindowSeatConsist: Hashable, Sendable {
    public let layout: Map3DPassengerSeatLayout
    public let carCount: Int
    public let carLengthMm: Int
    public let carWidthMm: Int
    /// Whether car 1 runs last: the train was turned back an odd number of
    /// times since its timetable's first stop, or its locomotive pushes it.
    public let isReversed: Bool
    /// How many cars at the front and at the back, as it runs now, are
    /// locomotives, where nobody sits.
    public let locomotivesAhead: Int
    public let locomotivesBehind: Int
    /// Changes at each stop, and so does who sits where.
    public let stopSequence: Int
    public let trainSeed: UInt64

    /// A high-speed train's body, wide enough for five seats across.
    static let highSpeedCarWidthMm = 3_380

    public init(layout: Map3DPassengerSeatLayout, carCount: Int, carLengthMm: Int, carWidthMm: Int, isReversed: Bool = false,
                locomotivesAhead: Int = 0, locomotivesBehind: Int = 0, stopSequence: Int = 0, trainSeed: UInt64 = 0) {
        self.layout = layout
        self.carCount = carCount
        self.carLengthMm = carLengthMm
        self.carWidthMm = carWidthMm
        self.isReversed = isReversed
        self.locomotivesAhead = locomotivesAhead
        self.locomotivesBehind = locomotivesBehind
        self.stopSequence = stopSequence
        self.trainSeed = trainSeed
    }

    /// The seats of `train`; `nil` for one that carries goods or is not on
    /// the track.
    public init?(train: Train, in world: GameWorld) {
        guard train.position != nil, !world.carriesFreight(train.id) else { return nil }
        let pushed = train.type == .alishan && Map3DPushPull.pushed(in: world).contains(train.id)
        let count = min(max(train.cars, 1), Map3DPassengerWindowSeatRegistry.maxCarCount)
        let ends = Self.locomotives(of: train.type)
        // Always a car left to sit in.
        let ahead = min(pushed ? ends.behind : ends.ahead, count - 1)
        let behind = min(pushed ? ends.ahead : ends.behind, count - 1 - ahead)
        let units = Double(WorldCoordinate.unitsPerMetre)
        self.init(
            layout: Self.layout(of: train.type), carCount: count,
            carLengthMm: Int((TrainCars.carLength(pitch: Double(train.carPitch)) / units * 1_000).rounded()),
            carWidthMm: train.type?.family == .highSpeed ? Self.highSpeedCarWidthMm : Map3DPassengerWindowSeatRegistry.defaultCarWidthMm,
            isReversed: train.type == .alishan ? pushed : Self.isTurnedBack(train),
            locomotivesAhead: ahead, locomotivesBehind: behind,
            stopSequence: Self.stopSequence(of: train), trainSeed: UInt64(bitPattern: Int64(train.id.rawValue)))
    }

    /// Benches along the walls for a metro or commuter train, seats that
    /// turn to face ahead for one that charges an express fare, and boxes
    /// of four for the locals between them.
    static func layout(of type: TrainType?) -> Map3DPassengerSeatLayout {
        guard let type else { return .commuterLongitudinal }
        switch type.family {
        case .highSpeed: return .expressReserved
        case .railway:
            if type == .emu800 || type == .steam { return .regionalTransverse }
            return type.fareClass > Train.standardFareClass ? .expressReserved : .commuterLongitudinal
        default: return .commuterLongitudinal
        }
    }

    /// The locomotives of a train of `type`, when its locomotive leads.
    static func locomotives(of type: TrainType?) -> (ahead: Int, behind: Int) {
        switch type {
        case .steam?, .e200ChuKuang?, .e500ChuKuang?, .r100ChuKuang?, .r200ChuKuang?, .blueTrain?, .mingRi?, .formosaStar?,
             .midsummerFormosa?, .alishan?:
            (1, 0)
        case .pushPull?: (1, 1)
        default: (0, 0)
        }
    }

    /// Whether `train` has turned back an odd number of times since its
    /// timetable began: it turns as it leaves a stop
    /// (``ScheduledStop/reverses``), so not yet while it stands there.
    static func isTurnedBack(_ train: Train) -> Bool {
        guard let execution = train.execution else { return false }
        let stops = train.timetable
        let before = stops.prefix(min(max(execution.stop, 0), stops.count)).count(where: \.reverses)
        let round = stops.count(where: \.reverses)
        return (Int(execution.cycle % 2) * round + before) % 2 != 0
    }

    static func stopSequence(of train: Train) -> Int {
        guard let execution = train.execution else { return 0 }
        return Int(truncatingIfNeeded: execution.cycle &* Int64(max(train.timetable.count, 1)) &+ Int64(execution.stop)) & 0xFFFF_FFFF
    }

    // MARK: The cars

    /// The place of physical car `index` (car 1 is 0) in the train as it
    /// runs now, the leading car 0; and back.
    public func travelIndex(ofCar index: Int) -> Int { isReversed ? carCount - 1 - index : index }

    public func isLocomotive(car index: Int) -> Bool {
        let place = travelIndex(ofCar: index)
        return place < locomotivesAhead || place >= carCount - locomotivesBehind
    }

    /// `selection` in this train: the nearest car with seats, and a row
    /// that car has.
    public func fitted(_ selection: Map3DPassengerWindowSeatSelection) -> Map3DPassengerWindowSeatSelection {
        let place = min(max(travelIndex(ofCar: min(max(selection.carIndex, 0), carCount - 1)), locomotivesAhead), carCount - 1 - locomotivesBehind)
        let bays = Map3DPassengerWindowSeatEngine.baysPerSide(layout: layout, carLengthMm: carLengthMm)
        return .init(carIndex: travelIndex(ofCar: place), bayIndex: min(max(selection.bayIndex, 0), bays - 1), side: selection.side)
    }

    /// The car the picker opens at with no seat picked: the middle one, as
    /// the window view without a seat looks out of the train's middle.
    public var middleCar: Int {
        fitted(.init(carIndex: travelIndex(ofCar: carCount / 2), bayIndex: 0, side: .left)).carIndex
    }

    /// The seats turned to face the way it runs at every terminus.
    public var seatsAlignedToTravel: Bool { layout == .expressReserved }

    public var profile: Map3DSeatLayoutProfile {
        Map3DPassengerWindowSeatEngine.layoutProfile(.init(
            layout: layout, carCount: carCount, carLengthMm: carLengthMm, carWidthMm: carWidthMm,
            carGapMm: Map3DPassengerWindowSeatRegistry.defaultCarGapMm, isReversed: isReversed, seatsAlignedToTravel: seatsAlignedToTravel))
    }

    // MARK: Where a seat is

    /// A seat's window in the train as it runs now, in metres.
    public struct Place: Hashable, Sendable {
        /// Its car, counted from the leading one.
        public let car: Int
        /// Ahead of its car's middle, the way the train runs.
        public let ahead: Float
        /// Out from the car's middle line, to ``side``.
        public let across: Float
        public let height: Float
        /// Under level, in radians.
        public let lookDown: Float
        /// The side of the train as it runs.
        public let side: Map3DWindowSide
    }

    /// Where `selection` looks out of the train, as decision 2064 places it
    /// (`Map3DPassengerWindowSeatEngine.resolve`), without who sits around
    /// it: the camera asks at every picture.
    public func place(of selection: Map3DPassengerWindowSeatSelection) -> Place {
        typealias Spec = Map3DPassengerWindowSeatRegistry
        let seat = fitted(selection)
        let along = Map3DPassengerWindowSeatEngine.bayLocalLongitudinalMm(
            layout: layout, carLengthMm: carLengthMm,
            bayCount: Map3DPassengerWindowSeatEngine.baysPerSide(layout: layout, carLengthMm: carLengthMm), bayIndex: seat.bayIndex)
        return Place(car: travelIndex(ofCar: seat.carIndex), ahead: Float(isReversed ? -along : along) / 1_000,
                     across: Float(carWidthMm / 2 + Spec.windowBodyClearanceMm) / 1_000,
                     height: Float(Spec.defaultWindowEyeHeightMm) / 1_000,
                     lookDown: Float(Spec.defaultWindowLookDownDecideg) / 10 * .pi / 180,
                     side: isReversed ? seat.side.opposite : seat.side)
    }
}

/// Decision 2258: the seat the player rides in, and the train it is in:
/// another train followed after it is looked out of as before.
public struct Map3DWindowSeatChoice: Hashable, Sendable {
    public let train: TrainID
    public var seat: Map3DPassengerWindowSeatSelection

    public init(train: TrainID, seat: Map3DPassengerWindowSeatSelection) {
        self.train = train
        self.seat = seat
    }

    /// The seat across the aisle, in the same row.
    public var opposite: Map3DWindowSeatChoice {
        .init(train: train, seat: .init(carIndex: seat.carIndex, bayIndex: seat.bayIndex, side: seat.side.opposite))
    }
}

// MARK: - The sea and the evening sun

/// Decision 2258: what lies either side of the way a train will run.
public struct Map3DWindowSeatOutlook: Hashable, Sendable {
    /// Of the places looked at ahead, how many in a thousand have the sea to
    /// the train's left and right, the way it stands now.
    public let leftWaterPermille: Int
    public let rightWaterPermille: Int
    /// The afternoon sun, tenths of a degree over the horizon and clockwise
    /// of the way the train faces; `nil` in the morning, at night, in the
    /// rain and where the way ahead is mostly in tunnels.
    public let sunElevationDecideg: Int?
    public let sunBearingDecideg: Int?

    public init(leftWaterPermille: Int = 0, rightWaterPermille: Int = 0, sunElevationDecideg: Int? = nil, sunBearingDecideg: Int? = nil) {
        self.leftWaterPermille = leftWaterPermille
        self.rightWaterPermille = rightWaterPermille
        self.sunElevationDecideg = sunElevationDecideg
        self.sunBearingDecideg = sunBearingDecideg
    }

    public func hints(isReversed: Bool) -> Map3DScenicHintsResult {
        Map3DPassengerWindowSeatEngine.evaluateScenicHints(.init(
            leftWaterSharePermille: leftWaterPermille, rightWaterSharePermille: rightWaterPermille,
            sunElevationDecideg: sunElevationDecideg, sunRelativeBearingDecideg: sunBearingDecideg, isReversed: isReversed))
    }

    /// How far ahead it looks, how often, and how much of it says which way
    /// the train faces, in metres.
    static let reach = 10_000.0
    static let step = 500.0
    static let facingReach = 2_000.0
    /// How far out it looks for the sea. A river, a harbour basin or a fish
    /// pond has land again behind it, so the farthest must be water too.
    static let outward = [300.0, 700.0, 1_200.0, 2_000.0]
    /// Open sky the sun needs along the way, in thousandths.
    static let sunOpenPermille = 500

    /// The outlook from `train` in `world`, the sea from `water` (the map's
    /// own, `nil` where it has none: then the world's ground). Looks up
    /// routes, so not for every picture.
    public static func ahead(of train: Train, in world: GameWorld, water: WaterGrid? = nil) -> Map3DWindowSeatOutlook {
        let spots = spots(ahead: train, in: world)
        guard !spots.isEmpty else { return .init() }
        let sea = Sea(world: world, grid: water)
        var left = 0, right = 0
        for spot in spots where !spot.inTunnel {
            let seaLeft = sea.isSeen(from: spot, toLeft: true), seaRight = sea.isSeen(from: spot, toLeft: false)
            if spot.isTurned ? seaRight : seaLeft { left += 1 }
            if spot.isTurned ? seaLeft : seaRight { right += 1 }
        }
        let open = spots.count { !$0.inTunnel }
        let sun = open * 1_000 >= sunOpenPermille * spots.count ? afternoonSun(over: world) : nil
        let faces = spots.prefix(Int(facingReach / step)).reduce(into: (x: 0.0, y: 0.0)) {
            $0.x += $1.isTurned ? -$1.dx : $1.dx
            $0.y += $1.isTurned ? -$1.dy : $1.dy
        }
        var bearing: Int?
        if let sun, hypot(faces.x, faces.y) > 0.001 {
            // Clockwise from north; the plan's y runs south.
            let heading = atan2(faces.x, -faces.y) * 180 / .pi
            bearing = Map3DPassengerWindowSeatEngine.normalizeSignedBearing(Int(((sun.azimuth - heading) * 10).rounded()))
        }
        return .init(leftWaterPermille: left * 1_000 / spots.count, rightWaterPermille: right * 1_000 / spots.count,
                     sunElevationDecideg: bearing == nil ? nil : sun.map { Int(($0.elevation * 10).rounded(.down)) }, sunBearingDecideg: bearing)
    }

    /// The sun while it goes down over `world` on a day without rain.
    static func afternoonSun(over world: GameWorld) -> (elevation: Double, azimuth: Double)? {
        let time = world.clock.now
        guard world.weather(onDay: time.date.day) == .clear else { return nil }
        let sun = Map3DSunPath.position(day: Map3DSunPath.realDayOfYear(gameDay: time.date.day), minute: Double(time.minuteOfDay),
                                        at: Map3DSunPlace(world: world))
        return sun.hourAngle > 0 && sun.elevation >= 0 ? (sun.elevation, sun.azimuth) : nil
    }

    /// A place on the way ahead, in world units, and the way the train runs
    /// there, one unit long.
    struct Spot: Equatable {
        let x: Double, y: Double
        let dx: Double, dy: Double
        let inTunnel: Bool
        /// Whether it will have turned back since where it is now, so what
        /// is on its left there is on its right now.
        let isTurned: Bool
    }

    /// Places ``step`` apart along the way `train` will run, from stop to
    /// stop of its timetable and turned back where it turns back.
    static func spots(ahead train: Train, in world: GameWorld) -> [Spot] {
        way(ahead: train, in: world, step: step, reach: reach).spots
    }

    /// Whether `traversal`'s edge is in a tunnel `along` units from where
    /// the train came onto it.
    static func isTunnel(_ traversal: TrackTraversal, at along: Int64, in world: GameWorld) -> Bool {
        guard let edge = world.trackEdge(traversal.edge), let length = world.trackGeometry(of: traversal.edge)?.length else { return false }
        let fromStart = traversal.direction == .forward ? along : length - along
        return edge.sectionSpans.contains { $0.kind == .tunnel && $0.start <= fromStart && fromStart <= $0.end }
    }

    /// ``spots(ahead:in:)`` `step` metres apart for `reach` metres, and how
    /// many metres on each stop of the timetable it comes to is (decision
    /// 2583): the last one may be past `reach`.
    static func way(ahead train: Train, in world: GameWorld, step: Double, reach: Double) -> (spots: [Spot], stops: [Double]) {
        guard var position = train.position else { return ([], []) }
        let unit = Double(WorldCoordinate.unitsPerMetre)
        let most = Int(reach / step)
        var spots: [Spot] = [], next = 0.0, turned = false
        var stopsAt: [Double] = [], travelled = 0.0

        /// Runs along `traversal` from `start` to `end`.
        func run(_ traversal: TrackTraversal, from start: Int64, to end: Int64) {
            guard let geometry = world.trackGeometry(of: traversal.edge) else { return }
            let last = min(end, geometry.length)
            guard last > start else { return }
            while spots.count < most, start + Int64(next) <= last {
                let along = start + Int64(next)
                let place = geometry.location(at: along, going: traversal.direction)
                let way = (x: Double(place.direction.dx), y: Double(place.direction.dy)), long = max(hypot(way.x, way.y), 1)
                spots.append(Spot(x: Double(place.position.x), y: Double(place.position.y), dx: way.x / long, dy: way.y / long,
                                  inTunnel: isTunnel(traversal, at: along, in: world), isTurned: turned))
                next += step * unit
            }
            next -= Double(last - start)
        }
        func follow(_ traversals: [TrackTraversal], end: Int64?, toStop: Bool) {
            guard case .onEdge(let first, let offset) = position else { return }
            let ways = [first] + traversals
            // What of each way it runs along; the whole of it counts, past
            // the last place too.
            func stretch(_ index: Int) -> (from: Int64, to: Int64, length: Int64)? {
                guard let length = world.trackGeometry(of: ways[index].edge)?.length else { return nil }
                return (index == 0 ? offset : 0, index == ways.count - 1 ? end ?? length : length, length)
            }
            if toStop {
                travelled += ways.indices.reduce(0) { $0 + (stretch($1).map { Double(max(min($0.to, $0.length) - $0.from, 0)) } ?? 0) }
                stopsAt.append(travelled / unit)
            }
            for (index, way) in ways.enumerated() {
                guard spots.count < most, let (from, to, length) = stretch(index) else { return }
                run(way, from: from, to: to)
                position = .onEdge(way, offset: min(max(to, 0), length))
            }
        }

        let stops = train.timetable
        guard let execution = train.execution, stops.indices.contains(execution.stop) else {
            follow(world.pathAhead(of: train.id), end: nil, toStop: false)
            return (spots, stopsAt)
        }
        var stop = execution.stop
        var standing = if case .waitingAtStop = execution { true } else { false }
        // Every stop at most once round, so stops at one place never spin it.
        for _ in 0...stops.count where spots.count < most {
            if standing {
                if stops[stop].reverses, case .onEdge(let way, let offset) = position, let length = world.trackGeometry(of: way.edge)?.length {
                    position = .onEdge(way.reversed, offset: length - min(offset, length))
                    turned.toggle()
                }
                stop += 1
                if stop == stops.count {
                    guard train.timetablePeriod != nil else { break }
                    stop = 0
                }
            }
            guard let path = world.path(from: position, toStation: stops[stop].station, length: train.length) else {
                if spots.isEmpty { follow(world.pathAhead(of: train.id), end: nil, toStop: false) }
                break
            }
            follow(path.traversals, end: path.end, toStop: true)
            standing = true
        }
        return (spots, stopsAt)
    }

    /// Where the sea is.
    struct Sea {
        let world: GameWorld
        let grid: WaterGrid?
        let frame: RealWorldFrame?

        init(world: GameWorld, grid: WaterGrid?) {
            self.world = world
            frame = RealWorldFrame(world: world)
            self.grid = frame == nil ? nil : grid
        }

        func isSeen(from spot: Spot, toLeft: Bool) -> Bool {
            let unit = Double(WorldCoordinate.unitsPerMetre)
            // The plan's y runs south, so the left of (dx, dy) is (dy, -dx).
            let side = toLeft ? (x: spot.dy, y: -spot.dx) : (x: -spot.dy, y: spot.dx)
            let water = Map3DWindowSeatOutlook.outward.map { isWater(x: spot.x + side.x * $0 * unit, y: spot.y + side.y * $0 * unit) }
            return water.last == true && water.count { $0 } >= 2
        }

        func isWater(x: Double, y: Double) -> Bool {
            if let grid, let frame {
                let place = frame.coordinate(worldX: x, worldY: y)
                return grid.isWater(latitude: place.latitude, longitude: place.longitude)
                    && !Self.isLake(latitude: place.latitude, longitude: place.longitude)
            }
            let cell = Double(Land.cellLength)
            return world.terrain.isWater(row: Int((y / cell).rounded(.down)), column: Int((x / cell).rounded(.down)))
        }

        /// Lake Biwa: water wide enough to pass for the sea, which it is not.
        static func isLake(latitude: Double, longitude: Double) -> Bool {
            (34.95...35.55).contains(latitude) && (135.83...136.30).contains(longitude)
        }
    }
}
