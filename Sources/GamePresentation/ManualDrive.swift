import GameCore

/// Decision 686: one run the player drives by hand on the 3D map, from
/// where they took the train over to its next stop.
///
/// It is a demonstration run kept by the presentation: the world's train
/// goes on running to its timetable and stays the only authority for where
/// the train is; nothing here is written to the world or saved. While it
/// lasts the 3D map draws the followed train where the player has driven
/// it (``ManualDriveTrack``), and at the stop the run is marked against the
/// stopping point and the timetable's arrival.
///
/// The train runs by the same figures as its running curve
/// (``TrainPerformance``): full power is its acceleration, the fifth brake
/// step its braking, so the timetable can be kept. The owner's references
/// have no driving model (decision 686's table); the steps, the marks and
/// the tolerances are this project's.
///
/// Decision 1234: it pulls, rolls and brakes as a train does: its full
/// acceleration up to a knee speed and its full power beyond it, a
/// resistance that grows with the square of the speed, the way's grades,
/// a brake that comes on a moment after the handle, wheels that spin or
/// slide on a wet rail, and a speed curve it is kept under before a
/// limit, a signal at danger and the end of its platform
/// (``ManualDrive/ATSP``). The figures are this project's, from the
/// textbook forms; the owner's references have none.
///
/// Decision 1401: each kind of train has its own curve
/// (``ManualDrive/TractionCurve``): full acceleration to a knee speed,
/// full power to a fade speed, then less; the power steps its shares of
/// the start held under that curve; a high-speed train's brake stronger
/// at low speed; and an emergency brake of the kind's own.
///
/// Metres, seconds, metres a second; `Double`, as the rest of the 3D map's
/// drawing (not GameCore's fixed point: it is never authoritative).
public struct ManualDrive: Equatable, Sendable {
    /// Where the one handle stands: power 1 to 5, neutral, brake 1 to 7,
    /// emergency.
    public struct Notch: Hashable, Comparable, Sendable {
        /// 5 (full power) down to 1, 0 neutral, −1 to −7 brake, −8
        /// emergency.
        public let step: Int

        public static let powerSteps = 5
        public static let brakeSteps = 7
        public static let neutral = Notch(step: 0)
        public static let fullPower = Notch(step: powerSteps)
        public static let fullBrake = Notch(step: -brakeSteps)
        public static let emergency = Notch(step: -brakeSteps - 1)
        /// Every position, emergency first.
        public static let all: [Notch] = (emergency.step...fullPower.step).map(Notch.init)

        public init(step: Int) {
            self.step = min(max(step, -Self.brakeSteps - 1), Self.powerSteps)
        }

        public static func < (a: Notch, b: Notch) -> Bool { a.step < b.step }

        public var isEmergency: Bool { self == .emergency }
        /// One step towards full power.
        public var raised: Notch { Notch(step: step + 1) }
        /// One step towards the emergency brake.
        public var lowered: Notch { Notch(step: step - 1) }

        /// "P3", "N", "B4", "EB": what a cab's handle is marked with, the
        /// same in both languages.
        public var mark: String {
            if isEmergency { return "EB" }
            if step > 0 { return "P\(step)" }
            return step < 0 ? "B\(-step)" : "N"
        }

        /// What VoiceOver reads for it.
        public func label(in language: DisplayLanguage) -> String {
            if isEmergency { return language.text("Emergency brake", "緊急煞車") }
            if step > 0 { return language.text("Power \(step)", "加速 \(step) 段") }
            if step < 0 { return language.text("Brake \(-step)", "煞車 \(-step) 段") }
            return language.text("Neutral", "空檔")
        }
    }

    /// How the train answers the handle.
    public struct Train: Equatable, Sendable {
        /// Full power from a stand, m/s².
        public let acceleration: Double
        /// The braking its timetable runs by, m/s²: brake step
        /// ``ManualDrive/timetableBrakeStep``.
        public let braking: Double
        /// m/s.
        public let topSpeed: Double
        /// How it slows rolling in neutral, m/s².
        public let rolling: Double
        /// Decision 1401: how its pull falls with the speed and how its
        /// brake goes (``ManualDrive/TractionCurve``).
        public let traction: TractionCurve

        public init(acceleration: Double, braking: Double, topSpeed: Double, rolling: Double,
                    traction: TractionCurve = TractionCurve(.intercity)) {
            self.acceleration = acceleration
            self.braking = braking
            self.topSpeed = topSpeed
            self.rolling = rolling
            self.traction = traction
        }

        /// From the figures the train's running curve is made with:
        /// thousandths of a km/h a second, and km/h. It rolls as its coast
        /// says, or by ``ManualDrive/rollingKMHPerSecond``. Decision 1401:
        /// it pulls and brakes as its kind does
        /// (``ManualDrive/TractionCurve/Template/init(type:performance:)``):
        /// `type` its cars' type, `nil` for the standard car.
        public init(_ performance: TrainPerformance, type: TrainType? = nil) {
            self.init(
                acceleration: Double(performance.acceleration) / 3_600,
                braking: Double(performance.braking) / 3_600,
                topSpeed: Double(performance.topSpeed) / 3.6,
                rolling: performance.coast.map { Double($0.deceleration) / 3_600 } ?? ManualDrive.rollingKMHPerSecond / 3.6,
                traction: TractionCurve(TractionCurve.Template(type: type, performance: performance))
            )
        }
    }

    /// A speed limit on the way, from where the run was taken over.
    public struct Limit: Equatable, Sendable {
        public let start: Double
        public let end: Double
        /// m/s.
        public let speed: Double

        public init(start: Double, end: Double, speed: Double) {
            self.start = start
            self.end = end
            self.speed = speed
        }
    }

    /// Decision 1234: what the weather leaves of the rail's grip.
    public enum Rail: Hashable, Sendable {
        case dry
        /// A day of rain.
        case wet
        /// A thunderstorm, or a typhoon over the map.
        case storm
        /// Rain on a map under snow.
        case snow

        /// How much of the train's full pull the rail takes before its
        /// wheels spin, as a share of it; `nil` for all of it.
        public var pullShare: Double? {
            switch self {
            case .dry: nil
            case .wet: 0.85
            case .storm: 0.7
            case .snow: 0.62
            }
        }

        /// How hard the brake may come on before the wheels slide, as a
        /// share of the timetable's braking (brake step 5 is 1, step 7
        /// 1.4, the emergency brake 1.68 to 1.89 by the train's kind,
        /// decision 1401); `nil` for any brake. A train whose brake is
        /// stronger at low speed (``TractionCurve/brakeFactor(at:)``)
        /// has its brake set to the grip there: the share grows with it.
        public var brakeShare: Double? {
            switch self {
            case .dry: nil
            case .wet: 1.25
            case .storm: 1.05
            case .snow: 0.85
            }
        }
    }

    /// The way to drive: how far the stopping point is, the limits before
    /// it, and when the timetable's train stands there.
    public struct Course: Equatable, Sendable {
        /// Metres from where the run was taken over to where the head
        /// stops.
        public let stop: Double
        public let limits: [Limit]
        /// Seconds from the take-over to the timetable's arrival.
        public let scheduled: Double
        /// Decision 1234: how the way climbs under the train (rise over
        /// run, negative falling), one figure every
        /// ``ManualDrive/gradeStepMetres`` from the take-over; level
        /// where it has none.
        public let grades: [Double]
        /// Decision 1234: the rail's grip today.
        public let rail: Rail

        public init(stop: Double, limits: [Limit] = [], scheduled: Double, grades: [Double] = [], rail: Rail = .dry) {
            self.stop = stop
            self.limits = limits
            self.scheduled = scheduled
            self.grades = grades
            self.rail = rail
        }

        /// How the way climbs `distance` metres from the take-over:
        /// straight between the two figures round it, and the first or
        /// the last beyond them.
        public func grade(at distance: Double) -> Double {
            guard let first = grades.first, let last = grades.last, distance.isFinite else { return 0 }
            let place = distance / ManualDrive.gradeStepMetres
            guard place > 0 else { return first }
            guard place < Double(grades.count - 1) else { return last }
            let index = Int(place), share = place - Double(index)
            return grades[index] + (grades[index + 1] - grades[index]) * share
        }

        /// The way's steepest fall between `start` and `end` metres from
        /// the take-over, as a grade (negative), or 0 where it does not
        /// fall there.
        func steepestFall(from start: Double, to end: Double) -> Double {
            guard !grades.isEmpty, start.isFinite, end.isFinite, end >= start else { return 0 }
            let last = Double(grades.count - 1)
            let first = Int(min(max(start / ManualDrive.gradeStepMetres, 0), last).rounded(.down))
            let final = Int(min(max(end / ManualDrive.gradeStepMetres, 0), last).rounded(.up))
            return min(0, grades[first...final].min() ?? 0)
        }
    }

    /// How a run ended.
    public enum Outcome: Hashable, Sendable {
        /// Stood near the stopping point.
        case stopped
        /// Ran more than ``overrunMetres`` past it.
        case passed
        /// Not there ``lateSeconds`` after the timetable's arrival.
        case timedOut
    }

    /// The marks of a run that ended.
    public struct Result: Hashable, Sendable {
        /// Decision 693: the world's grades, as it marks a run settled.
        public typealias Grade = DrivenRun.Grade

        public let outcome: Outcome
        /// Metres past the stopping point (negative: short of it).
        public let offset: Double
        /// Seconds after the timetable's arrival (negative: early).
        public let lateness: Double
        public let overspeedSeconds: Double
        public let usedEmergency: Bool
        /// Decision 710: whether the stopping assist took the brake.
        public let assisted: Bool
        /// Decision 1234: whether ATS-P took it (``ManualDrive/ATSP``).
        public let protected: Bool
        /// Out of ``ManualDrive/positionMarks``, ``ManualDrive/timeMarks``
        /// and ``ManualDrive/handlingMarks``; all 0 unless it stopped.
        public let position: Int
        public let time: Int
        public let handling: Int

        public var total: Int { position + time + handling }

        public var grade: Grade {
            DrivenRun.Marks(position: position, time: time, handling: handling).grade
        }

        /// Decision 693: the run as the world settles it, for `train`: its
        /// figures in whole world units and milliseconds, which the marks
        /// here are worked out from too, so the world gives it the same.
        public func run(of train: TrainID) -> DrivenRun {
            Self.run(of: train, outcome: outcome, offset: offset, lateness: lateness, overspeedSeconds: overspeedSeconds, usedEmergency: usedEmergency,
                     assisted: assisted)
        }

        private static func run(
            of train: TrainID, outcome: Outcome, offset: Double, lateness: Double, overspeedSeconds: Double, usedEmergency: Bool,
            assisted: Bool = false
        ) -> DrivenRun {
            func whole(_ value: Double) -> Int64 {
                Int64(min(max(value.rounded(), -Double(DrivenRun.longest)), Double(DrivenRun.longest)))
            }
            let kind: DrivenRun.Outcome = switch outcome {
            case .stopped: .stopped
            case .passed: .passed
            case .timedOut: .timedOut
            }
            return DrivenRun(
                train: train, outcome: kind, offset: whole(offset * Double(WorldCoordinate.unitsPerMetre)), lateness: whole(lateness * 1_000),
                overspeed: max(0, whole(overspeedSeconds * 1_000)), usedEmergency: usedEmergency, assisted: assisted
            )
        }

        /// A run that ended so, marked by the world's rules
        /// (``DrivenRun/marks``).
        init(outcome: Outcome, offset: Double, lateness: Double, overspeedSeconds: Double, usedEmergency: Bool, assisted: Bool = false,
             protected: Bool = false) {
            let marks = Self.run(
                of: TrainID(rawValue: 1), outcome: outcome, offset: offset, lateness: lateness, overspeedSeconds: overspeedSeconds,
                usedEmergency: usedEmergency
            ).marks
            self.outcome = outcome
            self.offset = offset
            self.lateness = lateness
            self.overspeedSeconds = overspeedSeconds
            self.usedEmergency = usedEmergency
            self.assisted = assisted
            self.protected = protected
            position = marks.position
            time = marks.time
            handling = marks.handling
        }
    }

    // MARK: The rules' figures

    /// Brake step 5 is the braking the timetable runs by; 6 and 7 brake
    /// harder, in the same steps. Decision 1401: the emergency brake is
    /// the train's own (``Train/emergencyShare``).
    public static let timetableBrakeStep = 5
    /// A train with no coast of its own loses 0.1 km/h a second rolling.
    public static let rollingKMHPerSecond = 0.1
    /// How fast the pull or the braking follows the handle, m/s³; the
    /// emergency brake ``emergencyJerk``.
    public static let jerk = 1.0
    public static let emergencyJerk = 3.0
    /// Every step of the run is this long, seconds, and none is shorter:
    /// what a frame leaves of one is kept for the next (decision 2383,
    /// ``pendingSeconds``), so the run does not depend on the frame rate.
    public static let stepSeconds = 0.02
    /// Frames that add up to a whole step but for this much rounding
    /// make one, seconds.
    static let stepSlack = 1e-9
    /// Over a limit by more than this counts, m/s (3 km/h).
    public static let overspeedTolerance = 3 / 3.6
    /// A stand this near short of the stopping point ends the run, metres;
    /// shorter of it, the player may pull forward again.
    public static let stopWindowMetres = 50.0
    /// Past the stopping point by more than this, the stop was missed.
    public static let overrunMetres = 50.0
    /// The run is given up this long after the timetable's arrival.
    public static let lateSeconds = 180.0

    public static let positionMarks = 50
    public static let timeMarks = 30
    public static let handlingMarks = 20
    /// Full marks within half a metre; none 25 m short or 12.5 m past (a
    /// train past its platform's end is worse than one short of it).
    public static let exactMetres = 0.5
    public static let shortMetres = 25.0
    public static let pastMetres = 12.5
    /// Full marks within 5 seconds of the timetable; none a minute off.
    public static let exactSeconds = 5.0
    public static let offSeconds = 60.0
    /// Each second over a limit, and the emergency brake.
    public static let overspeedMarksPerSecond = 2.0
    public static let emergencyMarks = 10

    /// Decision 704: "stop ahead" shows from this many times the
    /// timetable's braking distance, and always within these metres.
    public static let stopAheadShare = 1.5
    public static let stopAheadMetres = 200.0

    // MARK: Decision 1234: how it pulls, rolls and brakes

    // Decision 1401: where its full acceleration ends and how its pull
    // falls beyond is its kind's (``TractionCurve``), no longer worked
    // out from its acceleration alone.

    /// Its rolling figure (``Train/rolling``) is what it loses at its top
    /// speed; this share of it, and no more than ``basicRollingMost``
    /// m/s², is lost at any speed, the rest with the square of the speed.
    public static let basicRollingShare = 0.4
    public static let basicRollingMost = 0.012
    /// m/s².
    public static let gravity = 9.81
    /// A grade takes or gives no more than this share of what the train
    /// pulls with (climbing) or brakes with (falling): its timetable's
    /// figures are those it keeps on its own line.
    public static let gradeShare = 0.3
    /// How far apart a course's grades are told (``Course/grades``).
    public static let gradeStepMetres = 25.0
    /// The brake follows the handle as a first-order lag of this many
    /// seconds, no faster than ``jerk``: the full service brake
    /// ``fullServiceJerk``, the emergency brake ``emergencyJerk``.
    public static let brakeLagSeconds = 0.22
    public static let fullServiceJerk = 2.0
    /// Within this of what the handle asks, the brake is there, m/s².
    public static let brakeSettled = 1e-4

    /// Decision 1234: wheels that have lost their grip, and how the train
    /// gets it back: it lets go to ``dumpShare`` of what the rail takes
    /// for ``dumpSeconds``, comes back to ``holdShare`` of it over
    /// ``recoverSeconds`` and holds that for ``holdSeconds``; then, if
    /// the handle still asks for more than the rail takes, they go again.
    public struct Slip: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// Spinning under power.
            case spin
            /// Sliding under the brake.
            case slide
        }

        public static let dumpSeconds = 0.5
        public static let recoverSeconds = 0.7
        public static let holdSeconds = 1.3
        public static let dumpShare = 0.5
        public static let holdShare = 0.9

        public let kind: Kind
        /// Seconds since they went.
        public internal(set) var seconds = 0.0

        /// The share of what the rail takes that reaches it now.
        var share: Double {
            if seconds < Self.dumpSeconds { return Self.dumpShare }
            let back = min((seconds - Self.dumpSeconds) / Self.recoverSeconds, 1)
            return Self.dumpShare + (Self.holdShare - Self.dumpShare) * back
        }

        var isOver: Bool { seconds >= Self.dumpSeconds + Self.recoverSeconds + Self.holdSeconds }
    }

    // MARK: The run

    public let train: Train
    public let course: Course
    public private(set) var notch: Notch = .neutral
    /// Metres from where the run was taken over.
    public private(set) var distance = 0.0
    /// m/s.
    public private(set) var speed: Double
    /// What the handle has brought on by now, m/s²: the share of its full
    /// acceleration its pull has come to, or (negative) its braking;
    /// before the way's resistance and grade, and what the rail takes.
    public private(set) var applied = 0.0
    /// Decision 1234: how it gains speed now, m/s² (negative slowing):
    /// the pull or the brake the rail takes, less the resistance and the
    /// grade.
    public private(set) var net = 0.0
    /// Seconds since the take-over.
    public private(set) var elapsed = 0.0
    /// Decision 2383: the time told and not yet a whole step.
    private var untold = 0.0
    public private(set) var overspeedSeconds = 0.0
    public private(set) var usedEmergency = false
    public private(set) var result: Result?
    /// Decision 710: whether the stopping assist is on for the run
    /// (``StopAssist``), whether it holds the brake now, and whether it
    /// has at any time.
    public private(set) var assists = false
    public private(set) var isAssisting = false
    public private(set) var assisted = false
    /// Decision 1234: the wheels spinning or sliding now, and how many
    /// times they have gone.
    public private(set) var slip: Slip?
    public private(set) var slips = 0
    /// Decision 1234: whether ATS-P is on for the run (``ATSP``), what it
    /// says now (`nil` while it has nothing to say), whether it holds the
    /// brake, and whether it has at any time.
    public private(set) var protects = false
    public private(set) var protection: Protection?
    public private(set) var isProtecting = false
    public private(set) var protected = false
    /// Decision 1234: metres from the take-over to where the track kept
    /// clear for the train ends (a signal at danger, the train ahead);
    /// `nil` while it is clear to the stop.
    public private(set) var signal: Double?
    /// Decision 1234: seconds the timetable's arrival is put back by,
    /// for the time a signal held the train.
    public private(set) var allowance = 0.0

    public init(train: Train, course: Course, speed: Double = 0, assists: Bool = false, protects: Bool = false) {
        self.init(train: train, course: course, speed: speed, distance: 0)
        self.assists = assists
        self.protects = protects
    }

    /// A run already `distance` metres on its way: for the screenshot
    /// review's looks at a run near its stop.
    init(train: Train, course: Course, speed: Double, distance: Double) {
        self.train = train
        self.course = course
        self.speed = min(max(speed, 0), train.topSpeed)
        self.distance = distance
    }

    public var isOver: Bool { result != nil }
    public var speedKMH: Double { speed * 3.6 }
    /// Decision 2383: the time told and not yet driven, under a step: a
    /// screen draws the train that much further on, or it would go by
    /// fits and starts between two steps (as decision 1915's trips).
    public var pendingSeconds: Double { isOver ? 0 : max(0, untold) }
    /// Metres still to the stopping point (negative past it).
    public var remaining: Double { course.stop - distance }
    /// Decision 1234: seconds past the timetable's arrival (negative
    /// before it), the time a signal held the train left out.
    public var lateness: Double { elapsed - course.scheduled - allowance }

    /// Moves the handle; nothing once the run is over.
    public mutating func set(_ notch: Notch) {
        guard !isOver else { return }
        self.notch = notch
    }

    /// Decision 710: turns the stopping assist (``StopAssist``) on or off
    /// for the rest of the run; what it has done already stays told.
    public mutating func setAssist(_ on: Bool) {
        guard !isOver else { return }
        assists = on
    }

    /// Decision 1234: turns ATS-P (``ATSP``) on or off for the rest of the
    /// run; what it has done already stays told.
    public mutating func setProtection(_ on: Bool) {
        guard !isOver else { return }
        protects = on
        if !on {
            protection = nil
            isProtecting = false
        }
    }

    /// Decision 1234: tells the run where the track kept clear for it
    /// ends, in metres from the take-over; `nil` once it is clear to the
    /// stop.
    public mutating func setSignal(_ metres: Double?) {
        guard !isOver else { return }
        signal = metres.flatMap { $0.isFinite ? $0 : nil }
    }

    /// The limit over the head at `distance`, m/s: the lowest that covers
    /// it, or the train's top speed.
    public func limit(at distance: Double) -> Double {
        course.limits.reduce(train.topSpeed) { $1.start <= distance && distance < $1.end ? min($0, $1.speed) : $0 }
    }

    /// The limit kept to now, when it is one of the way's (not just the
    /// train's top speed), m/s.
    public var limitHere: Double? {
        let limit = limit(at: distance)
        return limit < train.topSpeed ? limit : nil
    }

    public var isOverspeed: Bool { speed > limit(at: distance) + Self.overspeedTolerance }

    /// Decision 704: whether the brake is due: the run is on, the train
    /// moves, and the stopping point is no farther than the timetable's
    /// braking from this speed with ``stopAheadShare`` to spare, or than
    /// ``stopAheadMetres``. Decision 2383: that braking as the run has it
    /// (``steadyBraking(_:)``): no more than the rail takes, and less what
    /// the steepest fall before the point takes from it, as ATS-P's curve.
    public var isStopAhead: Bool {
        guard !isOver, speed > 0, remaining > 0 else { return false }
        let braking = steadyBraking(1) + slope(of: course.steepestFall(from: distance, to: course.stop))
        let room = braking > 0 ? speed * speed / (2 * braking) : 0
        return remaining <= max(room * Self.stopAheadShare, Self.stopAheadMetres)
    }

    /// Decision 1234: what the grade under the train takes from its
    /// speed now, m/s² (negative on a fall, where it gives): gravity
    /// along the way, held to ``gradeShare`` of its acceleration climbing
    /// and of its braking falling.
    public var slope: Double { slope(of: course.grade(at: distance)) }

    /// What a way that climbs by `grade` takes from the train's speed,
    /// m/s² (``slope``).
    func slope(of grade: Double) -> Double {
        min(max(Self.gravity * grade, -train.braking * Self.gradeShare), train.acceleration * Self.gradeShare)
    }

    /// What the handle asks for at `speed`, m/s²: a share of its full
    /// acceleration from a stand (which its pull at this speed may not
    /// reach, ``Train/pull(share:at:)``), or its braking at this speed
    /// (decision 1401, ``Train/braking(step:at:)``); nothing in neutral,
    /// where it rolls.
    func asked(at speed: Double) -> Double {
        if notch.isEmergency { return -train.emergencyBraking(at: speed) }
        if notch.step > 0 {
            let full = train.acceleration * Double(notch.step) / Double(Notch.powerSteps)
            guard speed >= train.topSpeed else { return full }
            // At its top speed the pull only holds it there.
            let start = train.acceleration + train.resistance(at: speed)
            guard start > 0 else { return 0 }
            return min(full, max(0, train.acceleration * (train.resistance(at: speed) + slope) / start))
        }
        if notch.step < 0 { return -train.braking(step: -notch.step, at: speed) }
        return 0
    }

    /// What drives the train now, for its sound (``RunningSound``).
    var drive: GameWorld.TrainDrive? {
        guard speed > 0 else { return nil }
        if isProtecting { return .braking }
        if notch.step > 0 { return applied > 0 && speed < train.topSpeed ? .powering : .holding }
        return notch.step < 0 || isAssisting ? .braking : .coasting
    }

    /// Runs on for `seconds` (no more than 5 at once), in whole steps:
    /// what is left of one is kept for the next time. `eachStep` is told
    /// of the run after every one.
    public mutating func advance(seconds: Double, eachStep: (ManualDrive) -> Void = { _ in }) {
        guard !isOver, seconds > 0 else { return }
        untold += min(seconds, 5)
        while !isOver, untold >= Self.stepSeconds - Self.stepSlack {
            untold -= Self.stepSeconds
            step(Self.stepSeconds)
            eachStep(self)
        }
        if isOver { untold = 0 }
    }

    private mutating func step(_ dt: Double) {
        protect()
        let assist = assistAsked()
        isAssisting = assist != nil
        if isAssisting { assisted = true }
        var asked = assist ?? asked(at: speed)
        // ATS-P's brake, unless the handle's is harder.
        if isProtecting { asked = min(asked, -protectionBraking) }
        follow(asked, dt)
        // Brakes hold a train at a stand: it never runs back.
        var gain = gripped(dt) - train.resistance(at: speed) - slope
        if speed == 0, gain < 0 { gain = 0 }
        let next = min(max(speed + gain * dt, 0), train.topSpeed)
        net = (next - speed) / dt
        distance += (speed + next) / 2 * dt
        speed = next
        elapsed += dt
        if isOverspeed { overspeedSeconds += dt }
        if notch.isEmergency, speed > 0 { usedEmergency = true }
        allowance += dt * signalCost
        // Decision 1234: with ATS-P on, a stand past the stopping point is
        // the stop, whatever the handle: there is nowhere to pull forward to.
        let past = protects && distance > course.stop
        if distance > course.stop + Self.overrunMetres {
            finish(.passed)
        } else if speed == 0, notch.step < 0 || isAssisting || past, !isShortOfSignal, distance > 0,
                  distance >= course.stop - Self.stopWindowMetres {
            finish(.stopped)
        } else if lateness > Self.lateSeconds {
            finish(.timedOut)
        }
    }

    /// Decision 1234: the handle's effort comes on. The pull by its jerk,
    /// as before, and off before any brake; the brake after the handle as
    /// a first-order lag (``brakeLagSeconds``), no faster than its jerk.
    private mutating func follow(_ asked: Double, _ dt: Double) {
        if applied > 0 || asked > 0 {
            // The emergency brake and ATS-P cut the power at once.
            let reach = (notch.isEmergency || isProtecting ? Self.emergencyJerk : Self.jerk) * dt
            let target = applied > 0 && asked < 0 ? 0 : asked
            applied += min(max(target - applied, -reach), reach)
            return
        }
        let jerk = notch.isEmergency ? Self.emergencyJerk : notch == .fullBrake || isProtecting ? Self.fullServiceJerk : Self.jerk
        let move = (asked - applied) * dt / (Self.brakeLagSeconds + dt)
        applied += min(max(move, -jerk * dt), jerk * dt)
        if abs(asked - applied) <= Self.brakeSettled { applied = asked }
    }

    /// Decision 1234: what of the handle's effort the rail takes now,
    /// m/s² (the pull at this speed, or, negative, the brake): all of it
    /// on a dry rail; on a wet one no more than its grip, and less while
    /// the wheels spin or slide (``Slip``).
    private mutating func gripped(_ dt: Double) -> Double {
        let pulls = applied > 0
        let effort = pulls ? (train.acceleration > 0 ? train.pull(share: applied / train.acceleration, at: speed) : 0) : -applied
        let sign = pulls ? 1.0 : -1.0
        guard effort > 0, let grip = grip(pulling: pulls) else {
            slip = nil
            return sign * effort
        }
        if var slipping = slip, slipping.kind == (pulls ? .spin : .slide) {
            slipping.seconds += dt
            let gripsAgain = slipping.seconds >= Slip.dumpSeconds && effort <= grip * Slip.holdShare
            if !slipping.isOver, !gripsAgain {
                slip = slipping
                return sign * min(effort, grip * slipping.share)
            }
        }
        slip = nil
        guard effort > grip, pulls || speed > 0 else { return sign * effort }
        slip = Slip(kind: pulls ? .spin : .slide)
        slips += 1
        return sign * min(effort, grip * Slip.dumpShare)
    }

    /// Decision 1234: the most pull (or brake) the rail takes at this
    /// speed, m/s²; `nil` on a dry rail, which takes any. Decision 1401:
    /// a brake stronger at low speed is set to the grip there, so the
    /// brake's grip grows with it (``TractionCurve/brakeFactor(at:)``).
    func grip(pulling: Bool) -> Double? {
        pulling ? course.rail.pullShare.map { $0 * (train.acceleration + train.resistance(at: speed)) }
            : course.rail.brakeShare.map { $0 * train.braking * train.traction.brakeFactor(at: speed) }
    }

    private mutating func finish(_ outcome: Outcome) {
        result = Result(outcome: outcome, offset: distance - course.stop, lateness: lateness,
                        overspeedSeconds: overspeedSeconds, usedEmergency: usedEmergency, assisted: assisted, protected: protected)
    }
}

// MARK: - Decision 1234: the train's own figures

extension ManualDrive.Train {
    /// Decision 1401: where its full acceleration ends and its full power
    /// begins, m/s: its kind's first knee (``TractionCurve/powerShare``)
    /// of its top speed.
    public var kneeSpeed: Double { topSpeed * traction.powerShare }

    /// Decision 1401: where its full power ends and its pull falls with
    /// the square of the speed, m/s (``TractionCurve/fadeShare``).
    public var fadeSpeed: Double { topSpeed * traction.fadeShare }

    /// What it loses rolling at any speed, m/s².
    public var basicRolling: Double {
        min(max(rolling, 0) * ManualDrive.basicRollingShare, ManualDrive.basicRollingMost)
    }

    /// What it loses to the air, m/s² for each (m/s)²: with
    /// ``basicRolling``, its rolling figure at its top speed.
    public var drag: Double {
        topSpeed > 0 ? max(0, rolling - basicRolling) / (topSpeed * topSpeed) : 0
    }

    /// What the way takes from its speed at `speed`, m/s²: its rolling,
    /// and the air's part, which grows with the square of the speed.
    public func resistance(at speed: Double) -> Double {
        basicRolling + drag * speed * speed
    }

    /// What full power pulls with at `speed`, m/s², before the
    /// resistance: what gains speed on the level at its kind's curve
    /// (``acceleration(at:)``), and the resistance with it.
    public func pull(at speed: Double) -> Double {
        acceleration(at: speed) + resistance(at: speed)
    }

    /// Decision 1401: how fast full power gains speed on the level at
    /// `speed`, m/s²: its acceleration to its knee speed, then its power
    /// (falling as `1/v`) to its fade speed, then falling as `1/v²`
    /// (``TractionCurve/fullShare(at:topSpeed:)``).
    public func acceleration(at speed: Double) -> Double {
        acceleration * traction.fullShare(at: speed, topSpeed: topSpeed)
    }

    /// Decision 1401: what power step `share` (of five fifths) pulls with
    /// at `speed`, m/s², before the resistance: that share of what full
    /// power pulls with from a stand, the resistance's part with it, and
    /// never more than full power pulls at this speed. To the knee speed
    /// each step is its share of the start, as before; beyond it the
    /// higher steps are held under the curve, so none surges near the top
    /// speed. On a way with no resistance a step gains exactly
    /// ``TractionCurve/stepShare(_:at:topSpeed:)`` of the acceleration.
    public func pull(share: Double, at speed: Double) -> Double {
        let share = min(max(share, 0), 1)
        return min(share * (acceleration + resistance(at: speed)), pull(at: speed))
    }

    /// Decision 1401: the full service brake (brake step 7) at `speed`,
    /// m/s²: seven fifths of the timetable's braking, stronger at low
    /// speed for a train whose kind's brake is
    /// (``TractionCurve/brakeFactor(at:)``), never weaker.
    public func serviceBraking(at speed: Double) -> Double {
        braking * Double(ManualDrive.Notch.brakeSteps) / Double(ManualDrive.timetableBrakeStep) * traction.brakeFactor(at: speed)
    }

    /// Decision 1401: brake step `step` (1 to 7) at `speed`, m/s²: its
    /// sevenths of the full service brake, so step 5 is the timetable's
    /// braking where the brake does not grow at low speed.
    public func braking(step: Int, at speed: Double) -> Double {
        let step = min(max(step, 0), ManualDrive.Notch.brakeSteps)
        return serviceBraking(at: speed) * Double(step) / Double(ManualDrive.Notch.brakeSteps)
    }

    /// Decision 1401: the emergency brake at `speed`, m/s²: the full
    /// service brake times its kind's ``TractionCurve/emergencyRatio``.
    public func emergencyBraking(at speed: Double) -> Double {
        serviceBraking(at: speed) * traction.emergencyRatio
    }

    /// Decision 1401: the emergency brake against the timetable's
    /// braking, where the brake does not grow at low speed (1.68 to
    /// 1.89; 1.6 for every train before).
    public var emergencyShare: Double {
        Double(ManualDrive.Notch.brakeSteps) / Double(ManualDrive.timetableBrakeStep) * traction.emergencyRatio
    }
}

// MARK: - Decision 1401: the traction and brake curves

extension ManualDrive {
    /// Decision 1401: how a kind of train pulls and brakes, without
    /// units: shares of its top speed and of its own figures, so one
    /// curve serves every train of the kind.
    ///
    /// Full power gains its acceleration `a₀` up to the knee speed
    /// `v₁ = powerShare · v_max`, then its power (`a₀ · v₁ / v`) up to the
    /// fade speed `v₂ = fadeShare · v_max`, then less, falling with the
    /// square of the speed (`a₀ · v₁ · v₂ / v²`), with no jump at either
    /// knee. Power step `k` of five gains `min(a₀ · k/5, a_full(v))`.
    /// The full service brake is seven fifths of the timetable's braking
    /// (``brakeFactor(at:)`` times it), brake step `k` of seven its
    /// sevenths, and the emergency brake ``emergencyRatio`` times it.
    public struct TractionCurve: Hashable, Sendable {
        /// The kinds of train, each with its own curve.
        public enum Template: Hashable, Sendable, CaseIterable {
            /// A high-speed train (the 700T, the Shinkansen).
            case highSpeed
            /// An intercity or express train, or a push-pull set (the
            /// Taiwan Railway's EMUs and its trains behind an electric
            /// locomotive).
            case intercity
            /// A Japanese rapid, limited express or commuter train.
            case japanese
            /// A metro, a people mover, a monorail.
            case metro
            /// A tram or a light rail car.
            case tram
            /// A diesel railcar or a train behind a diesel locomotive.
            case diesel
            /// A train behind a steam locomotive.
            case steam
        }

        public let template: Template
        /// The knee speed as a share of the top speed (`v₁ / v_max`).
        public let powerShare: Double
        /// The fade speed as a share of the top speed (`v₂ / v_max`).
        public let fadeShare: Double
        /// The emergency brake against the full service brake.
        public let emergencyRatio: Double
        /// The full service brake at and under ``lowBrakeKMH``, against
        /// what it is at and over ``highBrakeKMH``; 1 for a train whose
        /// brake does not change with the speed.
        public let lowSpeedBrake: Double

        /// A high-speed train's brake is set to what the rail grips at
        /// speed: its full strength (``lowSpeedBrake``) at and under
        /// 70 km/h, the timetable's at and over 300 km/h, and straight
        /// between them by the km/h.
        public static let lowBrakeKMH = 70.0
        public static let highBrakeKMH = 300.0

        public init(_ template: Template) {
            // The knee, the fade, the emergency brake, the brake at low speed.
            let figures: (power: Double, fade: Double, emergency: Double, lowSpeed: Double) = switch template {
            case .highSpeed: (0.47, 0.85, 1.33, 1.8)
            case .intercity: (0.30, 0.90, 1.20, 1)
            case .japanese: (0.30, 0.90, 1.21, 1)
            case .metro: (0.45, 1.00, 1.35, 1)
            case .tram: (0.50, 1.00, 1.25, 1)
            case .diesel: (0.30, 0.90, 1.20, 1)
            case .steam: (0.25, 0.85, 1.20, 1)
            }
            self.template = template
            powerShare = figures.power
            fadeShare = figures.fade
            emergencyRatio = figures.emergency
            lowSpeedBrake = figures.lowSpeed
        }

        /// What full power gains at `speed` on the level with no
        /// resistance, as a share of what it gains from a stand: 1 to the
        /// knee, then `v₁ / v`, then `v₁ · v₂ / v²`.
        public func fullShare(at speed: Double, topSpeed: Double) -> Double {
            let knee = topSpeed * powerShare, fade = topSpeed * fadeShare
            guard speed.isFinite, speed > knee, knee > 0 else { return 1 }
            guard speed > fade else { return knee / speed }
            return knee * fade / (speed * speed)
        }

        /// What power step `step` (1 to 5) gains at `speed` with no
        /// resistance, as a share of full power from a stand:
        /// `min(k/5, fullShare)`.
        public func stepShare(_ step: Int, at speed: Double, topSpeed: Double) -> Double {
            let step = min(max(step, 0), Notch.powerSteps)
            return min(Double(step) / Double(Notch.powerSteps), fullShare(at: speed, topSpeed: topSpeed))
        }

        /// The full service brake at `speed` (m/s) against the
        /// timetable's (``lowSpeedBrake``): never under 1.
        public func brakeFactor(at speed: Double) -> Double {
            guard lowSpeedBrake != 1, speed.isFinite else { return lowSpeedBrake }
            let kmh = speed * 3.6
            let share = min(max((kmh - Self.lowBrakeKMH) / (Self.highBrakeKMH - Self.lowBrakeKMH), 0), 1)
            return lowSpeedBrake + (1 - lowSpeedBrake) * share
        }
    }
}

extension ManualDrive.TractionCurve.Template {
    /// Decision 1401: the kind of a train of `type` (`nil`: the standard
    /// car) running by `performance`: a high-speed set, a metro, a
    /// people mover, a monorail or a suspended car by their family; a
    /// maglev as a high-speed train from 200 km/h, as a metro under it;
    /// the railway's types each by name (``railwayTypes``); and a type
    /// not named there, or the standard car, by its performance.
    public init(type: TrainType?, performance: TrainPerformance) {
        guard let type else {
            self.init(performance: performance)
            return
        }
        switch type.spec.family {
        case .highSpeed: self = .highSpeed
        case .metro: self = .metro
        case .special: self = performance.topSpeed >= Self.highSpeedKMH ? .highSpeed : .metro
        case .railway: self = Self.railwayTypes[type.rawValue] ?? Self(performance: performance)
        }
    }

    /// The kind of a train running by `performance`, whatever its cars:
    /// the presets' own, then by its figures (``highSpeedKMH`` and over a
    /// high-speed train; a hard start to a low top speed a metro; any
    /// other an intercity train).
    public init(performance: TrainPerformance) {
        if performance == TrainPerformance.highSpeed {
            self = .highSpeed
        } else if [TrainPerformance.metro, .metroC381].contains(performance) {
            self = .metro
        } else if [TrainPerformance.steam, .midsummerFormosa].contains(performance) {
            self = .steam
        } else if [TrainPerformance.dieselExpress, .dieselRailcar, .r100ChuKuang, .r200ChuKuang, .forestRailway].contains(performance) {
            self = .diesel
        } else if performance == TrainPerformance.keikyuNew1000 {
            self = .japanese
        } else if performance.topSpeed >= Self.highSpeedKMH {
            self = .highSpeed
        } else if performance.topSpeed <= Self.metroKMH, performance.acceleration >= Self.metroAcceleration {
            self = .metro
        } else {
            self = .intercity
        }
    }

    /// A train this fast (km/h) is a high-speed one.
    public static let highSpeedKMH: Int64 = 200
    /// A train no faster than this (km/h) that starts at least this hard
    /// (thousandths of a km/h a second, 0.83 m/s²) is a metro.
    public static let metroKMH: Int64 = 90
    public static let metroAcceleration: Int64 = 3_000

    /// The railway family's types, each by its code.
    public static let railwayTypes: [String: ManualDrive.TractionCurve.Template] = [
        "STEAM": .steam, "SUMMER": .steam,
        "R100CK": .diesel, "R200CK": .diesel, "BLUE": .diesel, "DR3100": .diesel, "DR1000": .diesel, "ALISHAN": .diesel,
        "EMU3000": .intercity, "EMU100": .intercity, "EMU800": .intercity, "TAROKO": .intercity, "PUYUMA": .intercity,
        "PUSHPULL": .intercity, "E200CK": .intercity, "E500CK": .intercity, "MINGRI": .intercity, "STAR": .intercity,
        "HAIFENG": .intercity, "SHANLAN": .intercity,
        "KEIKYU1000": .japanese, "JREAST20": .japanese,
    ]
}

extension ManualDrive {
    /// Decision 1234: the seconds a run of `train` over `course` is given
    /// on the timetable's arrival, for what the timetable's train does
    /// not have to: `speeds` is the timetable's speed in each second from
    /// the take-over, m/s. The timetable's train keeps its full
    /// acceleration to any speed and its braking on any rail and grade;
    /// this one gains each km/h more slowly beyond its knee speed, on a
    /// climb and on a wet rail, and loses it more slowly braking on a
    /// wet rail or a fall. What that costs by the time both run at the
    /// same speed again (the slower train has also run on meanwhile) is
    /// added up over every stretch the timetable gains or loses speed
    /// on; what a fall gives back to the pull is taken off, down to
    /// nothing. So the timetable can still be kept by a run driven well,
    /// in any weather.
    public static func allowance(train: Train, course: Course, speeds: [Double]) -> Double {
        let drive = ManualDrive(train: train, course: course)
        // What the rail takes without the wheels going: the highest
        // power step, and the hardest brake step, within its grip.
        let pullGrip = course.rail.pullShare.map { ($0 * Double(Notch.powerSteps)).rounded(.down) / Double(Notch.powerSteps) }
        let brakeGrip = course.rail.brakeShare.map {
            ($0 * Double(timetableBrakeStep)).rounded(.down) / Double(timetableBrakeStep) * train.braking
        }
        var allowance = 0.0, index = 0, metres = 0.0
        while index + 1 < speeds.count {
            // One stretch the timetable gains speed on, or loses it on.
            let gains = speeds[index + 1] > speeds[index]
            var end = index
            while end + 1 < speeds.count, speeds[end + 1] != speeds[end], (speeds[end + 1] > speeds[end]) == gains { end += 1 }
            guard end > index else {
                metres += speeds[index]
                index += 1
                continue
            }
            let fastest = max(speeds[index], speeds[end])
            for second in index..<end {
                let speed = (speeds[second] + speeds[second + 1]) / 2, change = abs(speeds[second + 1] - speeds[second])
                metres += speeds[second]
                let resistance = train.resistance(at: speed), slope = drive.slope(of: course.grade(at: metres))
                let own: Double
                if gains {
                    let pull = train.pull(at: speed)
                    own = min(pull, pullGrip.map { $0 * (train.acceleration + resistance) } ?? pull) - resistance - slope
                } else {
                    own = min(train.braking, brakeGrip ?? train.braking) + resistance + slope
                    // What it can lose faster than the timetable gains it nothing.
                    guard own < change else { continue }
                }
                guard own > 0, fastest > 0 else { continue }
                allowance += (change / own - 1) * (1 - speed / fastest)
            }
            index = end
        }
        return max(0, allowance)
    }
}

// MARK: - Decision 1234: ATS-P

extension ManualDrive {
    /// Decision 1234: ATS-P, the device that keeps a train under a speed
    /// curve drawn back from what is ahead: a lower limit, the end of the
    /// track kept clear for it (a signal at danger), and the end of its
    /// platform past the stopping point. The curve is the speed a brake
    /// of ``patternShare`` of what it can bring on still stops (or slows)
    /// from in the room left, after the brake's coming on:
    /// `v = √(target² + 2·a·max(0, d − margin))`. Near the curve it warns
    /// (``warnMargin``); over it, it takes the full service brake and
    /// gives the handle back once the train is under the curve again.
    public enum ATSP {
        /// Its curve is drawn for this share of the brake it brings on.
        public static let patternShare = 0.9
        /// The brake it brings on, against the timetable's: the full
        /// service brake (step 7), or what the rail takes without sliding.
        public static var brakeShare: Double { Double(Notch.brakeSteps) / Double(ManualDrive.timetableBrakeStep) }
        /// Seconds of running its curve leaves for its brake to come on.
        public static let responseSeconds = 0.8
        /// It lets a limit be passed by this much before it brakes, m/s
        /// (5 km/h).
        public static let allowance = 5 / 3.6
        /// It warns this near its curve, m/s (5 km/h), or within
        /// ``warnShare`` of the curve's speed where that is less: a slow
        /// train is not warned all the way to every stop.
        public static let warnMargin = 5 / 3.6
        public static let warnShare = 0.06
        /// Having braked, it gives the handle back this far under its
        /// curve, m/s (2 km/h).
        public static let releaseMargin = 2 / 3.6
        /// Metres short of a lower limit's start, and of the end of its
        /// clear track, its curve comes down to its target.
        public static let limitMargin = 10.0
        public static let signalMargin = 25.0
        /// The platform's end stands this far past the stopping point,
        /// and the curve comes down to a stand this far short of it: a
        /// train it stops stands half a platform's margin past its mark.
        public static let bufferMetres = 12.0
        public static let bufferMargin = 6.0
    }

    /// What ATS-P says now.
    public struct Protection: Hashable, Sendable {
        /// What its curve is drawn back from.
        public enum Cause: Hashable, Sendable {
            /// A limit, over the head or ahead.
            case limit
            /// The end of the track kept clear for the train.
            case signal
            /// The end of the platform, past the stopping point.
            case stop
        }

        public let cause: Cause
        /// The speed its curve allows here, m/s.
        public let pattern: Double
        /// Whether it holds the brake (otherwise it warns).
        public let isBraking: Bool
    }

    /// The brake ATS-P brings on, m/s²: the full service brake, and on a
    /// wet rail no more than it takes without the wheels sliding.
    var protectionBraking: Double {
        let full = train.braking * ATSP.brakeShare
        return course.rail.brakeShare.map { min(full, $0 * train.braking * Slip.holdShare) } ?? full
    }

    /// The speed ATS-P's curve to `point` (metres from the take-over)
    /// allows now, m/s: what its brake still slows to `target` from in
    /// the room left, `margin` short of the point and after the brake's
    /// coming on. A fall on the way to the point takes from the brake.
    private func curve(to point: Double, target: Double, margin: Double) -> Double {
        let level = protectionBraking * ATSP.patternShare
        guard level > 0 else { return target }
        let free = speed * ATSP.responseSeconds
        let reach = distance + speed * speed / level + free
        let braking = level + slope(of: course.steepestFall(from: distance, to: min(point, reach)))
        return (target * target + 2 * braking * max(0, point - distance - margin - free)).squareRoot()
    }

    /// The speed the curve to the end of the clear track allows now,
    /// m/s; `nil` while the track is clear to the stop.
    private var signalCurve: Double? {
        signal.map { curve(to: $0, target: 0, margin: ATSP.signalMargin) }
    }

    /// The speed ATS-P's curve allows now, m/s, and what it is drawn back
    /// from: the lowest of the curves to each limit, to the end of the
    /// clear track and to the platform's end.
    func pattern() -> (speed: Double, cause: Protection.Cause)? {
        guard train.braking > 0 else { return nil }
        var lowest = (speed: curve(to: course.stop + ATSP.bufferMetres, target: 0, margin: ATSP.bufferMargin), cause: Protection.Cause.stop)
        if let allowed = signalCurve, allowed <= lowest.speed { lowest = (allowed, .signal) }
        for limit in course.limits where limit.end > distance && limit.speed < train.topSpeed {
            let target = limit.speed + ATSP.allowance
            let allowed = limit.start <= distance ? target : curve(to: limit.start, target: target, margin: ATSP.limitMargin)
            if allowed < lowest.speed { lowest = (allowed, .limit) }
        }
        return lowest
    }

    /// The share of the time now that a signal at danger costs the
    /// train: while its curve is under the limit over the head, what the
    /// train runs short of that limit (all of it at a stand). The
    /// timetable's arrival is put back by it (``allowance``): the time a
    /// signal holds a train is not its driver's.
    private var signalCost: Double {
        let limit = limit(at: distance)
        guard protects, limit > 0, let allowed = signalCurve, allowed < limit else { return 0 }
        return min(max(1 - speed / limit, 0), 1)
    }

    /// Whether a signal at danger stands between the train and its stop:
    /// a stand short of it is not the stop's. Decision 2383: one the head
    /// has passed is not between them.
    var isShortOfSignal: Bool {
        protects && (signal.map { distance <= $0 && $0 < course.stop } ?? false)
    }

    /// ATS-P looks at the speed: over its curve it takes the brake, and
    /// gives it back ``ATSP/releaseMargin`` under it; near the curve it
    /// warns. A train it has brought to a stand it holds there: before a
    /// signal at danger until the signal clears, at the platform's end
    /// for good (the run ends there).
    private mutating func protect() {
        guard protects, !isOver, let allowed = pattern() else {
            protection = nil
            isProtecting = false
            return
        }
        if isProtecting {
            let holds = speed == 0 && allowed.speed <= (allowed.cause == .stop ? ATSP.releaseMargin : 0)
            if !holds, speed <= max(allowed.speed - ATSP.releaseMargin, 0) { isProtecting = false }
        } else if speed > allowed.speed || (allowed.speed <= 0 && notch.step > 0) {
            isProtecting = true
            protected = true
        }
        // Near the curve; and at a signal at danger, why the train is
        // to stand. At a stand it has nothing to say of a limit or the
        // platform's end.
        let near = speed > allowed.speed - min(ATSP.warnMargin, allowed.speed * ATSP.warnShare)
        let atSignal = allowed.cause == .signal && allowed.speed < ATSP.warnMargin
        let warns = atSignal || (near && speed > 0)
        protection = isProtecting || warns ? Protection(cause: allowed.cause, pattern: allowed.speed, isBraking: isProtecting) : nil
    }
}

// MARK: - What the panel shows

extension ManualDrive {
    /// What the driving panel shows of a run, in whole figures, so it is
    /// told to the interface only when one of them changes.
    public struct Reading: Hashable, Sendable {
        public enum Phase: Hashable, Sendable {
            /// The train stands at a stop: the run starts when it leaves.
            case waiting
            case driving
            case over
        }

        public let phase: Phase
        public let notch: Notch
        /// Whole km/h.
        public let speed: Int
        /// The way's limit kept to now, km/h.
        public let limit: Int?
        public let isOverspeed: Bool
        /// Metres to the stopping point: whole metres, tenths within 10 m
        /// (``distanceText``); `nil` while waiting.
        public let remainingTenths: Int?
        /// Decision 690: whole seconds past the timetable's arrival, 0
        /// until then: the player's own run against the timetable, not
        /// the world's train, which keeps to it meanwhile.
        public let lateness: Int
        /// Decision 704: the stopping point is near enough that the brake
        /// is due (``ManualDrive/isStopAhead``): the panel's one line.
        public let stopAhead: Bool
        /// Decision 710: the stopping assist holds the brake.
        public let isAssisting: Bool
        /// REVIEW-L20 P2-6: the stopping assist is on and the train, in
        /// the stopping bar's reach, is too fast for it to take the brake
        /// (``ManualDrive/isTooFastForAssist``).
        public let isTooFastForAssist: Bool
        /// Decision 1234: where the train would come to a stand slowing
        /// as it does now, in tenths of a metre past the stopping point
        /// (negative short of it): whole metres until the last ten;
        /// `nil` while the stopping bar has none to show
        /// (``ManualDrive/predictedStopOffsetMetres``).
        public let predictedTenths: Int?
        /// Decision 1234: the wheels spin or slide now.
        public let slip: Slip.Kind?
        /// Decision 1234: what ATS-P says now.
        public let protection: Caution?
        public let result: Result?

        /// Decision 1234: ATS-P's word to the driver: what its curve is
        /// drawn back from, the speed it allows here in whole km/h, and
        /// whether it holds the brake.
        public struct Caution: Hashable, Sendable {
            public let cause: Protection.Cause
            public let kmh: Int
            public let isBraking: Bool

            public init(cause: Protection.Cause, kmh: Int, isBraking: Bool) {
                self.cause = cause
                self.kmh = kmh
                self.isBraking = isBraking
            }
        }

        /// Before the train has left its stop.
        public static let waiting = Reading(phase: .waiting, notch: .neutral, speed: 0, limit: nil, isOverspeed: false,
                                            remainingTenths: nil, lateness: 0, stopAhead: false, isAssisting: false, isTooFastForAssist: false,
                                            predictedTenths: nil, slip: nil, protection: nil, result: nil)

        /// Decision 704: "Stop ahead 161 m", only while ``stopAhead``.
        public func stopAheadText(in language: DisplayLanguage) -> String? {
            guard stopAhead, let distance = distanceText(in: language) else { return nil }
            return language.text("Stop ahead \(distance)", "前方停車 \(distance)")
        }

        /// "640 m", "8.4 m" within 10 m, "3.2 m past" beyond the point.
        public func distanceText(in language: DisplayLanguage) -> String? {
            guard let tenths = remainingTenths else { return nil }
            if tenths < 0 {
                let past = ManualDrive.metresText(tenths: -tenths)
                return language.text("\(past) past", "超過 \(past)")
            }
            return tenths < 100 ? ManualDrive.metresText(tenths: tenths) : Map3DDriverHUD.distanceText(Int64(tenths / 10))
        }

        /// "On time", or "8 s late" once the timetable's arrival has
        /// passed (decision 690).
        public func latenessText(in language: DisplayLanguage) -> String {
            Map3DDriverHUD.latenessText(Int64(lateness), in: language)
        }

        /// What VoiceOver reads for the panel's figures; with the stop the
        /// run is driven to, when it is known (decision 690).
        public func label(in language: DisplayLanguage, stop: String? = nil) -> String {
            var text = "\(speed) km/h" + language.text(", ", "，") + notch.label(in: language)
            if let limit { text += language.text(", limit \(limit) km/h", "，限速 \(limit) km/h") }
            if let stop { text += language.text(", next stop \(stop)", "，下一站 \(stop)") }
            if let distance = distanceText(in: language) {
                text += stopAhead ? language.text(", stop ahead in \(distance)", "，前方停車 \(distance)")
                    : language.text(", stop in \(distance)", "，停車點 \(distance)")
            }
            if phase == .driving { text += language.text(", ", "，") + latenessText(in: language) }
            return text
        }
    }

    /// A run's result in words.
    public struct ResultText: Hashable, Sendable {
        public let title: String
        /// Where it stopped and how late; empty when it did not stop.
        public let lines: [String]
        public let total: Int?
        public let grade: String?
    }

    static func metresText(tenths: Int) -> String {
        "\(tenths / 10).\(tenths % 10) m"
    }

    public var reading: Reading {
        // Whole metres until the last ten, so the panel is not redrawn
        // every frame on the way.
        let tenths = Int((remaining * 10).rounded())
        return Reading(
            phase: isOver ? .over : .driving, notch: notch, speed: Int(speedKMH.rounded()),
            limit: limitHere.map { Int(($0 * 3.6).rounded()) }, isOverspeed: isOverspeed,
            remainingTenths: abs(tenths) < 100 ? tenths : Int(remaining.rounded()) * 10,
            lateness: max(0, Int(lateness.rounded(.down))),
            stopAhead: isStopAhead,
            isAssisting: isAssisting,
            isTooFastForAssist: isTooFastForAssist,
            predictedTenths: predictedStopOffsetMetres.map {
                let tenths = Int(($0 * 10).rounded())
                return abs(tenths) < 100 ? tenths : Int($0.rounded()) * 10
            },
            slip: isOver ? nil : slip?.kind,
            // The curve's speed is told a whole km/h down: never more
            // than it allows.
            protection: isOver ? nil : protection.map {
                Reading.Caution(cause: $0.cause, kmh: Int(($0.pattern * 3.6).rounded(.down)), isBraking: $0.isBraking)
            },
            result: result
        )
    }
}

extension ManualDrive.Result {
    /// What the result card says; with `settled`, what the world made of
    /// the run (decision 693), a last line says what it brought the
    /// company.
    public func text(in language: DisplayLanguage, settled: DrivenRunSettlement?) -> ManualDrive.ResultText {
        let text = text(in: language)
        guard let line = settled.flatMap({ ManualDrive.settlementText($0, stopped: outcome == .stopped, in: language) }) else { return text }
        return .init(title: text.title, lines: text.lines + [line], total: text.total, grade: text.grade)
    }

    public func text(in language: DisplayLanguage) -> ManualDrive.ResultText {
        switch outcome {
        case .passed:
            return .init(title: language.text("Ran past the stop", "過站了"), lines: [], total: nil, grade: nil)
        case .timedOut:
            return .init(title: language.text("Did not reach the stop in time", "沒有及時到站"), lines: [], total: nil, grade: nil)
        case .stopped:
            let tenths = Int((abs(offset) * 10).rounded())
            let metres = ManualDrive.metresText(tenths: tenths)
            let place = abs(offset) <= ManualDrive.exactMetres ? language.text("Stopped on the mark", "停在停車點上")
                : offset < 0 ? language.text("Stopped \(metres) short", "差 \(metres) 沒到停車點")
                : language.text("Stopped \(metres) past the mark", "超過停車點 \(metres)")
            var lines = [place, Map3DDriverHUD.latenessText(Int64(lateness.rounded()), in: language)]
            if overspeedSeconds >= 0.5 {
                let seconds = Int(overspeedSeconds.rounded())
                lines.append(language.text("Over the limit for \(max(seconds, 1)) s", "超速 \(max(seconds, 1)) 秒"))
            }
            if usedEmergency { lines.append(language.text("Used the emergency brake", "用了緊急煞車")) }
            if assisted { lines.append(ManualDrive.StopAssist.usedText(in: language)) }
            if protected { lines.append(ManualDrive.ATSP.usedText(in: language)) }
            return .init(title: language.text("Arrived", "到站"), lines: lines, total: total, grade: grade.rawValue)
        }
    }
}

// MARK: - The lever

extension ManualDrive {
    /// Decision 1964: which way the handle goes for power. The track, the
    /// drag, the taps above and below the handle, the emergency brake's
    /// key and the spoken hint all follow the one direction.
    public enum LeverDirection: Hashable, Sendable, CaseIterable {
        /// Down for power, up for the brake, the emergency brake at the
        /// top: the one-handle controller pulled for power and pushed
        /// away to brake.
        case pullForPower
        /// Up for power, down for the brake, the emergency brake at the
        /// bottom: decision 704's lever.
        case pushForPower
    }

    /// Decision 1964: the settings' three choices for the handle's
    /// direction, kept on the device and never in a save.
    public enum LeverDirectionMode: String, Hashable, Sendable, CaseIterable {
        /// As the trains of the map's region are driven.
        case regional
        case pullForPower
        case pushForPower

        /// Its `UserDefaults` / `@AppStorage` key.
        public static let key = "manualDrive.leverDirection"

        /// The direction the handle goes on a map of `region`. A map with
        /// no real place under it is ``Map3DStreetRegion/taiwan``'s, as
        /// everywhere else in the 3D map, so it pulls for power.
        public func resolved(for region: Map3DStreetRegion) -> LeverDirection {
            switch self {
            case .pullForPower: .pullForPower
            case .pushForPower: .pushForPower
            case .regional:
                switch region {
                case .taiwan, .japan, .hongKong: .pullForPower
                case .finland: .pushForPower
                }
            }
        }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .regional: language.text("Local convention", "依當地慣例")
            case .pullForPower: language.text("Always pull down for power", "一律下拉加速")
            case .pushForPower: language.text("Always push up for power", "一律上推加速")
            }
        }

        public static func settingTitle(in language: DisplayLanguage) -> String {
            language.text("Lever Direction", "主控桿方向")
        }

        /// Under the setting.
        public static func settingFooter(in language: DisplayLanguage) -> String {
            language.text(
                "For driving a train by hand. Local convention: in Taiwan, Japan and Hong Kong, pull down for power and push up to brake; in Finland, push up for power and pull down to brake.",
                "手動駕駛時使用。依當地慣例：台灣、日本、香港下拉加速、上推煞車；芬蘭上推加速、下拉煞車。"
            )
        }
    }

    /// Decision 704: the handle drawn as one lever with a notch a step,
    /// full power at one end and the emergency brake at the other
    /// (decision 1964: which is at the top is ``LeverDirection``'s): where
    /// a notch stands along it, which notch a drag ends on, and how hard
    /// a step is felt.
    public enum Lever {
        /// How far down the lever `notch` stands, 0 at the top and 1 at
        /// the bottom.
        public static func fraction(of notch: Notch, direction: LeverDirection) -> Double {
            let fromPower = Double(Notch.fullPower.step - notch.step) / Double(Notch.all.count - 1)
            return direction == .pushForPower ? fromPower : 1 - fromPower
        }

        /// The track's ticks from the top down: every notch but the
        /// emergency brake, which has none.
        public static func ticks(direction: LeverDirection) -> [Notch] {
            let brakeFirst = Notch.all.filter { !$0.isEmergency }.sorted { $0.step < $1.step }
            return direction == .pullForPower ? brakeFirst : brakeFirst.reversed()
        }

        /// Which of ``ticks(direction:)`` the handle stands on at `notch`:
        /// with the emergency brake on, the last brake notch's.
        public static func tick(of notch: Notch, direction: LeverDirection) -> Int {
            let ticks = ticks(direction: direction)
            return ticks.firstIndex(of: notch.isEmergency ? .fullBrake : notch) ?? 0
        }

        /// Decision 1234: neutral catches the handle. A drag that began
        /// among the power notches and goes through neutral towards the
        /// brake (or began among the brake ones and goes through it
        /// towards power, either way up the lever) stays on
        /// neutral until the finger is this much of a notch farther than
        /// the first notch beyond would otherwise take, so a quick pull
        /// back to neutral does not run on into the brake or the power.
        public static let neutralCatch = 0.35

        /// The notch a drag that began at `start` stands on after the
        /// finger went `fraction` of the lever's length down (negative
        /// up): the nearest one, so letting go leaves it on a notch;
        /// but neutral holds a drag that crosses it (``neutralCatch``).
        public static func notch(from start: Notch, dragged fraction: Double, direction: LeverDirection) -> Notch {
            guard fraction.isFinite else { return start }
            let down = max(-100, min(100, fraction * Double(Notch.all.count - 1)))
            // In notches, towards the brake.
            let moved = direction == .pushForPower ? down : -down
            let nearest = Notch(step: start.step - Int(moved.rounded()))
            guard nearest.step * start.step < 0 else { return nearest }
            // How far beyond neutral the finger is, in notches.
            let beyond = abs(moved) - Double(abs(start.step))
            return beyond < 0.5 + neutralCatch ? .neutral : nearest
        }

        /// Review L19, P3-15: the drag on the handle now: where the finger
        /// came down and the notch the handle stood on then. A drag the
        /// system cancels never says it ended, so the next one is told
        /// apart by where it began, and starts from the notch the handle
        /// stands on then, not from the one kept.
        public struct Drag: Equatable, Sendable {
            public let x: Double
            public let y: Double
            public let notch: Notch

            /// The drag that began at (`x`, `y`): `held` when that is the
            /// one it kept, otherwise a new one from `notch`, where the
            /// handle stands now.
            public static func began(atX x: Double, y: Double, on notch: Notch, held: Drag?) -> Drag {
                if let held, held.x == x, held.y == y { return held }
                return Drag(x: x, y: y, notch: notch)
            }
        }

        /// How a move of the handle is felt.
        public enum Detent: Hashable, Sendable {
            /// One notch among the power or the brake ones.
            case step
            /// Reaching or crossing neutral, and the emergency brake.
            case heavy
        }

        /// What moving from `old` to `new` is felt as; `nil` for no move.
        public static func detent(from old: Notch, to new: Notch) -> Detent? {
            guard old != new else { return nil }
            return new.isEmergency || new == .neutral || old.step * new.step < 0 ? .heavy : .step
        }
    }

    /// Decision 1180: mechanical detent and pneumatic valve cues emitted when
    /// moving the cab master controller from `old` to `new`.
    public static func notchCues(from old: Notch, to new: Notch) -> [SoundCue] {
        guard old != new else { return [] }
        var cues: [SoundCue] = [.notchClick]
        if new.step < 0, new.step < old.step {
            cues.append(.airBrake)
        } else if old.step < 0, new.step > old.step {
            cues.append(.brakeRelease)
        }
        return cues
    }

    public static func leverText(in language: DisplayLanguage) -> String {
        language.text("Handle", "把手")
    }

    /// What VoiceOver adds to the lever.
    public static func leverHint(direction: LeverDirection, in language: DisplayLanguage) -> String {
        switch direction {
        case .pullForPower:
            language.text("Drag down for power and up for the brake, or tap above or below the handle for one step.",
                          "下拉加速，上推煞車；點把手的上方或下方一次動一格。")
        case .pushForPower:
            language.text("Drag up for power and down for the brake, or tap above or below the handle for one step.",
                          "上推加速，下拉煞車；點把手的上方或下方一次動一格。")
        }
    }

    public static func emergencyText(in language: DisplayLanguage) -> String {
        Notch.emergency.label(in: language)
    }
}

extension ManualDrive.ATSP {
    /// On the result card of a run it braked.
    public static func usedText(in language: DisplayLanguage) -> String {
        language.text("ATS-P braked", "ATS-P 介入煞車")
    }
}

// MARK: - The panel's words

extension ManualDrive {
    public static func startText(in language: DisplayLanguage) -> String {
        language.text("Drive", "駕駛")
    }

    /// Under the start button, and what VoiceOver adds to it.
    public static func startHint(in language: DisplayLanguage) -> String {
        language.text("Drive this train to its next stop yourself.", "自己把這班車開到下一站。")
    }

    public static func waitingText(in language: DisplayLanguage) -> String {
        language.text("You drive when it leaves the stop.", "離站後由你駕駛。")
    }

    public static func powerText(in language: DisplayLanguage) -> String {
        language.text("Power", "加速")
    }

    public static func brakeText(in language: DisplayLanguage) -> String {
        language.text("Brake", "煞車")
    }

    public static func endText(in language: DisplayLanguage) -> String {
        language.text("Stop driving", "結束駕駛")
    }

    public static func doneText(in language: DisplayLanguage) -> String {
        language.text("Back to the train", "回到列車")
    }

    /// Decision 690: before the name of the stop driven to.
    public static func nextLabel(in language: DisplayLanguage) -> String {
        language.text("Next", "下一站")
    }

    public static func stopLabel(in language: DisplayLanguage) -> String {
        language.text("Stop in", "停車點")
    }

    /// Decision 693: what a run settled brought the company: what it
    /// earned, with the passengers it carried, and "a new best" for the
    /// most marks so far after the first; without accounts, which run it
    /// was and the best so far. Nothing for a run that did not stop.
    static func settlementText(_ settled: DrivenRunSettlement, stopped: Bool, in language: DisplayLanguage) -> String? {
        guard stopped else { return nil }
        // Decision 710: the best is of the runs stopped unaided, and a
        // run the assist kept from more says so.
        let unaided = settled.record.arrivals - settled.record.assisted
        let best = settled.isBest && unaided > 1 ? language.text(" · new best", " · 新紀錄") : ""
        if settled.bonus > .zero {
            let riders = settled.riders.groupedText
            return language.text(
                "Earned the company \(settled.bonus.moneyText) · \(riders) aboard", "替公司多賺 \(settled.bonus.moneyText) · 車上 \(riders) 人"
            ) + best + (settled.isCapped ? language.text(" · more without the assist", " · 不用輔助賺更多") : "")
        }
        if settled.keepsAccounts {
            return language.text(
                "Earned the company nothing: score over \(DrivenRun.bonusFloor) to earn", "沒有替公司多賺：超過 \(DrivenRun.bonusFloor) 分才有"
            )
        }
        let runs = settled.record.runs.groupedText
        guard unaided > 0 else { return language.text("Run \(runs) by hand", "手動駕駛第 \(runs) 趟") }
        return language.text("Run \(runs) by hand · best \(settled.record.best) points", "手動駕駛第 \(runs) 趟 · 最佳 \(settled.record.best) 分")
    }

    public static func marksText(_ total: Int, in language: DisplayLanguage) -> String {
        language.text("\(total) points", "\(total) 分")
    }
}
