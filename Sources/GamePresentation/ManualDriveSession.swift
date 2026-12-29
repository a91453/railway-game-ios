import Foundation
import GameCore

/// Decision 686: a run the player drives by hand, as a session keeps it:
/// waiting for the followed train to leave its stop, or driving along the
/// track read when it was taken over.
struct ManualDriveRun: Sendable {
    let train: TrainID
    let line: LineID?
    var lineCheckedAt: Int
    /// Decision 1313: retained across the wait for the next departure.
    var shift = DriveShiftSummary()
    var leg: DriveShiftSummary.LegKey?
    /// The track and the run, once the train has been taken over.
    var driving: (track: ManualDriveTrack, drive: ManualDrive, length: Double)?
    /// An early arrival stays at the player's stop until the timetable
    /// train departs. Otherwise opting in would jump back down the track.
    typealias Placement = (track: ManualDriveTrack, metres: Double, length: Double, stop: Double)
    var heldStop: Placement?
    var placement: Placement? {
        // Decisions 1915 and 2383: driven in whole steps, and drawn between them.
        driving.map { ($0.track, $0.drive.distance + $0.drive.speed * $0.drive.pendingSeconds, $0.length, $0.drive.course.stop) } ?? heldStop
    }
    /// When the run was last stepped, on the map's clock.
    var stepped: Double?
    /// Decision 693: whether the run, ended, has been told to the world.
    var settled = false
    /// Decision 710: whether the stopping assist is on for it.
    var assists = false
    /// Decision 1234: whether ATS-P is on for it (``ManualDrive/ATSP``).
    var protects = false
    /// Decision 1234: the world's time the signal ahead was last read at:
    /// it is read again only once the world has gone on.
    var signalRead: GameTime?
    /// Decision 1915: the trip the run is part of, whose drive it then is.
    var challenge: RunChallengeSession?
}

extension ManualDrive.Rail {
    /// Decision 1234: the rail's grip in `world` today, from its weather
    /// (``MapWeather``): dry under a clear sky, wet in rain, worse in a
    /// thunderstorm or a typhoon, and worst when it falls on a map under
    /// snow (``Map3DRegionLook/snow``).
    public init(world: GameWorld) {
        let sky = MapWeather(world: world).sky
        self.init(sky: sky, snow: sky != .clear && Map3DRegionLook(world: world).snow)
    }

    /// The rail's grip under `sky`, on a map under snow or not.
    public init(sky: MapWeather.Sky, snow: Bool) {
        switch sky {
        case .clear: self = .dry
        case .rain: self = snow ? .snow : .wet
        case .thunderstorm, .typhoon: self = snow ? .snow : .storm
        }
    }
}

extension ManualDrive {
    /// Decision 690: what the driving card says of the run above its
    /// figures: the line and the way the train runs, and the stop it is
    /// driven to. Read when the run is taken over and kept for it, since
    /// the world's train runs on to its timetable and would name the stop
    /// after.
    public struct Heading: Hashable, Sendable {
        public let line: LineID?
        /// "Local · Alpha → Gamma", or the line's name.
        public let route: String?
        /// The stop driven to; `nil` while the train waits at one.
        public let stop: String?

        /// `waiting` is what was read when the handle was taken, kept for
        /// the way where the train says less of it once it runs.
        init(_ hud: Map3DDriverHUD?, after waiting: Heading? = nil) {
            line = hud?.line ?? waiting?.line
            route = hud?.routeText ?? waiting?.route ?? hud?.lineName
            if waiting != nil, case .next(let name)? = hud?.place { stop = name } else { stop = nil }
        }
    }
}

extension GameWorld {
    /// Decision 686: how far train `id` is into its run to its next stop:
    /// the run, the world units it has covered and the whole seconds since
    /// it set off; `nil` unless it runs to a stop of its timetable.
    func manualDriveTakeOver(of id: TrainID) -> (run: ServiceRun, covered: Int64, elapsed: Int64)? {
        guard let train = train(id: id), case .travellingToStop? = train.execution, train.position != nil,
              let run = train.times?.run, let curve = runCurve(of: run, for: train.performance) else { return nil }
        let elapsed = max(0, clock.now.seconds - run.start.seconds)
        guard elapsed < run.seconds else { return nil }
        return (run, min(run.length, curve.distance(at: elapsed * 1000)), elapsed)
    }

    /// Decision 1234: the speed the timetable's train runs `run` at in
    /// each second from `elapsed` seconds into it to its arrival, m/s
    /// (``ManualDrive/allowance(train:course:speeds:)``).
    func manualDriveTimetableSpeeds(of run: ServiceRun, for performance: TrainPerformance, from elapsed: Int64) -> [Double] {
        guard elapsed >= 0, elapsed < run.seconds, let curve = runCurve(of: run, for: performance) else { return [] }
        var last = curve.distance(at: elapsed * 1_000)
        return ((elapsed + 1)...run.seconds).map { second in
            let now = curve.distance(at: second * 1_000)
            defer { last = now }
            return Double(now - last) / Double(WorldCoordinate.unitsPerMetre)
        }
    }

    /// Decision 686: whether train `id` can be driven by hand: it runs to
    /// a timetable (a stop to drive to, and an arrival to keep).
    public func canManualDrive(_ id: TrainID) -> Bool {
        guard let train = train(id: id), train.position != nil else { return false }
        return train.execution != nil || assignedLine(of: id) != nil
    }
}

extension ManualDriveRun {
    /// A one-off timetable ending here has no departure to wait for.
    func canWaitForDeparture(of train: Train) -> Bool {
        guard let execution = train.execution else { return false }
        return execution.stop + 1 < train.timetable.count || train.timetablePeriod != nil
    }

    /// The timetable train can still be approaching the player's stop,
    /// standing there, or already on a later leg.
    func newDeparture(of train: Train) -> GameTime? {
        guard case .travellingToStop? = train.execution, let departure = train.times?.departure else { return nil }
        if let leg, departure.seconds <= leg.legStartTick { return nil }
        return departure
    }

    /// A run is taken over only with this much of it left, in metres: less,
    /// and the next one is waited for.
    static let shortestMetres: Int64 = 300

    /// The track and the run for `train` taken over now in `world`, or
    /// `nil` while it stands at a stop or is too near its next one.
    static func takeOver(
        _ id: TrainID, in world: GameWorld, assists: Bool = false, protects: Bool = false
    ) -> (track: ManualDriveTrack, drive: ManualDrive, length: Double)? {
        guard let train = world.train(id: id), let found = world.manualDriveTakeOver(of: id) else { return nil }
        let units = WorldCoordinate.unitsPerMetre
        let remaining = found.run.length - found.covered
        guard remaining >= shortestMetres * units, let track = ManualDriveTrack(train: train, in: world, remaining: remaining) else { return nil }
        let limits = found.run.limits.compactMap { limit -> ManualDrive.Limit? in
            guard limit.end > found.covered else { return nil }
            return ManualDrive.Limit(start: Double(limit.start - found.covered) / Double(units), end: Double(limit.end - found.covered) / Double(units),
                                     speed: Double(limit.speed) / 3.6)
        }
        // Decision 1234: the way's grades under the train, and the rail's
        // grip in today's weather; the timetable's arrival is put back
        // by what the train's power curve, the climbs and a wet rail
        // take over the timetable's own train, so it can still be kept.
        // Decision 1401: and pulls and brakes as its kind does.
        let performance = ManualDrive.Train(train.performance, type: train.type)
        let scheduled = Double(found.run.seconds - found.elapsed)
        let timetable = ManualDrive.Course(stop: track.stopMetres, limits: limits, scheduled: scheduled,
                                           grades: track.grades(length: Double(train.length)), rail: ManualDrive.Rail(world: world))
        let allowance = ManualDrive.allowance(train: performance, course: timetable,
                                              speeds: world.manualDriveTimetableSpeeds(of: found.run, for: train.performance, from: found.elapsed))
        let course = ManualDrive.Course(stop: timetable.stop, limits: limits, scheduled: scheduled + allowance, grades: timetable.grades,
                                        rail: timetable.rail)
        var drive = ManualDrive(train: performance, course: course, speed: world.trainSpeedKMH(of: id) / 3.6,
                                assists: assists, protects: protects)
        // The timetable's train, which brakes the same on any rail and
        // any fall, may be nearer its stop than this one can still stop
        // from: then the next run is waited for. Decision 2383: on a dry
        // rail too, where a fall, or a limit it is slowing for, puts it
        // over ATS-P's curve: taken over there, the player was braked at
        // once, and marked for it.
        if let allowed = drive.pattern(), drive.speed > allowed.speed { return nil }
        drive.setSignal(track.clearEnd(in: world))
        return (track, drive, Double(train.length))
    }
}

extension GameSession {
    /// Decision 686: whether the followed train can be driven by hand.
    public var canManualDrive: Bool {
        followedTrainID.map { world.canManualDrive($0) } ?? false
    }

    /// Decision 686: the player takes the followed train's handle: from
    /// now (or from when it leaves its stop) to its next stop, the 3D map
    /// draws it where the player drives it. The game runs at 1× for it:
    /// a faster game comes down to 1×, and one paused resumes at 1×
    /// (review L17-5: asked of the paused clock's speed, which is none, a
    /// game paused at 10× was left to resume at 10×). Until the handle is
    /// given back the speed goes no higher (``speedCap``).
    /// Nothing for a train without a timetable. Decision 710: with
    /// `assist`, the stopping assist is on for the run
    /// (``ManualDrive/StopAssist``).
    public func startManualDrive(assist: Bool = false) {
        guard manualDriveRun == nil, let id = followedTrainID, world.canManualDrive(id) else { return }
        if world.clock.runningSpeed.tenthsPerTick > Map3DFollowSpeed.driving.tenthsPerTick {
            setRunningSpeed(Map3DFollowSpeed.driving)
        }
        beginManualDrive(ManualDriveRun(train: id, line: world.assignedLine(of: id), lineCheckedAt: commandRevision, assists: assist))
    }

    /// Decision 1313: available through the final result card, including
    /// a missed stop or refusal. The phase publishes changes to the
    /// otherwise unobserved run at takeover, settlement and dismissal.
    public var driveShiftSummary: DriveShiftSummary? {
        manualDrivePhase == nil ? nil : manualDriveRun?.shift
    }

    public var canContinueManualDrive: Bool {
        guard manualDriveSettlement != nil, manualDriveReading?.result?.outcome == .stopped,
              let run = manualDriveRun, followedTrainID == run.train,
              let train = world.train(id: run.train), train.position != nil,
              world.assignedLine(of: run.train) == run.line else { return false }
        if run.canWaitForDeparture(of: train) { return true }
        // Already on the last leg: only offer it if it can be taken now.
        return run.newDeparture(of: train) != nil
            && ManualDriveRun.takeOver(run.train, in: world, assists: run.assists, protects: run.protects) != nil
    }

    /// Opt in once per stop. Keep the driver's settings, but start the
    /// next leg with a fresh handle, clock, signal and settlement.
    @discardableResult
    public func continueManualDrive() -> Bool {
        guard let run = manualDriveRun, canContinueManualDrive else { return false }
        railEventDetector.reset()
        beginManualDrive(ManualDriveRun(train: run.train, line: run.line, lineCheckedAt: commandRevision,
                                       shift: run.shift, leg: run.leg, heldStop: run.placement,
                                       assists: run.assists, protects: run.protects))
        return true
    }

    func beginManualDrive(_ run: ManualDriveRun) {
        manualDriveRun = run
        manualDriveReading = .waiting
        manualDrivePhase = .waiting
        manualDriveHeading = ManualDrive.Heading(world.map3DDriverHUD(of: run.train, in: language))
        manualDriveSettlement = nil
        // Decision 2173: an opening mission.
        noteOpeningDeed(.drove)
        stepManualDrive(at: nil)
    }

    /// Decision 686: gives the handle back: the map draws the world's
    /// train again.
    public func endManualDrive() {
        dropManualDriveChallenge()
        guard manualDriveRun != nil || manualDriveReading != nil else { return }
        manualDriveRun = nil
        manualDriveReading = nil
        manualDrivePhase = nil
        manualDriveHeading = nil
        manualDriveSettlement = nil
        railEventDetector.reset()
        updateFollowSounds()
    }

    /// Decision 686: moves the handle a step towards power or towards the
    /// brake, whichever way up the lever is (decision 1964).
    public func moveManualDriveNotch(towardsPower: Bool) {
        guard let notch = manualDriveRun?.driving?.drive.notch else { return }
        setManualDriveNotch(towardsPower ? notch.raised : notch.lowered)
    }

    /// Decision 710: turns the stopping assist on or off for the run
    /// being driven (and the one waited for).
    public func setManualDriveAssist(_ on: Bool) {
        guard manualDriveRun != nil else { return }
        manualDriveRun?.assists = on
        manualDriveRun?.move({ $0.setAssist(on) }, { $0.setAssist(on) })
        publishManualDrive()
    }

    /// Decision 1234: turns ATS-P (``ManualDrive/ATSP``) on or off for the
    /// run being driven (and the one waited for). The driving panel turns
    /// it on; a run started without it is driven as before.
    public func setManualDriveProtection(_ on: Bool) {
        guard manualDriveRun != nil else { return }
        manualDriveRun?.protects = on
        manualDriveRun?.move({ $0.setProtection(on) }, { $0.setProtection(on) })
        publishManualDrive()
    }

    public func setManualDriveNotch(_ notch: ManualDrive.Notch) {
        guard let old = manualDriveRun?.driving?.drive.notch else { return }
        manualDriveRun?.move({ $0.set(notch) }, { $0.set(notch) })
        if let current = manualDriveRun?.driving?.drive.notch {
            for cue in ManualDrive.notchCues(from: old, to: current) {
                playSound?(cue)
            }
        }
        publishManualDrive()
    }

    /// Decision 686: steps the hand-driven run to `time` (seconds on the
    /// map's clock, `nil` for no time passing) and says where the 3D map
    /// draws its train: on which track, how many metres into the run, and
    /// how long the train is in world units, and (decision 710) how many
    /// metres into the run its stopping point is, for the mark there;
    /// `nil` when none is driven or before the first takeover. During
    /// the dwell between legs the train stays where the player stopped.
    @discardableResult
    public func stepManualDrive(at time: Double?) -> (track: ManualDriveTrack, metres: Double, length: Double, stop: Double)? {
        guard var run = manualDriveRun else { return nil }
        guard followedTrainID == run.train, let train = world.train(id: run.train), train.position != nil,
              run.lineCheckedAt == commandRevision || world.assignedLine(of: run.train) == run.line else {
            handBackManualDrive()
            return nil
        }
        run.lineCheckedAt = commandRevision
        let passed = time.flatMap { now in run.stepped.map { min(max(now - $0, 0), 0.25) } } ?? 0
        if let time { run.stepped = time }
        if run.driving == nil {
            if train.times?.departure?.seconds != run.leg?.legStartTick { run.heldStop = nil }
            if run.challenge != nil {
                if run.departOnChallenge(with: train, in: world) { railEventDetector.reset() }
            } else if let departure = run.newDeparture(of: train),
               let driving = ManualDriveRun.takeOver(run.train, in: world, assists: run.assists, protects: run.protects) {
                run.driving = driving
                run.leg = .init(trainID: run.train, legSequence: run.shift.legCount + 1, legStartTick: departure.seconds)
                run.signalRead = world.clock.now
                manualDriveHeading = ManualDrive.Heading(world.map3DDriverHUD(of: run.train, in: language), after: manualDriveHeading)
            } else if run.leg != nil, !run.canWaitForDeparture(of: train) {
                endManualDrive()
                return nil
            }
        } else if !world.clock.isPaused {
            // Decision 1234: where the track kept clear for the train
            // ends, read again once the world has gone on.
            if run.signalRead != world.clock.now, let driving = run.driving, !driving.drive.isOver {
                run.signalRead = world.clock.now
                let clear = driving.track.clearEnd(in: world)
                run.move({ $0.setSignal(clear) }, { $0.setSignal(clear) })
            }
            // A second of the game for each of the clock's at 1×, and no
            // more whatever the clock runs at (a night being skipped).
            let rate = min(world.clock.speed.tenthsPerTick, Map3DFollowSpeed.driving.tenthsPerTick)
            let seconds = passed * Double(rate) / Double(GameSpeed.x1.tenthsPerTick)
            run.move({ $0.advance(seconds: seconds) }, { $0.advance(seconds: seconds) })
        }
        manualDriveRun = run
        settleManualDrive()
        stepManualDriveChallenge()
        publishManualDrive()
        if let driving = run.driving, let playSound {
            let manualState = RailEventDetector.ManualState(
                track: driving.track,
                distance: driving.drive.distance,
                speedKMH: driving.drive.speedKMH,
                phase: driving.drive.isOver ? .over : .driving,
                limits: driving.drive.course.limits
            )
            let cues = railEventDetector.step(
                world: world,
                followedTrainID: run.train,
                isMap3DOpen: isMap3DOpen,
                inCab: isCabView,
                manual: manualState,
                at: time ?? ProcessInfo.processInfo.systemUptime
            )
            for cue in cues {
                playSound(cue)
            }
        }
        return run.placement
    }

    /// Decision 693: tells the world of the run once it has ended, as the
    /// one command that makes it count
    /// (``PlayerCommand/Edit/settleDrivenRun(_:)``, logged and replayed as
    /// any edit), and keeps what the world made of it for the result
    /// card. A run the world refuses is left as decision 686 had it: its
    /// marks shown and nothing counted.
    private func settleManualDrive() {
        guard let run = manualDriveRun, !run.settled, let key = run.leg,
              let result = run.driving?.drive.result, !run.shift.contains(key) else { return }
        // A refusal is final too. Never retry it after the world's
        // minimum interval has elapsed, even if another frame arrives.
        manualDriveRun?.settled = true
        let driven = result.run(of: run.train)
        guard let settlement = (try? performCommand(.edit(.settleDrivenRun(driven))))?.drivenRun else { return }
        manualDriveRun?.shift.record(driven, settlement: settlement, for: key)
        manualDriveSettlement = settlement
    }

    /// Decision 686: for the screenshot review only: the run being driven
    /// ends as one stopped just short of the mark, a few seconds late, so
    /// its result can be looked at without driving a whole run. Decision
    /// 710: at the run's own stopping point, so the train is looked at
    /// where it would stand; with `assisted`, the stopping assist brings
    /// it to the stand, from the handle in neutral.
    public func finishManualDriveForScreenshot(assisted: Bool = false) {
        guard var run = manualDriveRun, !run.settled, let driving = run.driving else { return }
        let stop = driving.drive.course.stop
        var drive: ManualDrive
        if assisted {
            let train = driving.drive.train
            drive = ManualDrive(train: train, course: .init(stop: stop, scheduled: 2), speed: (2 * 20 * 0.8 * train.braking).squareRoot(), distance: stop - 20)
            drive.setAssist(true)
            for _ in 0..<12 where !drive.isOver { drive.advance(seconds: 5) }
        } else {
            drive = ManualDrive(train: driving.drive.train, course: .init(stop: stop, scheduled: -4), speed: 0.3, distance: stop - 0.8)
            drive.set(ManualDrive.Notch(step: -ManualDrive.timetableBrakeStep))
            drive.advance(seconds: 5)
        }
        run.driving = (driving.track, drive, driving.length)
        manualDriveRun = run
        settleManualDrive()
        publishManualDrive()
    }

    /// Decision 704: for the screenshot review only: the run being driven
    /// is 160 m short of its stopping point at 45 km/h under a limit of
    /// 60, the brake on, so the "stop ahead" line and the limit's sign can
    /// be looked at without driving a whole run. Decision 710: with
    /// `standing`, the train stands that many metres short of its own
    /// stopping point instead (negative: past it), the handle in neutral,
    /// so the stopping bar's three states can be looked at; with
    /// `assisting`, it runs that many metres short of it instead, at a
    /// speed the stopping assist takes the brake at, and the assist has it.
    public func nearStopForScreenshot(standing: Double? = nil, assisting: Double? = nil) {
        guard var run = manualDriveRun, !run.settled, let driving = run.driving else { return }
        var drive: ManualDrive
        if let assisting {
            let stop = driving.drive.course.stop, train = driving.drive.train
            // Stopping there asks for some eight tenths of the timetable's braking.
            let speed = (2 * assisting * 0.8 * train.braking).squareRoot() - 0.8 * train.braking * ManualDrive.StopAssist.leadSeconds
            drive = ManualDrive(train: train, course: .init(stop: stop, scheduled: 60), speed: speed, distance: stop - assisting)
            drive.setAssist(true)
            drive.advance(seconds: 0.02)
        } else if let standing {
            let stop = driving.drive.course.stop
            drive = ManualDrive(train: driving.drive.train, course: .init(stop: stop, scheduled: 60), speed: 0, distance: stop - standing)
        } else {
            drive = ManualDrive(train: driving.drive.train,
                                course: .init(stop: 160, limits: [.init(start: 0, end: 400, speed: 60 / 3.6)], scheduled: 60), speed: 45 / 3.6)
            drive.set(ManualDrive.Notch(step: -3))
        }
        run.driving = (driving.track, drive, driving.length)
        manualDriveRun = run
        publishManualDrive()
    }

    /// The speed and the drive the followed train is heard with while it is
    /// driven by hand.
    var manualDriveSound: (kmh: Double, drive: GameWorld.TrainDrive?)? {
        if manualDriveRun?.heldStop != nil { return (0, nil) }
        guard let drive = manualDriveRun?.driving?.drive else { return nil }
        // Review L17-14: a run that ended past the mark or out of time
        // keeps the speed it ended at, and the train is drawn standing:
        // it is heard standing too, not running until the card is closed.
        if drive.isOver { return (0, nil) }
        return (drive.speedKMH, drive.drive)
    }

    /// Decision 1238 (`MAP3D-HSR-COARSE-PLACE-NAME`): live hand-driven train
    /// speed in km/h read from the non-observed run state, or `nil` outside
    /// manual driving. Safe to poll from the 3D camera callback without
    /// subscribing SwiftUI views to per-frame reading updates.
    public var manualDriveLiveSpeedKMH: Double? {
        if manualDriveRun?.heldStop != nil { return 0 }
        guard let drive = manualDriveRun?.driving?.drive else { return nil }
        return drive.isOver ? 0 : drive.speedKMH
    }

    /// Decision 1180: whether the hand-driven train's head is currently on a
    /// bridge span (`nil` outside manual driving or after the run ended).
    var manualDriveOnBridge: Bool? {
        guard let driving = manualDriveRun?.driving, !driving.drive.isOver else { return nil }
        return driving.track.isOnBridge(at: driving.drive.distance)
    }

    /// Decision 1190: hand-driven leg progress in metres for cabin announcer triggers.
    var manualDriveProgress: (coveredMetres: Double, remainingMetres: Double)? {
        guard let driving = manualDriveRun?.driving, !driving.drive.isOver else { return nil }
        let covered = max(0, driving.drive.distance)
        let remaining = max(0, driving.drive.course.stop - driving.drive.distance)
        return (covered, remaining)
    }

    private func publishManualDrive() {
        let reading = manualDriveRun?.driving?.drive.reading ?? (manualDriveRun == nil ? nil : .waiting)
        guard reading != manualDriveReading else { return }
        manualDriveReading = reading
        if manualDrivePhase != reading?.phase { manualDrivePhase = reading?.phase }
        updateFollowSounds()
    }
}
