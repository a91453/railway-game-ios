import GameCore

// Decision 2345: how the 3D map's traffic stands at a red light and goes at
// the green, by what kind of vehicle each one is, and Taiwan's scooter box
// (機慢車停等區) ahead of the cars. Decision 596 has one gap and one moment's
// wait for every vehicle (``Map3DStreetStops``); here a scooter stands closer
// and goes sooner than a car, and a bus or a lorry stands farther and goes
// later.
//
// Rules alone, in 64 bits: nothing is kept from one frame to the next.
// Decision 2351: ``Map3DStreetStops`` drives the streets by them. Android's
// `Map3DTrafficSignalQueueEngine` is the same, operation by operation: change
// both, and the golden table the two tests share.
//
// The box is that of 道路交通標誌標線號誌設置規則 第 174-2 條: at a junction
// with signals, where the limit is 60 km/h or less, 2.5 to 6 m deep, behind
// the stop line and ahead of the cars.

/// Decision 2345: a lane's queue at a signal. Distances are metres along the
/// lane the way its traffic goes, times are seconds.
enum Map3DTrafficSignalQueue {
    // MARK: The kinds of vehicle

    /// How a vehicle stands in a queue and leaves it.
    enum QueueClass: String, CaseIterable, Sendable {
        case scooter
        case car
        case heavy

        /// How far from the tail of the one ahead it stops.
        var stoppingGap: Double {
            switch self {
            case .scooter: 0.8
            case .car: 2.0
            case .heavy: 3.0
            }
        }

        /// How long after the one ahead it pulls away.
        var reactionDelay: Double {
            switch self {
            case .scooter: 0.3
            case .car: 0.8
            case .heavy: 1.2
            }
        }

        /// How long after the green it pulls away when it is first.
        var firstStartDelay: Double {
            switch self {
            case .scooter: 0.6
            case .car: 1.0
            case .heavy: 1.4
            }
        }

        /// Half its length, for a vehicle whose own is not given.
        var defaultHalfLength: Double {
            switch self {
            case .scooter: 0.9
            case .car: 2.2
            case .heavy: 5.2
            }
        }
    }

    /// A street model's class; `nil` for a figure on foot.
    static func queueClass(of model: Map3DStreetModel) -> QueueClass? {
        switch model {
        case .walking, .standing, .commuterWalking, .commuterStanding: nil
        case .bus, .lowFloorBus, .coachBus, .midiBus, .doubleDecker, .minibus, .garbageTruck, .recyclingTruck: .heavy
        default: model.isScooter ? .scooter : .car
        }
    }

    /// From this long a special vehicle is a lorry; a shorter one (an
    /// ambulance, a delivery van) stands and goes as a car.
    static let heavyLength = 6.0

    /// The class of a special vehicle (a lorry, an ambulance…) by its length.
    static func queueClass(ofLength length: Double) -> QueueClass { length >= heavyLength ? .heavy : .car }

    /// Braking and pulling away, metres a second squared, as decision 596's.
    static let braking = Map3DStreetStops.braking
    static let pulling = Map3DStreetStops.pulling

    // MARK: Flow

    /// The mean time between one vehicle's start and the next's in a queue
    /// of `classes`, one entry a vehicle (of cars, when empty).
    static func averageReactionDelay(for classes: [QueueClass]) -> Double {
        mean(classes) { $0.reactionDelay }
    }

    private static func mean(_ classes: [QueueClass], _ value: (QueueClass) -> Double) -> Double {
        guard !classes.isEmpty else { return value(.car) }
        var sum = 0.0
        for one in classes { sum += value(one) }
        return sum / Double(classes.count)
    }

    /// The shortest time between vehicles entering a lane with signals at
    /// `speed`, for traffic mixed as `classes`: few enough that the shorter
    /// green clears what a cycle brings, so the queue does not grow: by each
    /// class's own length, gap and reaction, and less the time the first one
    /// takes to get going.
    static func effectiveHeadway(speed: Double, classes: [QueueClass]) -> Double {
        let speed = max(speed, 1)
        let green = Double(Map3DPedestrianSignal.window(.cross).count)
        var first = classes.isEmpty ? QueueClass.car.firstStartDelay : 0
        for one in classes { first = max(first, one.firstStartDelay) }
        let usable = max(green - first - speed / pulling / 2, 1)
        let room = mean(classes) { 2 * $0.defaultHalfLength + $0.stoppingGap }
        return Double(Map3DSignalTiming.cycle) / usable * (averageReactionDelay(for: classes) + room / speed) * 1.1
    }

    // MARK: Amber

    /// Whether a vehicle at `speed`, its front `distanceToStopLine` before
    /// the line as the light turns amber, goes on: it is over the line, or
    /// cannot stop before it.
    static func shouldProceedOnYellow(speed: Double, distanceToStopLine: Double, braking: Double = braking) -> Bool {
        distanceToStopLine <= 0 || speed * speed / (2 * braking) > distanceToStopLine
    }

    // MARK: The junction

    /// The clear stretch between the crossing and the first line before it.
    static let crosswalkGap = Map3DRoadMarkings.stopGap
    /// The scooter box: how deep, how wide a scooter's place in it is, and
    /// how many rows.
    static let scooterBoxDepth = Map3DRoadMarkings.scooterBoxDepth
    static let scooterColumnWidth = 0.9
    static let scooterRows = 2
    /// How long after the box's last scooter the first vehicle behind it goes.
    static let afterScooterBoxDelay = 1.0

    /// Whether a signal's approach along a road of `kind` has a scooter box:
    /// Taiwan's alone, on a street of 60 km/h or less. Decision 2351: the
    /// paint (``Map3DRoadMarkings``) and the queue both ask here.
    static func hasScooterBox(_ kind: Map3DBaseMap.RoadKind, isRamp: Bool = false, in region: Map3DStreetRegion) -> Bool {
        guard region.hasScooterBoxes, !isRamp else { return false }
        switch kind {
        case .primary, .secondary, .tertiary, .minor: return true
        case .service, .trunk, .motorway: return false
        }
    }

    /// One lane coming to a junction, and what its signal shows.
    struct Junction: Sendable {
        var region: Map3DStreetRegion
        var kind: Map3DBaseMap.RoadKind
        var isRamp = false
        /// Without signals nobody is held: as if the light were green.
        var hasSignal = true
        var laneWidth: Double
        /// Where the crossing begins, on the side the traffic comes from.
        var crosswalkStart: Double
        var crosswalkWidth = Map3DRoadMarkings.crosswalkDepth
        /// What the traffic drives at once it is going.
        var speed: Double
        var light: Map3DSignalTiming.Light
        /// How long the light has shown that.
        var elapsed = 0.0
        var density = Map3DTrafficDensity.normal
        /// The most this lane may draw at `1×`: the device's, or what other
        /// lanes have left of it.
        var limits = Map3DStreetLimits(.full)
        var gameSpeed = GameSpeed.x1

        var crosswalkEnd: Double { crosswalkStart + crosswalkWidth }

        var hasScooterBox: Bool { hasSignal && Map3DTrafficSignalQueue.hasScooterBox(kind, isRamp: isRamp, in: region) }

        var scooterBoxDepth: Double { hasScooterBox ? Map3DTrafficSignalQueue.scooterBoxDepth : 0 }
        /// How many scooters stand side by side in the box.
        var scooterColumns: Int {
            guard laneWidth.isFinite else { return 1 }
            return max(1, Int((laneWidth / Map3DTrafficSignalQueue.scooterColumnWidth).rounded(.down)))
        }
        var scooterCapacity: Int { hasScooterBox ? scooterColumns * Map3DTrafficSignalQueue.scooterRows : 0 }
        /// The first line before the crossing: the box's front, or the cars'
        /// stop line where there is no box.
        var frontLine: Double { crosswalkStart - Map3DTrafficSignalQueue.crosswalkGap }
        /// Where the cars stop.
        var carStopLine: Double { frontLine - scooterBoxDepth }

        /// The most that is drawn: no traffic of the street's own at
        /// ``Map3DTrafficDensity/none``, and from `60×` half the vehicles
        /// but as many buses.
        var shownLimits: Map3DStreetLimits {
            density == .none ? Map3DStreetLimits(people: 0, vehicles: 0, buses: 0) : limits.scaledForSpeed(gameSpeed)
        }
    }

    // MARK: The queue

    /// A vehicle of the lane, the lane's given from the front back.
    struct Vehicle: Sendable {
        var queueClass: QueueClass
        var halfLength: Double
        var isBus: Bool
        /// Where its middle was and how fast it came as the light changed to
        /// what it shows; `nil` for one that already stood in the queue.
        var coming: (position: Double, speed: Double)?

        init(_ queueClass: QueueClass, halfLength: Double? = nil, isBus: Bool = false, coming: (position: Double, speed: Double)? = nil) {
            self.queueClass = queueClass
            self.halfLength = halfLength ?? queueClass.defaultHalfLength
            self.isBus = isBus
            self.coming = coming
        }
    }

    enum State: String, Sendable {
        /// Standing in the queue or the scooter box.
        case waiting
        /// Pulled away at the green.
        case launched
        /// Never stopped: past the line, or unable to stop before it.
        case proceeding
    }

    /// Where a vehicle is.
    struct Placement: Sendable, Equatable {
        /// Which of the vehicles given it is.
        let index: Int
        let queueClass: QueueClass
        let halfLength: Double
        let isBus: Bool
        /// Its place across the scooter box, 0 at the kerb; `nil` outside it.
        let column: Int?
        /// How far from the lane's middle, positive toward the kerb (the
        /// right in Taiwan: times ``Map3DStreetRegion/trafficSide``).
        let lateralOffset: Double
        /// Its middle.
        let positionAlongLane: Double
        /// From its front to the line it stops at, negative once over it.
        let distanceToStopLine: Double
        /// How long after the green it pulls away; 0 for one that never stopped.
        let launchDelaySeconds: Double
        let state: State

        var isInScooterBox: Bool { column != nil }
        fileprivate var tail: Double { positionAlongLane - halfLength }
    }

    /// Which of `fleet` are drawn within the junction's limits: its buses
    /// first, so that fast-forward takes none of them, then the others from
    /// the front.
    static func shown(_ fleet: [Vehicle], at junction: Junction) -> [Int] {
        let limits = junction.shownLimits
        var buses = max(min(limits.buses, limits.vehicles, fleet.count { $0.isBus }), 0)
        var others = max(limits.vehicles - buses, 0)
        return fleet.indices.filter { index in
            if fleet[index].isBus {
                buses -= 1
                return buses >= 0
            }
            others -= 1
            return others >= 0
        }
    }

    /// Where each of `fleet` (from the front back) that is drawn is, in the
    /// order given. One that stops is where it comes to rest; slowing into
    /// it is ``Map3DStreetStops``'s. Whoever comes after one that stops
    /// stops too, a scooter in the box while it has room.
    static func solve(_ fleet: [Vehicle], at junction: Junction) -> [Placement] {
        let front = junction.frontLine, carLine = junction.carStopLine
        let columns = junction.scooterColumns, capacity = junction.scooterCapacity
        let light = junction.hasSignal ? junction.light : .green

        var going: [(index: Int, line: Double)] = [], boxed: [Int] = [], file: [Int] = []
        for index in shown(fleet, at: junction) {
            let vehicle = fleet[index], fits = vehicle.queueClass == .scooter && boxed.count < capacity
            let line = fits ? front : carLine
            if boxed.isEmpty, file.isEmpty, let coming = vehicle.coming,
               goesOn(speed: coming.speed, distance: line - (coming.position + vehicle.halfLength), light: light) {
                going.append((index, line))
            } else if fits {
                boxed.append(index)
            } else {
                file.append(index)
            }
        }

        var placed: [Placement] = []
        // The tail nobody behind may come closer to than their gap.
        var tail = Double.infinity
        func place(_ index: Int, column: Int?, lateral: Double, behind tail: Double, at target: Double, line: Double, delay: Double,
                   state: State) -> Placement {
            let vehicle = fleet[index]
            let position = min(target, tail - vehicle.halfLength - vehicle.queueClass.stoppingGap)
            return Placement(index: index, queueClass: vehicle.queueClass, halfLength: vehicle.halfLength, isBus: vehicle.isBus, column: column,
                             lateralOffset: lateral, positionAlongLane: position, distanceToStopLine: line - (position + vehicle.halfLength),
                             launchDelaySeconds: delay, state: state)
        }
        /// How far one that goes `delay` after the green has come, and
        /// whether it has gone.
        func launched(_ delay: Double) -> (distance: Double, state: State) {
            guard light == .green, junction.elapsed >= delay else { return (0, .waiting) }
            return (travelled(junction.elapsed - delay, speed: junction.speed), .launched)
        }

        for (index, line) in going {
            let coming = fleet[index].coming ?? (0, 0)
            let one = place(index, column: nil, lateral: 0, behind: tail, at: coming.position + coming.speed * junction.elapsed, line: line,
                            delay: 0, state: .proceeding)
            placed.append(one)
            tail = one.tail
        }

        // The box, row by row from the front, each row from the kerb. Where
        // each stands (`stand`, its tail) and where it is are kept apart:
        // the queue behind forms from the first.
        let pitch = junction.laneWidth / Double(columns), scooter = QueueClass.scooter
        var stand = [Double](repeating: .infinity, count: columns), now = [Double](repeating: tail, count: columns)
        var lastLaunch: Double?
        for (order, index) in boxed.enumerated() {
            let column = order % columns, row = order / columns, half = fleet[index].halfLength
            let spot = min(front - half, stand[column] - half - scooter.stoppingGap)
            let delay = scooter.firstStartDelay + Double(row) * scooter.reactionDelay
            let (distance, state) = launched(delay)
            let one = place(index, column: column, lateral: (Double(columns - 1) / 2 - Double(column)) * pitch, behind: now[column],
                            at: spot + distance, line: front, delay: delay, state: state)
            placed.append(one)
            stand[column] = spot - half
            now[column] = one.tail
            lastLaunch = delay
        }

        // The lane's queue, one behind another: behind the cars' line, and
        // behind every scooter of the box.
        var standing = Double.infinity, delay = 0.0
        for column in 0..<columns {
            standing = min(standing, stand[column])
            tail = min(tail, now[column])
        }
        for (order, index) in file.enumerated() {
            let vehicle = fleet[index], half = vehicle.halfLength
            let spot = min(carLine - half, standing - half - vehicle.queueClass.stoppingGap)
            if order > 0 {
                delay += vehicle.queueClass.reactionDelay
            } else {
                delay = lastLaunch.map { $0 + afterScooterBoxDelay } ?? vehicle.queueClass.firstStartDelay
            }
            let (distance, state) = launched(delay)
            let one = place(index, column: nil, lateral: 0, behind: tail, at: spot + distance, line: carLine, delay: delay, state: state)
            placed.append(one)
            standing = spot - half
            tail = one.tail
        }
        return placed.sorted { $0.index < $1.index }
    }

    /// Whether one that comes at `speed`, its front `distance` before its
    /// line, goes on past `light` when nobody ahead has stopped.
    private static func goesOn(speed: Double, distance: Double, light: Map3DSignalTiming.Light) -> Bool {
        switch light {
        case .green: true
        case .amber: shouldProceedOnYellow(speed: speed, distanceToStopLine: distance)
        case .red, .redAmber: distance <= 0
        }
    }

    /// How far a vehicle is `time` after pulling away, up to `speed`.
    static func travelled(_ time: Double, speed: Double) -> Double {
        let speed = max(speed, 0.5), reach = speed / pulling
        guard time > 0 else { return 0 }
        return time < reach ? pulling * time * time / 2 : speed * (time - reach / 2)
    }

    // MARK: What always holds

    enum Invariant: String, CaseIterable, Sendable {
        /// Nobody is closer to the one ahead than their gap.
        case spacing
        /// Nobody waits on the crossing.
        case crosswalk
        /// The box holds scooters alone, no more than it has room for; the
        /// rest wait behind the cars' line.
        case scooterBox
        /// No more vehicles, or buses, than are to be drawn.
        case limits
    }

    /// A rule broken, and by which vehicle (−1 for all of them together).
    struct Violation: Sendable, Equatable {
        let invariant: Invariant
        let index: Int
    }

    /// Rounding allowed in a distance, metres.
    static let tolerance = 0.05

    /// Which of the four rules `placements` break, however they were made:
    /// none, when all is well. For tests and debugging.
    static func validateInvariants(_ placements: [Placement], at junction: Junction) -> [Violation] {
        var broken: [Violation] = []

        // The lane's queue is behind each column of the box in turn.
        let inBox = placements.filter(\.isInScooterBox)
        for column in Set(inBox.compactMap(\.column)).union([0]).sorted() {
            let line = placements.filter { $0.column == nil || $0.column == column }.sorted { $0.positionAlongLane > $1.positionAlongLane }
            for (ahead, behind) in zip(line, line.dropFirst()) {
                let least = ahead.halfLength + behind.halfLength + behind.queueClass.stoppingGap - tolerance
                if !(ahead.positionAlongLane - behind.positionAlongLane >= least) {
                    broken.append(Violation(invariant: .spacing, index: behind.index))
                }
            }
        }

        let waiting = placements.filter { $0.state == .waiting }
        for one in waiting where one.positionAlongLane + one.halfLength > junction.crosswalkStart && one.tail < junction.crosswalkEnd {
            broken.append(Violation(invariant: .crosswalk, index: one.index))
        }

        let capacity = junction.scooterCapacity
        if inBox.count > capacity { broken.append(Violation(invariant: .scooterBox, index: -1)) }
        for one in inBox where one.queueClass != .scooter { broken.append(Violation(invariant: .scooterBox, index: one.index)) }
        for one in waiting where !one.isInScooterBox {
            let hasRoom = one.queueClass == .scooter && inBox.count < capacity
            if hasRoom || one.positionAlongLane + one.halfLength > junction.carStopLine + tolerance {
                broken.append(Violation(invariant: .scooterBox, index: one.index))
            }
        }

        let limits = junction.shownLimits
        if placements.count > limits.vehicles || placements.count(where: \.isBus) > limits.buses {
            broken.append(Violation(invariant: .limits, index: -1))
        }
        return broken
    }
}
