import GameCore

// Decision 1885: a whole trip driven by hand, stop after stop, and what it
// came to: a layer round ``ManualDrive``, which goes on doing all the
// driving. Each stop is marked by the world's own rules
// (``DrivenRun/marks``); this counts what they do not (ATS-P stepping in,
// wheels that spin or slide, hard braking) and gives the trip one grade.
//
// It only ever reads the world: the timetable's train runs on whatever the
// player does, so giving a trip up leaves nothing to put back. It says
// nothing in words either, only figures and cases: the words come with the
// screen that shows them. The owner's references have no driving model
// (decision 686's table); the figures are this project's.

/// One trip driven by hand: the calls it is to make, and the run now being
/// driven to the next of them.
///
/// The same handle moved at the same ``steps`` gives the same trip, however
/// the time between was cut into frames.
public struct RunChallengeSession: Equatable, Sendable {
    /// A call of the trip, as the train's timetable counts it.
    public struct Call: Hashable, Sendable {
        public let station: StationID
        /// Its entry in ``Train/timetable``, and the cycle of it.
        public let stop: Int
        public let cycle: Int64

        public init(station: StationID, stop: Int, cycle: Int64 = 0) {
            self.station = station
            self.stop = stop
            self.cycle = cycle
        }
    }

    public enum Phase: Hashable, Sendable {
        /// Between two runs: the next starts when the timetable's train
        /// leaves (``takeOver(in:assists:protects:)``).
        case waiting
        case driving
        case over
    }

    /// How the trip ended.
    public enum End: Hashable, Sendable {
        /// Every call was driven to, or missed.
        case completed
        /// The player gave it up.
        case abandoned
        /// The timetable took the train back.
        case handedBack
    }

    public let train: TrainID
    public let calls: [Call]
    /// The calls behind the train, in the order of ``calls``.
    public private(set) var stops: [RunChallengeStop] = []
    /// The run to the next call; the last one, ended, while the next is
    /// waited for.
    public private(set) var drive: ManualDrive?
    public private(set) var end: End?
    /// What has happened on the run being driven.
    public private(set) var events = RunChallengeEvents()
    /// The steps of ``ManualDrive/stepSeconds`` driven so far.
    public private(set) var steps = 0
    /// When the timetable read for ``calls`` begins: a train that has
    /// another by now is on another trip. `nil` for calls given by hand.
    private let begins: GameTime?
    /// Time told and not yet a whole step.
    private var pendingMicroseconds: Int64 = 0

    private static let stepMicroseconds = Int64((ManualDrive.stepSeconds * 1_000_000).rounded())

    /// `nil` for a trip that calls nowhere.
    public init?(train: TrainID, calls: [Call]) {
        self.init(train: train, calls: calls, begins: nil)
    }

    private init?(train: TrainID, calls: [Call], begins: GameTime?) {
        guard !calls.isEmpty else { return nil }
        self.train = train
        self.calls = calls
        self.begins = begins
    }

    /// The rest of the trip `train` is on in `world`: from its next call
    /// (the one after when it is already too near that one to be taken
    /// over) to where it turns round, its timetable ends, or it is back
    /// where it began; no more than `most` calls. `nil` for a train with no
    /// call left to drive to.
    public init?(train id: TrainID, in world: GameWorld, most: Int = .max) {
        guard most > 0, world.canManualDrive(id), let train = world.train(id: id), let execution = train.execution else { return nil }
        var at = (stop: execution.stop, cycle: execution.cycle)
        func call() -> Call { Call(station: train.timetable[at.stop].station, stop: at.stop, cycle: at.cycle) }
        var calls: [Call] = []
        if case .travellingToStop = execution, ManualDriveRun.takeOver(id, in: world) != nil {
            calls.append(call())
        }
        while calls.count < min(most, train.timetable.count) {
            if !calls.isEmpty, train.timetable[at.stop].reverses { break }
            if at.stop + 1 < train.timetable.count {
                at.stop += 1
            } else if train.timetablePeriod != nil {
                at = (0, at.cycle + 1)
            } else {
                break
            }
            calls.append(call())
        }
        self.init(train: id, calls: calls, begins: train.timetable.first?.arrival)
    }

    public var phase: Phase {
        if end != nil { return .over }
        return drive.map { !$0.isOver } ?? false ? .driving : .waiting
    }

    /// Decision 1915: the time told and not yet driven, under a step: a
    /// screen draws the train that much further on, or it would go by
    /// fits and starts between two steps.
    public var pendingSeconds: Double { phase == .driving ? Double(pendingMicroseconds) / 1_000_000 : 0 }

    /// The call being driven to, or waited to leave for.
    public var next: Call? { end == nil ? calls[stops.count] : nil }

    // MARK: The runs

    /// Starts `run` to ``next``; `false` unless one is waited for.
    @discardableResult
    public mutating func depart(_ run: ManualDrive) -> Bool {
        guard phase == .waiting, !run.isOver else { return false }
        drive = run
        events = RunChallengeEvents()
        events.look(at: run)
        pendingMicroseconds = 0
        return true
    }

    /// Takes the train over from `world` for its run to ``next``, once it
    /// has left the call before, and says what track the run goes along
    /// and how long the train is, for the map. `nil` while it has not left,
    /// or cannot be taken over (``ManualDriveRun/shortestMetres``). Calls
    /// the timetable's train has been to meanwhile are missed, and all that
    /// are left once it has gone on to another trip; a train no longer
    /// there to drive is handed back.
    @discardableResult
    public mutating func takeOver(
        in world: GameWorld, assists: Bool = false, protects: Bool = true
    ) -> (track: ManualDriveTrack, length: Double)? {
        guard phase == .waiting else { return nil }
        guard world.canManualDrive(train), let found = world.train(id: train) else {
            handBack()
            return nil
        }
        // The first call the train has still to reach.
        let reached: Int
        if let execution = found.execution, begins == nil || found.timetable.first?.arrival == begins {
            reached = calls.firstIndex {
                if $0.cycle != execution.cycle { return $0.cycle > execution.cycle }
                if case .waitingAtStop = execution { return $0.stop > execution.stop }
                return $0.stop >= execution.stop
            } ?? calls.count
        } else {
            reached = calls.count
        }
        while stops.count < reached, end == nil { record(RunChallengeStop(missed: calls[stops.count])) }
        guard let next, case .travellingToStop(next.stop, cycle: next.cycle)? = found.execution,
              let taken = ManualDriveRun.takeOver(train, in: world, assists: assists, protects: protects) else { return nil }
        depart(taken.drive)
        return (taken.track, taken.length)
    }

    /// Moves the handle.
    public mutating func set(_ notch: ManualDrive.Notch) { drive?.set(notch) }
    public mutating func setAssist(_ on: Bool) { drive?.setAssist(on) }
    public mutating func setProtection(_ on: Bool) { drive?.setProtection(on) }
    /// Where the track kept clear for the train ends
    /// (``ManualDrive/setSignal(_:)``).
    public mutating func setSignal(_ metres: Double?) { drive?.setSignal(metres) }

    /// Drives on for `seconds`, in whole steps: what is left of one is
    /// kept for the next time.
    public mutating func advance(seconds: Double) {
        guard phase == .driving, seconds.isFinite else { return }
        pendingMicroseconds += Int64((min(max(seconds, 0), 5) * 1_000_000).rounded())
        while pendingMicroseconds >= Self.stepMicroseconds, phase == .driving {
            pendingMicroseconds -= Self.stepMicroseconds
            step()
        }
    }

    private mutating func step() {
        drive?.advance(seconds: ManualDrive.stepSeconds)
        steps += 1
        guard let drive else { return }
        events.look(at: drive)
        guard let result = drive.result else { return }
        record(RunChallengeStop(call: calls[stops.count], run: result.run(of: train), events: events))
    }

    private mutating func record(_ stop: RunChallengeStop) {
        stops.append(stop)
        if stops.count == calls.count { end = .completed }
    }

    // MARK: Giving it up

    /// The player gives the trip up. The run being driven is not marked;
    /// the stops already made stay on the card, with no grade.
    public mutating func abandon() { finish(.abandoned) }

    /// The timetable takes the train back, as ``abandon()``.
    public mutating func handBack() { finish(.handedBack) }

    private mutating func finish(_ how: End) {
        guard end == nil else { return }
        end = how
        drive = nil
    }

    // MARK: What a screen shows

    /// The trip so far, or what it came to.
    public var scorecard: RunChallengeScorecard {
        RunChallengeScorecard(train: train, planned: calls.count, stops: stops, end: end)
    }

    /// What a panel shows of the trip beside the run's own figures
    /// (``ManualDrive/Reading``): it changes only when one of them does.
    public struct Reading: Hashable, Sendable {
        public let phase: Phase
        public let end: End?
        /// The call driven to, counted from 1, of ``count``; the last one
        /// once the trip is over.
        public let number: Int
        public let count: Int
        public let next: StationID?
        /// The average of the stops made (``RunChallengeScorecard/score``).
        public let score: Int
        public let events: RunChallengeEvents
        public let last: RunChallengeStop?
    }

    public var reading: Reading {
        Reading(phase: phase, end: end, number: min(stops.count + 1, calls.count), count: calls.count, next: next?.station,
                score: scorecard.score, events: events, last: stops.last)
    }
}

/// Decision 1885: what happened on one run, counted as it was driven: each
/// time something began, not how long it went on.
public struct RunChallengeEvents: Hashable, Sendable {
    /// ATS-P took the brake (``ManualDrive/ATSP``).
    public private(set) var protections = 0
    /// The train went over a limit (``ManualDrive/isOverspeed``).
    public private(set) var overspeeds = 0
    /// The wheels spun under power, and slid under the brake.
    public private(set) var spins = 0
    public private(set) var slides = 0
    /// The player braked the moving train as hard as the full service
    /// brake (``hardShare``), and with the emergency brake. What ATS-P and
    /// the stopping assist brake is not the player's.
    public private(set) var hardBrakes = 0
    public private(set) var emergencies = 0
    /// Some of the run was driven with ATS-P off.
    public private(set) var isUnprotected = false

    private var isProtecting = false
    private var isOverspeed = false
    private var isHard = false
    private var isEmergency = false
    private var slips = 0

    /// A brake is hard from this share of the full service brake, above
    /// brake step 6, and over once it is back to step 5.
    public static let hardShare = 0.9
    public static let easedShare = Double(ManualDrive.timetableBrakeStep) / Double(ManualDrive.Notch.brakeSteps)

    public init() {}

    /// Every time the player braked hard, the emergency brake with it.
    public var harshStops: Int { hardBrakes + emergencies }

    /// Counts what has begun since the last look; to be asked after every
    /// step of the run.
    mutating func look(at drive: ManualDrive) {
        if drive.isProtecting, !isProtecting { protections += 1 }
        isProtecting = drive.isProtecting
        if drive.isOverspeed, !isOverspeed { overspeeds += 1 }
        isOverspeed = drive.isOverspeed
        if drive.slips > slips {
            if drive.slip?.kind == .spin { spins += 1 } else { slides += 1 }
        }
        slips = drive.slips
        if !drive.protects { isUnprotected = true }

        let emergency = drive.notch.isEmergency && drive.speed > 0
        if emergency, !isEmergency { emergencies += 1 }
        isEmergency = emergency
        let service = drive.train.serviceBraking(at: drive.speed)
        let share = drive.speed > 0 && service > 0 ? -drive.applied / service : 0
        if drive.isProtecting || drive.isAssisting || emergency {
            // Not to be counted as it eases off, either.
            isHard = true
        } else if share >= Self.hardShare {
            if !isHard { hardBrakes += 1 }
            isHard = true
        } else if share <= Self.easedShare + 1e-6 {
            isHard = false
        }
    }
}

/// Decision 1885: one call of a trip driven by hand, as it was made.
public struct RunChallengeStop: Hashable, Sendable {
    /// Where the train stood.
    public enum Accuracy: Hashable, Sendable {
        /// Within ``DrivenRun/exactOffset`` of the point (half a metre).
        case perfect
        /// Within ``RunChallengeStop/goodOffset`` (two metres).
        case good
        /// Farther short of it.
        case underrun
        /// Farther past it.
        case overrun
        /// It did not stop there.
        case missed
    }

    /// When it stood there.
    public enum Punctuality: Hashable, Sendable {
        /// Within ``DrivenRun/exactLateness`` of the timetable (5 s).
        case onTime
        case early
        case late
        case missed
    }

    /// World units.
    public static let goodOffset: Int64 = 2 * WorldCoordinate.unitsPerMetre
    /// What each costs. A second over a limit and the emergency brake are
    /// already in the world's marks (``DrivenRun/marks``).
    public static let protectionCost = 5
    public static let slipCost = 2
    public static let hardBrakeCost = 3

    public let call: RunChallengeSession.Call
    /// The run as the world settles it; `nil` for a call the timetable's
    /// train made before the player could take it over.
    public let run: DrivenRun?
    public let events: RunChallengeEvents

    init(call: RunChallengeSession.Call, run: DrivenRun, events: RunChallengeEvents) {
        self.call = call
        self.run = run
        self.events = events
    }

    init(missed call: RunChallengeSession.Call) {
        self.call = call
        run = nil
        events = RunChallengeEvents()
    }

    public var isMissed: Bool { run?.outcome != .stopped }

    public var accuracy: Accuracy {
        guard let run, !isMissed else { return .missed }
        if abs(run.offset) <= DrivenRun.exactOffset { return .perfect }
        if abs(run.offset) <= Self.goodOffset { return .good }
        return run.offset < 0 ? .underrun : .overrun
    }

    public var punctuality: Punctuality {
        guard let run, !isMissed else { return .missed }
        if abs(run.lateness) <= DrivenRun.exactLateness { return .onTime }
        return run.lateness < 0 ? .early : .late
    }

    /// Whole centimetres past the point (negative: short of it), and whole
    /// seconds after the timetable (negative: early); `nil` for a call
    /// missed.
    public var offsetCentimetres: Int? { isMissed ? nil : run.map { Self.rounded($0.offset * 100, by: WorldCoordinate.unitsPerMetre) } }
    public var latenessSeconds: Int? { isMissed ? nil : run.map { Self.rounded($0.lateness, by: 1_000) } }

    /// `value / unit`, a half away from 0.
    private static func rounded(_ value: Int64, by unit: Int64) -> Int {
        let whole = (abs(value) + unit / 2) / unit
        return Int(value < 0 ? -whole : whole)
    }

    /// The world's marks for it.
    public var marks: DrivenRun.Marks { run?.marks ?? DrivenRun.Marks(position: 0, time: 0, handling: 0) }

    /// What the trip takes off them.
    public var deduction: Int {
        events.protections * Self.protectionCost + (events.spins + events.slides) * Self.slipCost + events.hardBrakes * Self.hardBrakeCost
    }

    /// 0 to 100: the marks less the ``deduction``; for a stop the stopping
    /// assist helped with no more than it is paid as
    /// (``DrivenRun/assistedBonusMarks``).
    public var score: Int {
        let score = max(0, marks.total - deduction)
        return run?.assisted == true ? min(score, DrivenRun.assistedBonusMarks) : score
    }
}

/// Decision 1885: what a trip driven by hand came to, stop by stop.
public struct RunChallengeScorecard: Hashable, Sendable {
    /// What keeps a trip from a better grade, whatever its score.
    public enum Limit: Hashable, Sendable, CaseIterable {
        /// A call was missed: no better than C.
        case missedStop
        /// ATS-P took the brake: no better than A.
        case protection
        /// ATS-P was off for some of it: no better than A.
        case unprotected
    }

    public let train: TrainID
    /// How many calls the trip was to make.
    public let planned: Int
    public let stops: [RunChallengeStop]
    /// `nil` while the trip is on.
    public let end: RunChallengeSession.End?

    /// The average of the stops' scores, rounded down
    /// (``DriveShiftSummary/grade``'s way); 0 before the first.
    public var score: Int { stops.isEmpty ? 0 : stops.reduce(0) { $0 + $1.score } / stops.count }

    /// S, A, B or C by the world's bands (``DrivenRun/Marks/grade``) and
    /// the ``limits``: a trip driven to its end is at least a C. `nil`
    /// until then, and for one given up.
    public var grade: DrivenRun.Grade? {
        guard end == .completed, !stops.isEmpty else { return nil }
        let band = DrivenRun.Marks(position: score, time: 0, handling: 0).grade
        let limits = limits
        if band == .d || limits.contains(.missedStop) { return .c }
        return band == .s && !limits.isEmpty ? .a : band
    }

    public var limits: [Limit] {
        Limit.allCases.filter { limit in
            switch limit {
            case .missedStop: missedStops > 0
            case .protection: protections > 0
            case .unprotected: stops.contains(where: \.events.isUnprotected)
            }
        }
    }

    public var perfectStops: Int { stops.count { $0.accuracy == .perfect } }
    public var onTimeStops: Int { stops.count { $0.punctuality == .onTime } }
    public var missedStops: Int { stops.count(where: \.isMissed) }
    public var protections: Int { stops.reduce(0) { $0 + $1.events.protections } }
    public var overspeeds: Int { stops.reduce(0) { $0 + $1.events.overspeeds } }
    public var slips: Int { stops.reduce(0) { $0 + $1.events.spins + $1.events.slides } }
    public var harshStops: Int { stops.reduce(0) { $0 + $1.events.harshStops } }
}
