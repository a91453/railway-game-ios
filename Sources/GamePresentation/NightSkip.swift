import GameCore

/// Decision 305: the shortcut over a night no train runs in. While every train
/// stands still, the session can run the game at its fastest speed up to
/// a little before the first train moves again, tick by tick through
/// `GameWorld.advance(ticks:)`, so midnight, the books and the city run
/// as they would at any speed; the clock is never set.
///
/// Where it stops is found by running a copy of the world ahead
/// (``plan(for:)``): the first moment a train leaves a depot, is sent out
/// or starts a timetabled trip, whatever the line's hours, depots or
/// timetable say. A night with a train running (a line open all night,
/// a late timetabled train, freight, a train running empty to or from a
/// depot) has nothing to skip.
public struct NightSkip: Hashable, Sendable {
    /// Where the skip stops: whole minutes from when it was worked out,
    /// ``lead`` or a little more before ``firstMove``.
    public let stop: GameTime
    /// The start of the minute in which the first train moves again.
    public let firstMove: GameTime

    /// How long before the first train moves the skip stops: time to see
    /// the morning begin.
    public static let lead: Int64 = 10 * GameTime.secondsPerMinute
    /// The shortest stretch worth skipping.
    public static let shortest: Int64 = GameTime.secondsPerHour
    /// How far ahead the first move is looked for.
    public static let horizon: Int64 = GameTime.secondsPerDay

    /// Whether `train` is on its way: placed, and on a trip, running
    /// empty, or with track still to cover.
    public static func isRunning(_ train: Train) -> Bool {
        train.position != nil && (train.execution != nil || train.isDeadheading || train.movement.hasRemainingPath)
    }

    /// The skip from `world` as it is, or `nil` when there is nothing to
    /// skip: no train placed, a train running now, or the first move less
    /// than ``shortest`` (with ``lead``) or more than ``horizon`` away.
    public static func plan(for world: GameWorld) -> NightSkip? {
        guard let firstMove = firstMove(after: world) else { return nil }
        return plan(from: world.clock.now, firstMove: firstMove)
    }

    /// The skip from `now` when the first train moves at `firstMove`.
    static func plan(from now: GameTime, firstMove: GameTime) -> NightSkip? {
        let minute = GameTime.secondsPerMinute
        let gap = (firstMove.seconds - lead - now.seconds) / minute * minute
        guard gap >= shortest else { return nil }
        return NightSkip(stop: GameTime(seconds: now.seconds + gap), firstMove: firstMove)
    }

    /// When a train first moves after `world` as it is, run ahead on a
    /// copy at the fastest speed and then a minute at a time; `nil` when
    /// no train is placed, one runs now, or none moves within ``horizon``.
    static func firstMove(after world: GameWorld, cancellable: Bool = false) -> GameTime? {
        if cancellable && Task.isCancelled { return nil }
        guard let rest = Rest(standing: world) else { return nil }
        // While trains run, every one stands still only between two trips,
        // and one moves within the minute: found in a minute's tick, not a tick at
        // the fastest speed (ten minutes) and then a minute's. The same
        // minute as below, at a seventh of the cost (the demo map at 600×:
        // all its trains stand still every eight minutes).
        let minute = RunAhead(world, at: .normal)
        guard minute.tick() else { return nil }
        if !minute.stands(as: rest) { return minute.start }
        guard let quiet = lastRest(of: world, rest, cancellable: cancellable) else { return nil }
        // The move is within that last tick: find the minute it begins.
        while true {
            if cancellable && Task.isCancelled { return nil }
            let before = quiet.now
            guard quiet.tick() else { return nil }
            if !quiet.stands(as: rest) { return before }
        }
    }

    /// `world` run ahead at the fastest speed to the last tick before its
    /// trains no longer stand as `rest`, at the speed of a minute a tick;
    /// `nil` when none moves within ``horizon``.
    private static func lastRest(of world: GameWorld, _ rest: Rest, cancellable: Bool) -> RunAhead? {
        let probe = RunAhead(world, at: .fast), quiet = RunAhead(world, at: .fast)
        while true {
            if cancellable && Task.isCancelled { return nil }
            guard probe.now.seconds - probe.start.seconds < horizon else { return nil }
            quiet.take(probe)
            guard probe.tick() else { return nil }
            if !probe.stands(as: rest) { break }
        }
        quiet.setSpeed(.normal)
        return quiet
    }

    /// A copy of the world run ahead.
    ///
    /// Decision 2427: on the heap, not in locals. A world is a value of
    /// some kilobytes, and without optimisation every use of one in a
    /// local is another copy in the function's stack frame, under all a
    /// tick calls; the look ahead runs on a task's thread, whose stack is
    /// 544 KB on Apple's systems. Each question about the world is a
    /// function of its own here, whose frame is gone when the tick runs.
    private final class RunAhead {
        private var world: GameWorld
        /// The time it was made at.
        let start: GameTime

        init(_ world: GameWorld, at speed: GameSpeed) {
            self.world = world
            start = world.clock.now
            self.world.setSpeed(speed)
        }

        var now: GameTime { world.clock.now }

        func setSpeed(_ speed: GameSpeed) { world.setSpeed(speed) }

        /// Becomes the world `other` is now.
        func take(_ other: RunAhead) { world = other.world }

        /// Runs a tick; `false` when the game refuses it.
        func tick() -> Bool {
            do { try world.advance(ticks: 1) } catch { return false }
            return true
        }

        func stands(as rest: Rest) -> Bool { Rest(world) == rest }
    }

    /// The speed for the next tick of a skip `remaining` seconds from its
    /// stop: the fastest whose tick does not pass it.
    static func speed(remaining: Int64) -> GameSpeed {
        let speeds: [GameSpeed] = [.fast, .double, .normal, .x60, .x10]
        return speeds.first { $0.tenthsPerTick / 10 <= remaining } ?? .x10
    }

    /// Where the trains stand: what a move changes.
    private struct Rest: Equatable {
        let trains: [TrainID: TrainPosition?]
        let running: Bool

        init(_ world: GameWorld) {
            trains = Dictionary(uniqueKeysWithValues: world.trains.map { ($0.id, $0.position) })
            running = world.trains.contains(where: NightSkip.isRunning)
        }

        /// Where the trains of `world` stand; `nil` when none is placed or
        /// one runs.
        init?(standing world: GameWorld) {
            guard world.trains.contains(where: { $0.position != nil }), !world.trains.contains(where: NightSkip.isRunning) else { return nil }
            self.init(world)
        }
    }

    // MARK: - Text

    /// The shortcut's button, with where it stops.
    public func buttonTitle(in language: DisplayLanguage) -> String {
        language.text("Skip to Morning · \(stop.clockText)", "快轉到早上 · \(stop.clockText)")
    }

    /// What the shortcut does.
    public static func hint(in language: DisplayLanguage) -> String {
        language.text(
            "No trains run until the morning. Runs the game at top speed until just before the first one leaves.",
            "早上之前沒有車。用最快速度跑到第一班車出發前。"
        )
    }

    /// The button while a skip runs, which stops it.
    public static func stopTitle(at stop: GameTime, in language: DisplayLanguage) -> String {
        language.text("Skipping to \(stop.clockText) · Stop", "快轉到 \(stop.clockText) · 停止")
    }

    /// The setting that starts the skip by itself.
    public static func settingTitle(in language: DisplayLanguage) -> String {
        language.text("Skip quiet nights automatically", "夜裡沒有車時自動快轉")
    }

    /// What the setting does.
    public static func settingFooter(in language: DisplayLanguage) -> String {
        language.text(
            "When no train runs at night, the game runs at top speed until just before the first train of the morning, then goes back to your speed.",
            "夜裡沒有車時，遊戲用最快速度跑到早上第一班車出發前，再回到原本的速度。"
        )
    }
}

/// A skip under way (decision 305): where it stops, and the speed to go
/// back to.
public struct NightSkipRun: Hashable, Sendable {
    public let stop: GameTime
    let firstMove: GameTime
    /// The speed the game ran at, or would resume at, before the skip.
    let speed: GameSpeed
    /// Whether the game was paused before the skip.
    let wasPaused: Bool
    /// The session's ``GameSession/commandRevision`` when the skip last
    /// changed the speed: a command since then ends it.
    var revision: Int
}

extension GameSession {
    /// The skip the shortcut offers now (decision 305), or `nil`. The run
    /// ahead is kept until a command: until then the world goes on as it
    /// ran, so the first move stays where it was found.
    public var nightSkip: NightSkip? {
        guard nightSkipRun == nil, !isPausedForBuilding else { return nil }
        let now = world.clock.now
        if world.trains.contains(where: NightSkip.isRunning) { return nil }
        if let memo = nightSkipMemo, memo.covers(now, revision: commandRevision) {
            return memo.firstMove.flatMap { NightSkip.plan(from: now, firstMove: $0) }
        }
        let firstMove = NightSkip.firstMove(after: world)
        nightSkipRunAheadOnMain += 1
        nightSkipMemo = NightSkipMemo(revision: commandRevision, from: now, firstMove: firstMove)
        return firstMove.flatMap { NightSkip.plan(from: now, firstMove: $0) }
    }

    /// Looks at ``nightSkip`` again for ``nightSkipOffer``, which changes
    /// only when the offer does.
    func refreshNightSkipOffer() {
        let offer = nightSkip
        if offer != nightSkipOffer { nightSkipOffer = offer }
    }

    /// ``refreshNightSkipOffer()`` when a building tool or a tile lets go
    /// of the pause, the player changes the speed (player feedback 82.1
    /// and 77.1), or the game loop's tick is done (decision 369): a run
    /// ahead the memo does not answer, after an edit or a second speed tap
    /// within a tick at night, ran on the main actor, up to 160 ms a tap
    /// over midnight. It runs off the main actor
    /// (``lookAgainForNightSkip()``), paused or running, and the offer
    /// stays as it was until then.
    func refreshNightSkipOfferOffTheMainActor() {
        let answered = nightSkipRun != nil || isPausedForBuilding
            || world.trains.contains(where: NightSkip.isRunning)
            || nightSkipMemo?.covers(world.clock.now, revision: commandRevision) == true
        if answered {
            refreshNightSkipOffer()
        } else {
            lookAgainForNightSkip()
        }
    }

    /// ``refreshNightSkipOffer()`` after a command while paused (decision
    /// 330, later), or after the game loop's tick (decision 369): a run
    /// ahead the memo does not answer (some 30 ms a night on the Yilan
    /// Line, 160 ms over midnight, 600 ms on seven lines round Taipei)
    /// runs off the main actor on a copy of the world, one at a time,
    /// beside the game loop rather than in its tick, so game time goes on
    /// meanwhile. The offer stays as it was until it is found; the session
    /// keeps what it found only if no command changed the world since
    /// (ticks since only ran it on as the run ahead did), and then looks
    /// again, which then runs ahead no more. The shortcut itself still
    /// runs ahead at once when the memo does not answer.
    func lookAgainForNightSkip() {
        guard nightSkipRun == nil, !isPausedForBuilding,
              !world.trains.contains(where: NightSkip.isRunning),
              !(nightSkipMemo?.covers(world.clock.now, revision: commandRevision) ?? false) else {
            refreshNightSkipOffer()
            // Decision 497 (P2-4): the shortcut tapped before the run ahead
            // was found, and no command since.
            if let requested = skipToMorningRequested {
                skipToMorningRequested = nil
                if requested == commandRevision { skipToMorning() }
            }
            return
        }
        guard nightSkipLookAhead == nil else { return }
        let world = world, revision = commandRevision
        nightSkipLookAhead = Task { [weak self] in
            guard !Task.isCancelled, self != nil else { return }
            let worker = Task.detached(priority: .userInitiated) {
                NightSkip.firstMove(after: world, cancellable: true)
            }
            let firstMove = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            // A replacement may already own the slot.
            guard !Task.isCancelled, let self else { return }
            nightSkipLookAhead = nil
            if commandRevision == revision {
                nightSkipMemo = NightSkipMemo(revision: revision, from: world.clock.now, firstMove: firstMove)
            }
            lookAgainForNightSkip()
        }
    }

    func cancelNightSkipLookAhead() {
        nightSkipLookAhead?.cancel()
        nightSkipLookAhead = nil
        skipToMorningRequested = nil
    }

    /// Runs the game at its fastest speed to the skip's stop (decision
    /// 305); does nothing when there is nothing to skip.
    public func skipToMorning() {
        guard !isLayingDemoRealLines else { return }
        // Decision 497 (P2-4): a run ahead the memo does not answer (after
        // a command) runs off the main actor, and the skip starts once it
        // is found (``lookAgainForNightSkip()``).
        let answered = nightSkipRun != nil || isPausedForBuilding
            || world.trains.contains(where: NightSkip.isRunning)
            || nightSkipMemo?.covers(world.clock.now, revision: commandRevision) == true
        guard answered else {
            if skipToMorningRequested != commandRevision { cancelNightSkipLookAhead() }
            skipToMorningRequested = commandRevision
            lookAgainForNightSkip()
            return
        }
        guard let skip = nightSkip else { return }
        cancelNightSkipLookAhead()
        // A speed chosen while a tick was worked out is the speed to come
        // back to, not the one before it (``heldSpeed``).
        applyHeldSpeed()
        let clock = world.clock
        isPausedForEvent = false
        nightSkipRun = NightSkipRun(
            stop: skip.stop, firstMove: skip.firstMove, speed: clock.runningSpeed, wasPaused: clock.isPaused, revision: commandRevision
        )
        driveNightSkip()
    }

    /// Ends the skip under way where it is, back at the speed before it.
    public func stopNightSkip() {
        if skipToMorningRequested != nil { cancelNightSkipLookAhead() }
        guard nightSkipRun != nil else { return }
        endNightSkip(pausing: false)
        // Decision 497 (P2-4): ending it is a command, which the memo does
        // not answer; run ahead off the main actor.
        refreshNightSkipOfferOffTheMainActor()
    }

    /// The player chose a speed or paused while a skip ran: the speed is
    /// theirs, and the night is not skipped by itself again.
    func dropNightSkip() {
        guard let run = nightSkipRun else { return }
        autoSkipDeclined = run.firstMove
        nightSkipRun = nil
    }

    /// After a tick (decision 305): goes on with the skip under way, at
    /// the speed whose tick lands on its stop, or ends it; or starts one
    /// when the setting asks to. `aheadOffTheMainActor` (the game loop's
    /// tick, decision 369): a run ahead the memo does not answer runs off
    /// the main actor, and the setting's skip starts after a later tick.
    func continueNightSkip(aheadOffTheMainActor: Bool = false) {
        defer { aheadOffTheMainActor ? refreshNightSkipOfferOffTheMainActor() : refreshNightSkipOffer() }
        guard let run = nightSkipRun else {
            let answered = !aheadOffTheMainActor || nightSkipMemo?.covers(world.clock.now, revision: commandRevision) == true
            if skipsQuietNights, !world.clock.isPaused, tutorial == nil, answered, let skip = nightSkip, autoSkipDeclined != skip.firstMove {
                skipToMorning()
            }
            return
        }
        if world.clock.isPaused {
            // An event paused it: the player sees it at their own speed.
            endNightSkip(pausing: true)
        } else if run.revision != commandRevision || world.clock.now >= run.stop || world.trains.contains(where: NightSkip.isRunning) {
            endNightSkip(pausing: false)
        } else {
            driveNightSkip()
        }
    }

    /// Sets the speed for the skip's next tick.
    private func driveNightSkip() {
        guard var run = nightSkipRun else { return }
        let speed = NightSkip.speed(remaining: run.stop.seconds - world.clock.now.seconds)
        if world.clock.speed != speed {
            logging(.setSpeed(speed)) { $0.setSpeed(speed) }
        }
        run.revision = commandRevision
        if run != nightSkipRun { nightSkipRun = run }
    }

    /// Back at the speed before the skip; paused if it was, or if
    /// `pausing`.
    private func endNightSkip(pausing: Bool) {
        guard let run = nightSkipRun else { return }
        nightSkipRun = nil
        autoSkipDeclined = run.firstMove
        var clock = world.clock
        clock.setSpeed(run.speed)
        if clock != world.clock { logging(.setSpeed(run.speed)) { $0.setSpeed(run.speed) } }
        if run.wasPaused || pausing { logging(.pause) { $0.pause() } }
    }
}

/// The run ahead behind ``GameSession/nightSkip``: the first move found
/// from `from`, for the commands up to `revision`.
struct NightSkipMemo: Sendable {
    let revision: Int
    let from: GameTime
    let firstMove: GameTime?

    /// Whether it still answers at `now` after the commands up to
    /// `revision`: at the moment it was worked out (a train about to
    /// leave makes the first move that moment, and it has just been worked
    /// out off the main actor, decisions 328 and 369), then until the
    /// first move, or for an hour when none was found.
    func covers(_ now: GameTime, revision: Int) -> Bool {
        revision == self.revision && from <= now
            && (now == from || firstMove.map({ now < $0 }) ?? (now.seconds < from.seconds + GameTime.secondsPerHour))
    }
}
