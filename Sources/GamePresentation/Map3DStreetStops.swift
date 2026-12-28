import Foundation
import GameCore

// Decision 596: the 3D map's street traffic waits at the stop line while its
// signal (decision 429) is not green, and the people on the pavements wait
// at a zebra crossing while its little green man (decision 445) is red or
// flashing. Nothing is kept from one frame to the next: as before (decision
// 259) where a vehicle or a walker is comes from the clock alone. A trip
// along a road lasts a whole number of the signals' 70 s cycles, so every
// trip meets the same lights at the same moments and its stops are worked
// out afresh from its start each frame; the rest of the time a vehicle is
// off the road and a walker stands where it set out. A vehicle queues
// behind the one ahead of it, which stopped first and goes first.
//
// Decision 2351: how close each kind stands, when it goes, the scooter box
// and who goes on at amber are ``Map3DTrafficSignalQueue``'s (decision 2345).
// The scooters pass the queue along the kerb to the box, so a vehicle may
// leave a line in another place in the traffic than it came to it in.
//
// The rules of the road were first those of this repository's 3D city view
// (`Web/CityView/src/world/traffic.js`, MIT): a vehicle over its stop line
// goes on, a gap and a moment's wait behind the one ahead. Its vehicles keep their state frame by frame; here they do
// not. bumpinto-world (`docs/research/BUMPINTO_WORLD_2026-11-05.md`, row 1)
// was read for what it does (a bus stops at a signal not green ahead, walkers
// wait at red and while it flashes); none of its code is used.

extension Map3DStreetLife {
    /// Decision 596: where a lane's traffic going one way stops for a
    /// signal: how far along the lane's path the stop line is, metres, the
    /// way that traffic goes (1 along the path, −1 against it), its road and
    /// its junction's group.
    /// Decision 2351: and its road's class, which the scooter box goes by.
    public struct Stop: Sendable, Equatable {
        public let at: Float
        public let direction: Float
        public let road: Map3DSignalTiming.Road
        public let group: Int
        let kind: Map3DBaseMap.RoadKind
    }

    /// Decision 596: where a pavement's path crosses a road on a zebra with
    /// signals, from and to how far along it, metres, with the road whose
    /// little green man its walkers wait for (``Map3DPedestrianSignal``) and
    /// its junction's group.
    public struct Crossing: Sendable, Equatable {
        public let from: Float
        public let to: Float
        public let road: Map3DSignalTiming.Road
        public let group: Int
    }
}

/// Decision 596: when the street's traffic and walkers may go on, and their
/// trips with the stops the signals make.
enum Map3DStreetStops {
    /// Decision 1664: bus shelter architectural variant selected for street stops.
    enum ShelterVariant: Equatable, Sendable {
        /// Classic kerbside bus shelter from ``Map3DProp/busStop``.
        case standard
        /// Studio Wave A1 cantilevered transit shelter (``Map3DStreetFurnitureWaveA1/busShelter``).
        case cantileverWaveA1
    }

    /// Selects a shelter variant deterministically for a bus stop on `roadKind`
    /// with available pavement width `pavement` metres.
    static func shelterVariant(for roadKind: Map3DBaseMap.RoadKind, pavement: Double, seed: Int32) -> ShelterVariant {
        guard pavement >= 2.5 else { return .standard }
        switch roadKind {
        case .trunk, .primary:
            return .cantileverWaveA1
        case .secondary:
            return (seed & 1) == 0 ? .cantileverWaveA1 : .standard
        default:
            return .standard
        }
    }

    /// Returns the decoded model for `variant` (`facingPlusX` rotates the
    /// open kerbside face from +Y to +X for kit/plaza builders).
    static func shelterModel(_ variant: ShelterVariant, facingPlusX: Bool = false) -> Map3DModelPack.Model? {
        switch variant {
        case .standard:
            return Map3DProp.busStop.model()
        case .cantileverWaveA1:
            return Map3DStreetFurnitureWaveA1.model(.busShelter, facingPlusX: facingPlusX)
        }
    }

    /// When something may go on at a junction: a stretch of the signals'
    /// cycle and the junction's group.
    struct Window: Equatable, Sendable {
        let open: Range<Int64>
        let group: Int

        /// A vehicle's: while its road's signal is green.
        static func driving(_ road: Map3DSignalTiming.Road, group: Int) -> Window {
            Window(open: Map3DPedestrianSignal.window(road), group: group)
        }

        /// A walker's: while its little green man is lit and not flashing
        /// (decision 445: who reaches the kerb as it flashes waits).
        static func walking(_ road: Map3DSignalTiming.Road, group: Int) -> Window {
            let green = Map3DPedestrianSignal.window(road)
            return Window(open: green.lowerBound..<(green.upperBound - Map3DPedestrianSignal.flashing), group: group)
        }

        /// How far into its cycle the junction is at whole second `second`.
        private func phase(_ second: Int64) -> Int64 {
            let cycle = Map3DSignalTiming.cycle
            return ((second + Map3DSignalTiming.offset(group)) % cycle + cycle) % cycle
        }

        /// Whether it is open at `time` (game seconds; the lights change at
        /// whole seconds, as ``Map3DSignalTiming/Clock`` reads them).
        func isOpen(at time: Double) -> Bool {
            open.contains(phase(Int64(time.rounded(.down))))
        }

        /// The first moment from `time` on that is open and at least
        /// `delay` seconds after the stretch opened.
        func next(from time: Double, delay: Double) -> Double {
            let cycle = Map3DSignalTiming.cycle
            let wait = min(delay, Double(open.count) - 0.5)
            let second = time.rounded(.down), at = phase(Int64(second))
            if open.contains(at) {
                let start = second - Double(at - open.lowerBound)
                return max(time, start + wait)
            }
            let ahead = ((open.lowerBound - at) % cycle + cycle) % cycle
            return second + Double(ahead) + wait
        }
    }

    /// A trip's length, seconds: a whole number of cycles, at least
    /// `moving` and the longest each of `stops` stops can make it wait.
    static func lap(moving: Double, stops: Int) -> Double {
        let cycle = Double(Map3DSignalTiming.cycle)
        return cycle * ((moving + Double(stops) * cycle + 10) / cycle).rounded(.up)
    }

    // MARK: Vehicles

    /// A vehicle's braking (3 m/s², gentler than `traffic.js`'s 6) and its
    /// pulling away (2.2 m/s², `traffic.js`'s), metres a second squared.
    static let braking = 3.0
    static let pulling = 2.2

    /// Decision 2351: how far out from the middle of the lane (toward the
    /// kerb) a scooter rides where there are scooter boxes, metres: clear of
    /// a bus or a lorry beside it (1.28 and its own 0.34), so that it can
    /// pass the queue to the box.
    static let kerbTrack = 1.65
    /// Over how many metres a scooter from the box comes back to that track
    /// once it is up to speed, and over how many it turns into its place.
    static let mergeLength = 25.0
    static let turnInLength = 14.0
    /// The least from one's tail to the next's front once a green's traffic
    /// is up to speed, metres.
    static let ridingGap = 0.7
    /// How far behind the scooter that is to stand beside it one is, middle
    /// to middle, metres, while that one has still so far to go: it has
    /// turned out of the way by then.
    static let turningGap = 2.0
    static let turnedBy = 0.7

    /// How much sooner than the line before, or than the one ahead slows, one
    /// may begin to slow for that one to rest first, metres: the second of two
    /// scooters side by side came 2.3 m behind the first but stands 2.6 m
    /// behind it. So gently at first that it is over the line some hundredths
    /// of a second later.
    static let earlySlowing = 3.5
    /// Between two lines too near one another to get up to speed: how much
    /// sooner than elsewhere, at the most, one may be up to it, as a share
    /// of the time, so that it comes to rest no sooner than the one ahead.
    static let briskPull = 0.75

    /// A line a lane's traffic waits at: the junction it is of, measured
    /// the way the vehicles go, and when they may cross it.
    struct Line: Sendable {
        let junction: Map3DTrafficSignalQueue.Junction
        let window: Window
        /// Where the crossing on the junction's far side ends: a vehicle
        /// standing beyond has its tail clear of the junction.
        let clear: Double

        /// How far apart a junction's two crossings are taken to be, outside
        /// to outside, where no traffic comes the other way.
        static let across = 20.0

        /// The line whose painted middle is `at` metres along the way, the
        /// one of the traffic the other way at the junction's far side at
        /// `opposite`.
        init(at: Double, opposite: Double? = nil, kind: Map3DBaseMap.RoadKind, region: Map3DStreetRegion, window: Window, speed: Double) {
            let depth = Map3DTrafficSignalQueue.hasScooterBox(kind, in: region) ? Map3DTrafficSignalQueue.scooterBoxDepth : 0
            let start = at + Map3DRoadMarkings.stopDepth / 2 + depth + Map3DTrafficSignalQueue.crosswalkGap
            // How many may be drawn is the frame's to say.
            junction = Map3DTrafficSignalQueue.Junction(region: region, kind: kind, laneWidth: Double(region.laneWidth(kind)), crosswalkStart: start,
                                                        speed: speed, light: .red, limits: Map3DStreetLimits(people: 0, vehicles: 1_000_000, buses: 1_000_000))
            self.window = window
            clear = opposite.map { $0 - (start - at) } ?? start + Self.across
        }

        /// When its `number`th green comes on and goes off.
        func opens(_ number: Int64) -> Double {
            Double(window.open.lowerBound - Map3DSignalTiming.offset(window.group) + number * Map3DSignalTiming.cycle)
        }
        func closes(_ number: Int64) -> Double { opens(number) + Double(window.open.count) }
        /// The last green to come on by `time`.
        func green(by time: Double) -> Int64 { Int64(((time - opens(0)) / Double(Map3DSignalTiming.cycle)).rounded(.down)) }
    }

    /// One vehicle of a way's traffic (a scooter beside another is one of its
    /// own): when it comes onto the lane, and how far out from the lane's
    /// middle it rides.
    struct Rider: Sendable {
        let kind: Map3DTrafficSignalQueue.QueueClass
        let half: Double
        let entry: Double
        let out: Double
    }

    /// Where a vehicle stood on its trip (its middle, metres along its way),
    /// from when (had it not slowed into it) and until when (had it been at
    /// its speed at once), seconds; it slows over `brake` either side of the
    /// first and pulls away over `pull` either side of the last.
    struct Stood: Sendable, Equatable {
        let at: Double
        let from: Double
        let until: Double
        let brake: Double
        var pull: Double
        /// How far out from the lane's middle it stood, how far out it came
        /// up, and over how many metres it turned in from there.
        let out: Double
        let via: Double
        let ramp: Double

        /// The same stand of a trip `seconds` later.
        fileprivate func moved(by seconds: Double) -> Stood {
            Stood(at: at, from: from + seconds, until: until + seconds, brake: brake, pull: pull, out: out, via: via, ramp: ramp)
        }
    }

    /// Where a vehicle is: how far along its way, how far out from the lane's
    /// middle, and how much farther out a metre on.
    struct Place: Sendable, Equatable {
        let along: Double
        let out: Double
        let turn: Double
    }

    /// One way along a lane with signals: its lines (the way the vehicles
    /// go), how fast, how far, and each trip's length.
    struct Lane: Sendable {
        let lines: [Line]
        let speed: Double
        let length: Double
        let lap: Double
        /// Where its scooters ride: ``kerbTrack``, as far as the road goes;
        /// `nil` where there is no box, and each keeps to its own.
        let track: Double?

        /// `lines` in the order they are met; `room` from the lane's middle
        /// to the kerb; the trip `cycles` longer than it need be.
        init(lines: [Line], speed: Float, length: Float, room: Double, cycles: Int = 0) {
            self.lines = lines
            self.speed = Double(max(speed, 0.5))
            self.length = Double(length)
            lap = Map3DStreetStops.lap(moving: Double(length) / self.speed, stops: lines.count) + Double(cycles) * Double(Map3DSignalTiming.cycle)
            track = lines.contains { $0.junction.hasScooterBox } ? min(Map3DStreetStops.kerbTrack, room - 0.1) : nil
        }

        /// Half the time it takes to stop, and to be up to speed again.
        var brake: Double { speed / Map3DStreetStops.braking / 2 }
        var pull: Double { speed / Map3DStreetStops.pulling / 2 }
        /// How far it goes while getting up to speed: a scooter from the box
        /// keeps its place among the others so far.
        var hold: Double { speed * pull }

        struct Trip: Sendable {
            var stood: [Stood] = []
            var end = 0.0
        }

        /// The trips of `riders`, all coming onto the lane within one trip's
        /// length: line by line, each waiting behind those ahead of it there
        /// (decision 2345's queue), the first of a trip behind the last of
        /// the trip before.
        func trips(_ riders: [Rider]) -> [Trip] {
            var trips = [Trip](repeating: Trip(), count: riders.count)
            var states = riders.map { (clock: $0.entry, at: 0.0, out: $0.out) }
            for (number, line) in lines.enumerated() {
                // In the order they come by, a lap's worth and enough of the
                // laps before and after it for the queues at its ends.
                let passing = riders.indices.map { index -> (index: Int, time: Double, late: Double) in
                    let time = states[index].clock - states[index].at / speed, late = -(time / lap).rounded(.down) * lap
                    return (index, time + late, late)
                }.sorted { ($0.time, $0.index) < ($1.time, $1.index) }
                var queue = Queue(way: self, line: line, behind: number > 0 ? lines[number - 1] : nil)
                for round in -1...1 {
                    let laps = Double(round) * lap
                    for one in passing {
                        let time = one.time + laps
                        guard time >= -2 * Double(Map3DSignalTiming.cycle), time < lap + Double(Map3DSignalTiming.cycle) else { continue }
                        let late = one.late + laps, state = states[one.index], rider = riders[one.index]
                        queue.arrive(Passing(rider: one.index, kind: rider.kind, half: rider.half, late: late, isKept: round == 0,
                                             clock: state.clock + late, at: state.at, out: state.out,
                                             last: trips[one.index].stood.last?.moved(by: late)))
                    }
                }
                queue.finish()
                for one in queue.gone where one.isKept {
                    guard let stand = one.stand?.moved(by: -one.late) else { continue }
                    if let last = one.last { trips[one.rider].stood[trips[one.rider].stood.count - 1].pull = last.pull }
                    trips[one.rider].stood.append(stand)
                    states[one.rider] = (stand.until, stand.at, stand.out)
                }
            }
            for index in riders.indices { trips[index].end = states[index].clock + (length - states[index].at) / speed }
            return trips
        }

        /// Where a vehicle that came onto the lane at `entry`, `out` from its
        /// middle, stood at `stood` and leaves it at `end` is at `time`
        /// (seconds, on the same clock), slowing into each stand and pulling
        /// away from it; `nil` once it has left the lane. Just before it
        /// comes onto it, somewhat behind its start: it may slow already.
        func place(_ stood: ArraySlice<Stood>, entry: Double, out: Double, end: Double, at time: Double) -> Place? {
            let local = entry - brake + Self.wrapped(time - entry + brake, lap)
            guard local < end else { return nil }
            var clock = entry, at = 0.0, next = stood.startIndex, along: Double?
            while next < stood.endIndex, along == nil {
                let stand = stood[next]
                if local <= stand.from - stand.brake {
                    along = at + speed * (local - clock)
                } else if local <= stand.from + stand.brake {
                    along = stand.at - speed * Self.squared(stand.from + stand.brake - local) / (4 * max(stand.brake, 1e-9))
                } else if local <= stand.until - stand.pull {
                    along = stand.at
                } else {
                    next += 1
                    (clock, at) = (stand.until, stand.at)
                    if local <= stand.until + stand.pull {
                        along = stand.at + speed * Self.squared(local - stand.until + stand.pull) / (4 * max(stand.pull, 1e-9))
                    }
                }
            }
            let here = along ?? at + speed * (local - clock)
            let across = across(here, from: next > stood.startIndex ? stood[next - 1] : nil, to: next < stood.endIndex ? stood[next] : nil, out: out)
            return Place(along: here, out: across.out, turn: across.turn)
        }

        /// How far out from the lane's middle a vehicle is `along` between
        /// two stands (or the lane's ends), and how much more a metre on.
        private func across(_ along: Double, from: Stood?, to: Stood?, out: Double) -> (out: Double, turn: Double) {
            guard let track, out != 0 else { return (out, 0) }
            let start = from?.out ?? out, via = to?.via ?? track
            let back = Self.eased((along - (from?.at ?? -hold) - hold) / Map3DStreetStops.mergeLength)
            var place = (out: start + (via - start) * back.share, turn: (via - start) * back.rate / Map3DStreetStops.mergeLength)
            if let to, to.ramp > 0 {
                let turn = Self.eased((along - (to.at - to.ramp)) / to.ramp)
                place = (place.out + (to.out - place.out) * turn.share, place.turn * (1 - turn.share) + (to.out - place.out) * turn.rate / to.ramp)
            }
            return place
        }

        /// From 0 to 1 as `t` does, starting and ending level.
        private static func eased(_ t: Double) -> (share: Double, rate: Double) {
            let t = min(max(t, 0), 1)
            return (t * t * (3 - 2 * t), 6 * t * (1 - t))
        }

        private static func squared(_ value: Double) -> Double { value * value }

        static func wrapped(_ value: Double, _ length: Double) -> Double {
            let r = value.truncatingRemainder(dividingBy: length)
            return r < 0 ? r + length : r
        }
    }

    /// A vehicle on its way to a line: since when it has been going at its
    /// speed, from where and how far out, and its last stand.
    private struct Passing {
        let rider: Int
        let kind: Map3DTrafficSignalQueue.QueueClass
        let half: Double
        /// How much later than its own trip it is taken here, and whether it
        /// is the lap's own rather than one of the laps beside it.
        let late: Double
        let isKept: Bool
        let clock: Double
        let at: Double
        let out: Double
        var last: Stood?
        /// Where it stands for this line.
        var stand: Stood?
    }

    /// The queue at one line, the vehicles given in the order they come by:
    /// ``Map3DTrafficSignalQueue``'s, made of trips.
    private struct Queue {
        private typealias Rules = Map3DTrafficSignalQueue

        let way: Lane
        let line: Line
        /// The one before it.
        let behind: Line?
        /// Those past the line, in the order they passed it.
        private(set) var gone: [Passing] = []
        /// Those waiting for green number `green`.
        private var waiting: [Passing] = []
        private var green: Int64 = 0
        /// When the tail of the last that went would have been at the lane's
        /// start, had it always gone at its speed.
        private var trail = -Double.infinity
        /// When the last of the lane's queue began to slow, and came to rest.
        private var slowed = Double.infinity
        private var rested = -Double.infinity
        /// The tail of the last that went at the green, when it went, and
        /// whether that was from the box.
        private var tail = Double.infinity
        private var left = -Double.infinity
        private var leftBox = false

        init(way: Lane, line: Line, behind: Line?) {
            self.way = way
            self.line = line
            self.behind = behind
        }

        /// When `one` is at `spot`, going on as it is.
        private func arrival(_ one: Passing, _ spot: Double) -> Double { one.clock + (spot - one.at) / way.speed }

        /// How long `one` may take over slowing to a stand it is at at `from`:
        /// all the way from the junction before, or from out of sight; or
        /// since the one ahead `slowed`, once over the line before, or
        /// `sooner` metres sooner than either.
        private func slowing(_ one: Passing, to from: Double, behind slowed: Double, sooner: Double = 0) -> Double {
            guard let behind else { return .infinity }
            return from - min(arrival(one, behind.clear + one.half), max(arrival(one, behind.junction.frontLine + one.half), slowed) - sooner / way.speed)
        }

        /// The line `one` stops at.
        private func front(_ one: Passing) -> Double {
            one.kind == .scooter ? line.junction.frontLine : line.junction.carStopLine
        }

        mutating func arrive(_ one: Passing) {
            let reach = arrival(one, front(one) - one.half)
            while !waiting.isEmpty {
                if reach < line.opens(green) {
                    waiting.append(one)
                    return
                }
                go()
            }
            // Those that went at the green are still pulling away ahead.
            let spot = min(line.junction.carStopLine, tail - one.kind.stoppingGap) - one.half
            let leave = max(left + (leftBox ? Rules.afterScooterBoxDelay : one.kind.reactionDelay), following(one, from: spot))
            if arrival(one, spot) < leave {
                let one = standing(one, at: spot, until: leave)
                if goes(one) { take(one) } else { (waiting, green) = ([one], green + 1) }
                return
            }
            let number = line.green(by: reach)
            // Over the line at green, or too near it at amber to stop.
            if crosses(one, from: one.last, over: front(one), by: line.closes(number)) {
                gone.append(one)
            } else {
                (waiting, green) = ([one], number + 1)
            }
        }

        mutating func finish() {
            while !waiting.isEmpty { go() }
        }

        /// The next of the lane's queue goes.
        private mutating func take(_ one: Passing) {
            guard let stand = one.stand else { return }
            gone.append(one)
            (tail, left, leftBox) = (stand.at - one.half, stand.until, false)
            (slowed, rested) = (stand.from - stand.brake, stand.from + stand.brake)
            trail = stand.until - tail / way.speed
        }

        /// The soonest `one` may be at its speed, going from `spot`, and
        /// clear of the tail of the last that went.
        private func following(_ one: Passing, from spot: Double) -> Double {
            trail + (spot + one.half + Map3DStreetStops.ridingGap) / way.speed
        }

        /// The green comes on: those waiting go, the box first, but for any
        /// that would not be over the line before it ends.
        private mutating func go() {
            let opens = line.opens(green), junction = line.junction
            var boxed: [(one: Passing, slows: Double, rest: Double)] = [], file: [Passing] = []
            // The tail of the lane's queue, at the farthest back.
            var back = min(junction.carStopLine, junction.frontLine - Self.rowPitch * Double(Rules.scooterRows) + Rules.QueueClass.scooter.stoppingGap)
            // Once a scooter turns in behind the queue, none comes past it.
            var isClosed = false
            for one in waiting {
                if !isClosed, let rest = rest(one, after: boxed, behind: file.isEmpty ? nil : back, opens: opens) {
                    boxed.append((one, rest.slows, rest.rest))
                } else {
                    back = min(one.stand?.at ?? .infinity, back - one.kind.stoppingGap - one.half) - one.half
                    file.append(one)
                    isClosed = isClosed || one.kind == .scooter && one.stand == nil
                }
            }
            waiting = []

            // The box, by decision 2345's places: in each row the first to
            // come goes farthest from the kerb, so none crosses one that
            // already stands.
            let columns = junction.scooterColumns
            let order = stride(from: 0, to: boxed.count, by: columns).flatMap { (start: Int) in (start..<min(start + columns, boxed.count)).reversed() }
            var places: [Rules.Placement?] = Array(repeating: nil, count: boxed.count)
            for place in Rules.solve(order.map { Rules.Vehicle(.scooter, halfLength: boxed[$0].one.half) }, at: junction) { places[order[place.index]] = place }
            tail = .infinity
            for case let place? in places { tail = min(tail, place.positionAlongLane - place.halfLength) }
            var delay: Double?
            // Where the front of the lane's queue stands.
            let head = file.first.map { first in first.stand.map { $0.at + first.half } ?? min(junction.carStopLine, tail - first.kind.stoppingGap) }
            trail = -.infinity
            for case (let (scooter, _, rest), let place?) in zip(boxed, places) {
                var one = scooter
                let at = place.positionAlongLane, from = arrival(one, at), start = opens + place.launchDelaySeconds
                let isOnTrack = isOnTrack(one, by: at - Map3DStreetStops.turnInLength)
                var ramp = Map3DStreetStops.turnInLength
                // Where the queue's first stands sooner, past it and round
                // its nose.
                if isOnTrack, let head, let first = file.first,
                   first.stand != nil || first.kind != .scooter && arrival(first, head - first.half) + way.brake < rest {
                    // One no wider than itself, from beside it on.
                    ramp = min(ramp, at - head + (first.kind == .scooter ? 2 * first.half : 0))
                }
                // Those of a row go at once, each a little less briskly than
                // the one before, and so come to ride in file.
                let pull = max(way.pull, following(one, from: at) - start)
                trail = start + pull - (at - one.half) / way.speed
                delay = place.launchDelaySeconds
                one.stand = Stood(at: at, from: from, until: start + pull, brake: rest - from, pull: pull, out: place.lateralOffset,
                                  via: isOnTrack ? way.track ?? one.out : one.out, ramp: one.last == nil ? ramp : min(ramp, at - one.at))
                gone.append(one)
            }
            leftBox = delay != nil
            left = opens + (delay ?? 0) + way.pull

            // The lane's queue behind it.
            var ends = tail, isHeld = false
            // Nobody comes to rest before the one ahead; a scooter, before
            // the box's last.
            (slowed, rested) = (.infinity, -.infinity)
            for (number, one) in file.enumerated() {
                let first = delay.map { $0 + Rules.afterScooterBoxDelay } ?? one.kind.firstStartDelay
                let wait = number == 0 ? first : (delay ?? 0) + one.kind.reactionDelay
                delay = wait
                let spot = one.stand?.at ?? min(junction.carStopLine - one.half, ends - one.half - one.kind.stoppingGap)
                let start = opens + wait
                let one = standing(one, at: spot, until: max(start + way.pull, following(one, from: spot)), going: start,
                                   box: one.kind == .scooter ? boxed.last.map { ($0.slows, $0.rest) } : nil)
                if let stand = one.stand { (slowed, rested) = (stand.from - stand.brake, stand.from + stand.brake) }
                ends = (one.stand?.at ?? spot) - one.half
                // The first always goes, so that the queue moves.
                isHeld = isHeld || number > 0 && !goes(one)
                if isHeld { waiting.append(one) } else { take(one) }
            }
            if isHeld { green += 1 }
        }

        /// From one row of the box to the next.
        private static let rowPitch = 2 * Rules.QueueClass.scooter.defaultHalfLength + Rules.QueueClass.scooter.stoppingGap

        /// Whether `one` rides on the scooters' track by `spot`.
        private func isOnTrack(_ one: Passing, by spot: Double) -> Bool {
            guard let track = way.track else { return true }
            return one.out == track || (one.last == nil ? -way.hold : one.at) + way.hold + Map3DStreetStops.mergeLength <= spot
        }

        /// When scooter `one` slows to and comes to rest in the box behind those already
        /// `boxed`, the lane's queue ending at `behind`; `nil` when it waits
        /// in the lane: no scooter, no room, the green on before it is there,
        /// or not yet on the track past the queue.
        private func rest(_ one: Passing, after boxed: [(one: Passing, slows: Double, rest: Double)], behind: Double?, opens: Double) -> (slows: Double, rest: Double)? {
            guard one.kind == .scooter, one.stand == nil, boxed.count < line.junction.scooterCapacity else { return nil }
            let columns = line.junction.scooterColumns, row = boxed.count / columns
            let spot = line.junction.frontLine - one.half - Double(row) * Self.rowPitch, from = arrival(one, spot)
            // The queue's cars slow down before they stand.
            if let behind, !isOnTrack(one, by: behind - way.speed * way.brake - 2) { return nil }
            var rest = from + way.brake
            if let last = boxed.last {
                rest = max(rest, last.rest)
                if !boxed.count.isMultiple(of: columns) {
                    // At rest `wait` after the one it is to stand beside:
                    // when that one, slowing over `slowing`, has `turnedBy`
                    // to go, `left` seconds before it rests, this one is
                    // `turningGap` behind it.
                    let slowing = last.rest - arrival(last.one, spot), sooner = last.rest - from
                    let left = (4 * Map3DStreetStops.turnedBy * slowing / way.speed).squareRoot()
                    let reach = 4 * (Map3DStreetStops.turnedBy + Map3DStreetStops.turningGap) / way.speed
                    let half = reach / 2 - left
                    let wait = half + max(half * half - left * left + reach * sooner, 0).squareRoot()
                    rest = max(rest, last.rest + wait)
                }
            }
            let scooter = Rules.QueueClass.scooter
            guard rest <= opens + scooter.firstStartDelay + Double(row) * scooter.reactionDelay,
                  rest - from <= min(slowing(one, to: from, behind: boxed.last?.slows ?? .infinity), from - one.clock - (one.last?.pull ?? -way.brake)) else { return nil }
            return (2 * from - rest, rest)
        }

        /// `one` standing in the lane's queue at `spot` until `leave`, having
        /// come there when it could: as much slowing and pulling away as the
        /// stand and the way to it allow, at rest no sooner than the one ahead
        /// (nor than the last in the `box`) where it can; or pulling away from
        /// `start` on.
        private func standing(_ one: Passing, at spot: Double, until leave: Double, going start: Double? = nil,
                              box: (slows: Double, rest: Double)? = nil) -> Passing {
            var one = one
            func share(from: Double) -> Double { min(1, max(leave - from, 0) / (way.brake + way.pull)) }
            let from = arrival(one, spot), begin = start ?? leave - way.pull
            var brake = max(way.brake * share(from: from),
                            min(min(rested, begin) - from, slowing(one, to: from, behind: slowed, sooner: Map3DStreetStops.earlySlowing)))
            if let box {
                brake = max(brake, min(min(max(rested, box.rest), begin) - from, slowing(one, to: from, behind: min(slowed, box.slows))))
            }
            // Nobody minds how it slows before it comes onto the lane.
            let before = one.last?.pull ?? 0, room = one.last == nil ? .infinity : max(from - one.clock, 0)
            if one.stand == nil, before + brake > room {
                // Both shorter by as much, but for what of the slowing it
                // takes to rest no sooner than the one ahead.
                let fits = room / (before + brake), least = min(before * fits, way.pull * Map3DStreetStops.briskPull)
                brake = max(brake * fits, min(min(brake, rested - from), room - least))
                one.last?.pull = room - brake
            } else if let stand = one.stand {
                brake = stand.brake
            }
            let turnsIn = way.track != nil && one.kind == .scooter
            let ramp = !turnsIn ? 0 : one.last == nil ? Map3DStreetStops.turnInLength : min(Map3DStreetStops.turnInLength, max(spot - one.at, 0))
            one.stand = Stood(at: spot, from: from, until: leave, brake: brake, pull: start.map { leave - $0 } ?? way.pull * share(from: from), out: turnsIn ? 0 : one.out,
                              via: turnsIn && isOnTrack(one, by: spot - ramp) ? way.track ?? one.out : one.out, ramp: ramp)
            return one
        }

        /// Whether `one`, which stands in the lane's queue, goes at this green.
        private func goes(_ one: Passing) -> Bool {
            crosses(one, from: one.stand, over: line.junction.carStopLine, by: line.closes(green))
        }

        /// Whether `one`, pulling away from `stand` (at its speed all along
        /// without one), is over `spot` as the light turns amber at `end`, or
        /// too near it to stop.
        private func crosses(_ one: Passing, from stand: Stood?, over spot: Double, by end: Double) -> Bool {
            var speed = way.speed, front = one.at + one.half + way.speed * (end - one.clock)
            if let stand {
                let time = max(end - (stand.until - stand.pull), 0), full = 2 * stand.pull
                front = stand.at + one.half + (time < full ? way.speed * time * time / (2 * full) : way.speed * (time - stand.pull))
                if time < full { speed = way.speed * time / full }
            }
            return Rules.shouldProceedOnYellow(speed: speed, distanceToStopLine: spot - front)
        }
    }

    /// One way along a lane with signals, worked out with the scene (the
    /// trips are the same every lap): its vehicles, when each comes onto the
    /// lane and leaves it, and where it stands on the way.
    struct Schedule: Sendable {
        let direction: Float
        let way: Lane
        /// Each vehicle's place in the way's traffic, and whether it is the
        /// scooter beside the one that has it.
        let slots: [(slot: Int32, isBeside: Bool)]
        /// How many places there are.
        let count: Int
        let riders: [Rider]
        let ends: [Double]
        /// Vehicle `i`'s stands are `stood[first[i]..<first[i + 1]]`.
        let first: [Int32]
        let stood: [Stood]

        init(direction: Float, way: Lane, count: Int, slots: [(slot: Int32, isBeside: Bool)], riders: [Rider]) {
            let trips = way.trips(riders)
            var first: [Int32] = [0], stood: [Stood] = []
            for trip in trips {
                stood += trip.stood
                first.append(Int32(stood.count))
            }
            self.direction = direction
            self.way = way
            self.slots = slots
            self.count = count
            self.riders = riders
            ends = trips.map(\.end)
            self.first = first
            self.stood = stood
        }

        /// Whether every trip is over before its next begins.
        var fits: Bool { zip(riders, ends).allSatisfy { $1 - $0.entry <= way.lap - way.brake } }

        /// Whether no queue reaches back over the junction before it: nobody
        /// behind the first of one stands on a crossing or between the two.
        var keepsClear: Bool {
            riders.indices.allSatisfy { rider in
                stands(rider).allSatisfy { stand in
                    let front = stand.at + riders[rider].half, tail = stand.at - riders[rider].half
                    return way.lines.allSatisfy { line in
                        front <= line.junction.frontLine + 1e-6 || tail >= line.clear - 1e-6
                            || way.lines.contains { abs($0.junction.carStopLine - front) < 1e-6 || abs($0.junction.frontLine - front) < 1e-6 }
                    }
                }
            }
        }

        func stands(_ rider: Int) -> ArraySlice<Stood> { stood[Int(first[rider])..<Int(first[rider + 1])] }

        /// Where vehicle `rider` is at `time`, or `nil` while it is off the
        /// lane.
        func place(_ rider: Int, at time: Double) -> Place? {
            way.place(stands(rider), entry: riders[rider].entry, out: riders[rider].out, end: ends[rider], at: time)
        }
    }

    // MARK: Walkers

    /// A walker's wait after its little green man lights, seconds, the
    /// least and the most (by its seed).
    static let stepOff: (least: Double, most: Double) = (0.3, 1.5)
    /// How far before a crossing's kerb a walker waits, metres.
    static let kerbGap: Float = 0.6
    /// The slowest a walker walks to fill its trip, as a share of its pace.
    static let slowest = 0.8

    /// Where a walker may wait for a crossing's little green man, metres
    /// along its way there and back.
    struct Wait: Sendable, Equatable {
        let at: Double
        let window: Window
    }

    /// A pavement's waits on the way up it and back (ascending), made with
    /// the scene: going out before each crossing's near side, coming back
    /// before its far side.
    struct Route: Sendable {
        let waits: [Wait]
        /// There and back, metres.
        let length: Double

        init(length: Float, crossings: [Map3DStreetLife.Crossing]) {
            let way = 2 * Double(length)
            var waits: [Wait] = []
            for crossing in crossings {
                let window = Window.walking(crossing.road, group: crossing.group)
                for at in [Double(crossing.from - Map3DStreetStops.kerbGap), way - Double(crossing.to + Map3DStreetStops.kerbGap)] {
                    waits.append(Wait(at: Lane.wrapped(at, way), window: window))
                }
            }
            self.waits = waits.sorted { $0.at < $1.at }
            self.length = way
        }
    }

    /// A walker's trip up and down a pavement and back from where it sets
    /// out: a whole number of the signals' cycles, at its pace or, to fill
    /// them, a little slower; the rest of the trip it stands where it set
    /// out.
    struct Walk {
        let route: Route
        let start: Double
        /// How far into the signals' clock its trips start, seconds.
        let phase: Double
        let stepOff: Double
        /// The first of the route's waits from `start` on.
        let first: Int
        private(set) var lap: Double
        private(set) var pace: Double

        /// A walker setting out `start` metres along `route` at `pace` m/s,
        /// its trips starting `phase` seconds into the signals' clock;
        /// going `stepOff` seconds after the green man lights.
        init(route: Route, start: Double, pace: Double, phase: Double, stepOff: Double) {
            self.route = route
            self.start = start
            self.phase = phase
            self.stepOff = stepOff
            first = route.waits.firstIndex { $0.at >= start } ?? 0
            lap = 0
            self.pace = pace
            // The trip: the whole cycles its walk and waits take.
            let cycle = Double(Map3DSignalTiming.cycle)
            let took = end(pace: pace, phase: phase)
            let lap = cycle * max((took / cycle).rounded(.up), 1)
            // Slower, to fill the trip, while that makes it no longer.
            let slower = route.length / max(lap - (took - route.length / pace), 1)
            if slower >= pace * Map3DStreetStops.slowest, slower < pace, end(pace: slower, phase: phase) <= lap {
                self.pace = slower
            }
            self.lap = lap
        }

        /// The waits in the order the walker meets them, metres from where
        /// it sets out.
        var waits: [Wait] { (0..<route.waits.count).map(wait) }

        func wait(_ number: Int) -> Wait {
            let wait = route.waits[(first + number) % route.waits.count]
            return Wait(at: Lane.wrapped(wait.at - start, route.length), window: wait.window)
        }

        /// When a walker at `pace` gets back where it set out, from a trip
        /// starting `phase` seconds into the clock.
        func end(pace: Double, phase: Double) -> Double {
            var clock = 0.0, at = 0.0
            for number in 0..<route.waits.count {
                let wait = wait(number)
                let reach = clock + (wait.at - at) / pace
                clock = wait.window.isOpen(at: phase + reach) ? reach : wait.window.next(from: phase + reach, delay: stepOff) - phase
                at = wait.at
            }
            return clock + (route.length - at) / pace
        }

        /// Where on its way there and back a walker is at `time` seconds
        /// into its trip (which started `phase` seconds into the clock),
        /// and whether it is walking.
        func place(at time: Double, phase: Double) -> (at: Double, walking: Bool) {
            var clock = 0.0, at = 0.0
            for number in 0..<route.waits.count {
                let wait = wait(number)
                let reach = clock + (wait.at - at) / pace
                if time < reach { return (Lane.wrapped(start + at + pace * (time - clock), route.length), true) }
                if !wait.window.isOpen(at: phase + reach) {
                    let go = wait.window.next(from: phase + reach, delay: stepOff) - phase
                    if time < go { return (Lane.wrapped(start + wait.at, route.length), false) }
                    clock = go
                } else {
                    clock = reach
                }
                at = wait.at
            }
            let left = clock + (route.length - at) / pace
            if time < left { return (Lane.wrapped(start + at + pace * (time - clock), route.length), true) }
            return (start, false)
        }
    }
}

// MARK: - Finding them with the scene

extension Map3DStreetLife.Path {
    /// Decision 596: the point of the path nearest `point` on the level:
    /// how far along it is, how far off, and the path's way there.
    func nearest(to point: Map3DBaseMap.Point) -> (along: Float, off: Float, way: Map3DPoint) {
        var best: (along: Float, off: Float, way: Map3DPoint) = (0, .infinity, Map3DPoint(1, 0, 0))
        let p = (x: Float(point.x), z: Float(point.z))
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let dx = b.x - a.x, dz = b.z - a.z, span = dx * dx + dz * dz
            guard span > 1e-6 else { continue }
            let t = min(max(((p.x - a.x) * dx + (p.z - a.z) * dz) / span, 0), 1)
            let x = a.x + dx * t - p.x, z = a.z + dz * t - p.z, off = (x * x + z * z).squareRoot()
            if off < best.off {
                let length = span.squareRoot()
                best = (distances[index - 1] + length * t, off, Map3DPoint(dx / length, 0, dz / length))
            }
        }
        return best
    }

    /// Decision 596: where the path runs across `crossing`'s road (within
    /// its half width either side of its middle line, near the zebra):
    /// from and to how far along, or `nil`.
    func span(across crossing: Map3DRoadMarkings.Crossing, near: Float) -> ClosedRange<Float>? {
        let out = (x: Float(crossing.out.x), z: Float(crossing.out.z)), right = (x: -out.z, z: out.x)
        let centre = (x: Float(crossing.centre.x), z: Float(crossing.centre.z)), half = Float(crossing.half)
        var low = Float.infinity, high = -Float.infinity
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            func side(_ p: Map3DPoint) -> Float { (p.x - centre.x) * right.x + (p.z - centre.z) * right.z }
            func ahead(_ p: Map3DPoint) -> Float { (p.x - centre.x) * out.x + (p.z - centre.z) * out.z }
            let sa = side(a), sb = side(b)
            // The share of the segment inside −half…half across the road.
            var t0: Float = 0, t1: Float = 1
            if abs(sb - sa) < 1e-6 {
                guard abs(sa) < half else { continue }
            } else {
                let ta = (-half - sa) / (sb - sa), tb = (half - sa) / (sb - sa)
                t0 = max(t0, min(ta, tb))
                t1 = min(t1, max(ta, tb))
            }
            guard t1 > t0 else { continue }
            let middle = a + (b - a) * ((t0 + t1) / 2)
            guard abs(ahead(middle)) < near else { continue }
            let span = distances[index] - distances[index - 1]
            low = min(low, distances[index - 1] + span * t0)
            high = max(high, distances[index - 1] + span * t1)
        }
        return high - low >= 1 ? low...high : nil
    }
}

extension Map3DScene.Builder {
    /// Decision 596: the stop lines of `stops` on `path`'s road: those on
    /// its middle line (within a metre) facing along it or against it.
    static func laneStops(_ path: Map3DStreetLife.Path, stops: [Map3DRoadMarkings.Stop]) -> [Map3DStreetLife.Stop] {
        var found: [Map3DStreetLife.Stop] = []
        for stop in stops where path.boxDistance(to: Map3DPoint(Float(stop.point.x), 0, Float(stop.point.z))) < 1 {
            let near = path.nearest(to: stop.point)
            let facing = near.way.x * Float(stop.along.x) + near.way.z * Float(stop.along.z)
            guard near.off < 1, abs(facing) > 0.9 else { continue }
            found.append(Map3DStreetLife.Stop(at: near.along, direction: facing > 0 ? 1 : -1, road: stop.road, group: stop.group, kind: stop.kind))
        }
        return found.sorted { ($0.direction, $0.at) < ($1.direction, $1.at) }
    }

    /// Decision 596: where a pavement's `path` crosses the roads of
    /// `crossings` on their zebras.
    static func pavementCrossings(_ path: Map3DStreetLife.Path, crossings: [Map3DRoadMarkings.Crossing]) -> [Map3DStreetLife.Crossing] {
        // A pavement passes a zebra's middle by at most the crossing's
        // depth and its own width.
        let near = Float(Map3DRoadMarkings.crosswalkDepth / 2 + 6)
        var found: [Map3DStreetLife.Crossing] = []
        for crossing in crossings where path.boxDistance(to: Map3DPoint(Float(crossing.centre.x), 0, Float(crossing.centre.z))) < Float(crossing.half) + near {
            guard let span = path.span(across: crossing, near: near) else { continue }
            found.append(Map3DStreetLife.Crossing(from: span.lowerBound, to: span.upperBound, road: crossing.road, group: crossing.group))
        }
        return found.sorted { $0.from < $1.from }
    }
}
