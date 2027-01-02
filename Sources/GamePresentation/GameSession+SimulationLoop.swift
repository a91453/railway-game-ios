import Foundation
import GameCore

extension GameSession {
    // MARK: - Traffic control

    /// Turns traffic control on or off through
    /// `GameWorld.setTrafficControl(_:)`. With it on, a train takes its whole
    /// route before it leaves and others wait for it; turning it on is
    /// refused while two trains need the same track.
    public func setTrafficControl(_ enabled: Bool) {
        perform(.setTrafficControl(enabled)) { _, _, _ in
            enabled
                ? language.text(
                    "Traffic control is on. Trains take their whole route before they leave.",
                    "交通控制已開啟。列車出發前會先預約整條進路。"
                )
                : language.text("Traffic control is off. Trains no longer wait for each other.", "交通控制已關閉。列車不再互相等待。")
        }
    }

    /// Turns switch interlocking on or off through
    /// `GameWorld.setSwitchInterlocking(_:)` (decision 756). With it and
    /// traffic control on, a train whose route needs a switch thrown the
    /// other way waits for it before it moves.
    public func setSwitchInterlocking(_ enabled: Bool) {
        perform(.setSwitchInterlocking(enabled)) { _, _, _ in
            enabled
                ? language.text(
                    "Switches now take time to throw. A train waits for them before it moves.",
                    "道岔扳轉現在要時間。列車會等道岔扳好才開動。"
                )
                : language.text("Switches no longer take time to throw.", "道岔扳轉不再需要時間。")
        }
    }

    // MARK: - Disruptions

    /// Whether this game's holidays and events stay as they are because it
    /// has a scenario's goals (decision 154, later): a challenge is the
    /// same for everyone (decision 145), so they cannot be turned on. An
    /// older save that has them on keeps them too (the owner's decision on
    /// the #319–#400 review): turned off, a result reached on holiday peaks
    /// would be kept, and nothing in the save remembers they were on.
    public var eventsAreFixed: Bool {
        world.scenario != nil
    }

    /// Sets how strongly disruptions bite, or turns them off with `nil`
    /// (decision 154), through `GameWorld.setDisruptions(_:)`. The country
    /// whose holidays the game keeps stays as it is; turned on again, it is
    /// the map's (``CountryLookup``), or Taiwan's on a blank map. Decision
    /// 162: the weather's seed stays too; turned on, it is the demand
    /// events' (1 without them). In a game with a scenario's goals they
    /// stay as they are (``eventsAreFixed``).
    public func setDisruptionLevel(_ level: DisruptionLevel?) {
        guard level != world.disruptions?.level else { return }
        guard !eventsAreFixed else {
            message = StatusMessage(kind: .failure, text: world.disruptions == nil
                ? language.text(
                    "A challenge's rules are fixed: it has no holidays, weather or other events.",
                    "挑戰的規則固定，不含連假、天氣與其他事件。"
                )
                : Self.challengeSavedWithEventsText(in: language))
            return
        }
        let country = world.disruptions?.country ?? world.geoAnchor.map(CountryLookup.country(at:)) ?? HolidayCalendar.home
        let seed = world.disruptions?.seed ?? world.demandEvents?.seed ?? 1
        perform(.setDisruptions(level.flatMap { Disruptions(level: $0, country: country, seed: seed) })) { _, _, _ in
            level == nil
                ? language.text("Holidays and other events off: every week's demand is the same.", "連假等事件已關閉：每週的需求都一樣。")
                : language.text("Holidays and other events on: \(level!.title(in: language)).", "連假等事件已開啟：\(level!.title(in: language))。")
        }
    }

    /// What a challenge saved with holidays and events on says of them
    /// (decision 154, later): they stay, and its result is not kept.
    public static func challengeSavedWithEventsText(in language: DisplayLanguage) -> String {
        language.text(
            "This challenge was saved with holidays and events on: they stay as they are, and its result is not kept.",
            "這一局挑戰存檔時已開著連假與事件：設定不能更改，成績不列入紀錄。"
        )
    }

    // MARK: - Passenger routing

    /// Chooses how passengers released from now on find their way, through
    /// `GameWorld.setPassengerRoutingMode(_:)`: across the whole network,
    /// changing trains and walking between stations nearby (`network`), or
    /// only on a line that calls at both ends (`direct`). Those already
    /// waiting or riding keep their way.
    public func setPassengerRoutingMode(_ mode: PassengerRoutingMode) {
        guard mode != world.passengerRoutingMode else { return }
        perform(.setPassengerRoutingMode(mode)) { _, _, _ in
            mode == .network
                ? language.text(
                    "Passengers now plan journeys across the network and change trains.",
                    "乘客現在會規劃跨路線的旅程並轉乘。"
                )
                : language.text(
                    "Passengers now take only a line that serves both their stations.",
                    "乘客現在只搭兩站都停靠的路線。"
                )
        }
    }

    // MARK: - Economy

    /// Switches a managed company to free play through
    /// `GameWorld.setEconomyMode(_:)`: no fares or running costs, and
    /// ridership the player sets. Free play cannot become managed again,
    /// as the reference loads a free-play save only in free play
    /// (`MetroSaveModePolicy`): its ridership would be the player's, not
    /// the city's.
    ///
    /// Decision 497 (P2-5, B): the switch turns unlimited funds on (in the
    /// edit itself, ``PlayerCommand/Edit/setEconomyMode(_:)``, so the
    /// command log replays it), so
    /// building and buying cost nothing from then on. A company in the red
    /// still cannot switch: free play is not a way out of going bankrupt.
    /// Nor can a company with
    /// a loan: interest is paid only by a managed company (decision 67), so
    /// the loan would become money it never pays for. Nor can a challenge
    /// being played (``isFreePlayLocked``).
    public func setEconomyMode(_ mode: EconomyMode) {
        guard mode != world.accounts.mode else { return }
        guard mode == .free else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Free play cannot become a managed company again. Start a new game to manage one.",
                "自由模式無法再改回經營模式。要經營公司，請開新遊戲。"
            ))
            return
        }
        guard !isFreePlayLocked else {
            message = StatusMessage(kind: .failure, text: Self.freePlayLockedText(in: language))
            return
        }
        guard world.economy.balance >= .zero else {
            message = StatusMessage(kind: .failure, text: language.text(
                "The company is in the red. Bring the balance back above zero before switching to free play, or start a new game.",
                "公司目前虧損。請先讓餘額回到零以上再切換到自由模式，或開新遊戲。"
            ))
            return
        }
        guard world.accounts.loan == .zero else {
            message = StatusMessage(kind: .failure, text: language.text(
                "The company still owes \(world.accounts.loan.moneyText). Free play pays no interest, so repay the loan before switching.",
                "公司仍有 \(world.accounts.loan.moneyText) 貸款。自由模式不付利息，請先還清貸款再切換。"
            ))
            return
        }
        // Decision 715: nor with a term loan, which falls due only at a
        // managed company's midnight.
        guard world.accounts.termLoans.isEmpty else {
            let owed = world.accounts.termLoansOutstanding.moneyText
            message = StatusMessage(kind: .failure, text: language.text(
                "The company still has term loans, \(owed) with their interest. Free play never pays them, so repay them before switching.",
                "公司還有定期貸款，連利息共 \(owed)。自由模式不會到期付款，請先提前還清再切換。"
            ))
            return
        }
        _ = try? performCommand(.edit(.setEconomyMode(mode)))
        message = StatusMessage(kind: .success, text: language.text(
            "Free play: no fares or running costs, building costs nothing, and you set each station's ridership.",
            "自由模式：不收票價，也沒有營運成本，蓋東西不用錢；各站的客源由你設定。"
        ))
    }

    /// Whether this game cannot become free play because a challenge is
    /// being played (decision 86, later): its goals, deadline and
    /// bankruptcy are judged only at a managed company's midnights, so in
    /// free play it would never end. Once it has ended, the game may.
    public var isFreePlayLocked: Bool {
        world.scenario.map { $0.outcome == nil } ?? false
    }

    /// Why ``isFreePlayLocked`` keeps the game managed.
    /// What the confirmation before switching to free play says (decision
    /// 46; HANG2 P2-5, decision 497): what free play is, that the cash
    /// stays where it is, and that the switch goes one way.
    public static func freePlaySwitchText(in language: DisplayLanguage) -> String {
        language.text(
            "Free play has no fares or running costs, and you set each station's ridership. Building and buying cost nothing from then on, and achievements are no longer counted. It cannot become a managed company again.",
            "自由模式不收票價、沒有營運成本，各站的客源由你設定。之後蓋東西、買車都不用錢，也不再計成就。切換後無法再改回經營模式。"
        )
    }

    public static func freePlayLockedText(in language: DisplayLanguage) -> String {
        language.text(
            "A challenge is being played: its goals are judged only for a managed company. Finish it, or start a new game for free play.",
            "挑戰進行中：目標只在經營模式下判定。完成挑戰，或開新遊戲玩自由模式。"
        )
    }

    /// Sets the network's fare rules through `GameWorld.setFareRules(_:)`.
    public func setFareRules(_ rules: FareRules) {
        perform(.setFareRules(rules)) { _, _, _ in
            language.text("Fares: \(rules.displayText(in: language)).", "已更新票價規則：\(rules.displayText(in: language))。")
        }
    }

    /// Sells a day pass at `price`, or stops with `nil`, through
    /// `GameWorld.setDayPass(_:)` (decision 324). Going on sale, or at a
    /// new price, prints a ticket (decision 373).
    public func setDayPass(_ price: Money?) {
        let before = world.accounts.dayPass
        let done = perform(.setDayPass(price)) { _, _, _ in
            guard let price else { return language.text("Day passes are no longer sold.", "已停售一日週遊券。") }
            return language.text("Day passes on sale at \(price.centsText).", "一日週遊券開賣，每張 \(price.centsText)。")
        }
        if done != nil, price != nil, price != before { playSound?(.ticketIssued) }
    }

    // MARK: - Game loop

    /// Real time per simulation tick. At 600× (``GameSpeed/normal``) a tick
    /// is one game minute, so a game day lasts 144 real seconds; at 1× it is
    /// a tenth of a game second (Stage W2a).
    public nonisolated static let tickInterval: Duration = .milliseconds(100)
    /// The most real time one loop step turns into ticks (five ticks).
    public nonisolated static let maximumStepDuration: Duration = .milliseconds(500)

    /// Decision 460: how the game loop paces itself on this device, set by
    /// the app from its CPU and how hot it runs.
    public static var tickPace = TickPace()

    /// Whether the real-time loop is currently advancing the world.
    public var isGameLoopRunning: Bool {
        gameLoop != nil
    }

    /// Turns `elapsed` real time into whole ticks and advances the world by
    /// them, at once, on the main actor. While paused, elapsed time is
    /// discarded rather than saved up. If GameCore refuses to advance (game
    /// time is at its limit), the world is unchanged and the refusal is
    /// shown as the status message. The game loop does the same a tick at a
    /// time, worked out off the main actor (``startGameLoop()``).
    public func advance(realElapsed elapsed: Duration) {
        let ticks = dueTicks(realElapsed: elapsed)
        if ticks > 0 {
            let listening = playSound != nil
            finish(Result { () throws(GameError) in try Self.advanced(world, by: ticks, listening: listening) })
        }
        noteRealTime(elapsed)
    }

    /// Puts `ticks` of game time in place at once, as the game loop does a
    /// tick at a time: a replay of the command log (decision 193).
    func advance(ticks: Int) {
        finish(Result { () throws(GameError) in try Self.advanced(world, by: ticks, listening: false) })
    }

    /// The whole ticks `elapsed` real time makes due; none while paused,
    /// when the time is discarded rather than saved up.
    private func dueTicks(realElapsed elapsed: Duration) -> Int {
        guard !world.clock.isPaused else {
            tickAccumulator.reset()
            return 0
        }
        return tickAccumulator.ticks(for: elapsed)
    }

    /// What a step of ticks made of a world: the world after it, and the
    /// trains that arrived at a call within it and where, in train order.
    struct TickStep: Sendable {
        var world: GameWorld
        var arrived: [SoundCue.ArrivedTrain]
        /// How many ticks it is.
        var ticks: Int
        /// What traffic control shows of ``world``, when the step read it.
        var traffic: TrafficReading?
        /// Decision 330: the station master's advice for ``world``, when
        /// the step worked it out.
        var advice: WorkedAdvice?
        /// Decision 379: the map's glide to ``world``, from the trains seen
        /// in the world of revision `from`, when the step worked it out.
        var glide: (from: Int, motion: TrainMotion)?
        /// Decision 485: the 3D map's train heights of ``world``, when the
        /// step worked them out.
        var trainHeights: Map3DTrains.Heights?
        /// The map's bubbles of ``world`` (``GameWorld/situationAlerts()``)
        /// and the period they are for (``situationAlertsPeriod``), when the
        /// step worked them out.
        var alerts: (period: Int64, alerts: [MapAlert])?
    }

    /// `world` advanced by `ticks`, all or nothing. `listening` (sounds
    /// are played) advances a tick at a time, comparing only the arrival
    /// times (holding the whole world would copy what the ticks change): a
    /// step of several ticks can hold a train sent out, arriving and
    /// completing its service, and a completed service keeps no times to
    /// compare. Reads nothing but its arguments, so it can run off the main
    /// actor.
    nonisolated static func advanced(_ world: GameWorld, by ticks: Int, listening: Bool) throws(GameError) -> TickStep {
        var world = world
        guard listening else {
            try world.advance(ticks: ticks)
            return TickStep(world: world, arrived: [], ticks: ticks)
        }
        var arrived: [SoundCue.ArrivedTrain] = []
        for _ in 0..<ticks {
            let arrivals = SoundCue.arrivals(in: world)
            try world.advance(ticks: 1)
            arrived += SoundCue.trainsArrived(since: arrivals, in: world)
        }
        return TickStep(world: world, arrived: arrived, ticks: ticks)
    }

    /// Makes `outcome`, a step worked out from ``world`` as it is now, the
    /// world, with what follows a step: no edit before it can be undone,
    /// the arrival sound, the income (decision 117), the year's close and
    /// the scenario's end. A refused step changes nothing and shows the
    /// refusal.
    /// `fromLoop`: the game loop's tick, after which the night skip runs
    /// ahead off the main actor (decision 369).
    private func finish(_ outcome: Result<TickStep, GameError>, fromLoop: Bool = false) {
        let step: TickStep
        switch outcome {
        case .success(let advanced):
            step = advanced
        case .failure(let error):
            message = refusal(error)
            return
        }
        isApplyingTick = true
        defer { isApplyingTick = false }
        // Decision 330: each piece timed for the map's frame readout.
        let meter = FrameCostMeter.shared
        let closedBefore = world.accounts.years.last?.year
        let endedBefore = world.scenario?.outcome != nil
        let lastEntry = world.accounts.entries.last
        let dayBefore = world.clock.now.seconds / GameTime.secondsPerDay
        let timeBefore = world.clock.now
        let worldBefore = world
        let revisionBefore = worldRevision
        // Decision 2611: at 1×, nine ticks of ten move the clock by a tenth of a second and
        // nothing else. What follows a step has nothing to find in one, unless a command came
        // since it last looked.
        let isIdle = step.arrived.isEmpty && step.world.isStill(since: worldBefore) && followedRevision == commandRevision && nightSkipRun == nil
        meter.measure(.stepWorld) {
            // The map's bubbles the tick worked out, in place before the
            // new world's marks read them (``situationAlerts``).
            if let alerts = step.alerts {
                situationAlertsMemo = SituationAlertsMemo(revision: commandRevision, period: alerts.period, alerts: alerts.alerts)
            }
            isLogging = true
            world = step.world
            isLogging = false
            // Decision 1865: the 3D map shows the bubbles too, and the
            // world's change refreshes them only on the 2D map.
            if isMap3DOpen, let alerts = step.alerts {
                refreshMapBubblesUnderMap3D(situationAlerts: alerts.alerts)
            }
            log(.advance(ticks: step.ticks), at: timeBefore)
            // The speed chosen while the tick was worked out, after it and
            // before the revision is kept with what the tick read.
            applyHeldSpeed()
            // Decision 195: the ticks that ran, and the followed train's way.
            ticksRun += Int64(step.ticks)
            if let traffic = step.traffic { trafficMemo = (worldRevision, traffic) }
            // Decision 379: likewise, the map's glide.
            glideMemo = step.glide.map { glide in
                var motion = glide.motion
                motion.source = worldRevision
                return (worldRevision, glide.from, motion)
            }
            // Decision 485: likewise, the 3D map's train heights, or the
            // last ones kept on when the tick moved no train.
            if let heights = step.trainHeights {
                trainHeightsMemo = (worldRevision, heights)
            } else if let memo = trainHeightsMemo, memo.revision == revisionBefore, step.world.trains == worldBefore.trains {
                trainHeightsMemo = (worldRevision, memo.heights)
            }
            // Decision 330: likewise, for this world only.
            workedAdvice = step.advice.map { (worldRevision, $0) }
            // Game time moved on: no edit before it can be undone. Emptied
            // only when not empty (decision 367): emptying an empty history
            // still told everything reading Undo and Redo to look again,
            // the screen's frame among them, at every tick.
            if !undoHistory.isEmpty { undoHistory.removeAll() }
            if !redoHistory.isEmpty { redoHistory.removeAll() }
            editGestureHasSnapshot = false
        }
        meter.measure(.stepFollow) {
            endFollowIfGone()
            trainSpeedometer.observe(followedTrainID, from: worldBefore, to: world)
        }
        if !isIdle { meter.measure(.stepPlatforms) { platformUse.record(world) } }
        meter.measure(.stepSound) {
            if let playSound, let cue = SoundCue.arrivalCue(for: step.arrived, watched: watchedTrainIDs, speed: world.clock.speed, in: world) {
                playSound(cue)
            }
            updateFollowSounds()
            noteHorn()
            noteRailEvents()
            noteDeparture(from: worldBefore)
        }
        guard !isIdle else { return }
        meter.measure(.stepIncome) {
            // Decision 117: fares and rent settled within the step.
            noteIncome(since: lastEntry)
            retireCoveredShortfall()
            noteDayLoss(since: dayBefore)
        }
        // Decision 256: fares over the stations, goals met, towns grown.
        meter.measure(.stepActions) { noteActions(since: worldBefore) }
        if let closed = world.accounts.years.last?.year, closed != closedBefore {
            yearEndYear = closed
        }
        if !endedBefore, world.scenario?.outcome != nil {
            scenarioJustEnded = true
        }
        if worldBefore.careerGoal?.achievedDay == nil, world.careerGoal?.achievedDay != nil {
            playSound?(.goalMet)
        }
        // Decision 175: the secretary room reads what the step changed.
        meter.measure(.stepNews) {
            observeNews(closedBefore: closedBefore)
            // Decision 1206: step high speed (60×+) safely down to 10× on severe alerts.
            observeHighSpeedGuardrail()
            // Decision 1044: a bought line's first train out, its ceremony.
            noteLineOpenings()
        }
        if world.clock.now.seconds / GameTime.secondsPerDay > dayBefore {
            meter.measure(.stepMidnight) {
                // Decision 509: before the achievements, which say theirs last.
                noteZonedCellsBuiltOn()
                checkAcquireAllRealLinesCareerGoal()
                onMidnight?()
            }
        }
        // Decision 2173: the opening festival's missions, each game hour.
        if world.clock.now.seconds / 3_600 != worldBefore.clock.now.seconds / 3_600 {
            noteOpeningDeed(nil)
            // Decision 2558: running costs can empty the till in a lesson too.
            if tutorial != nil { giveTutorialAidIfStuck() }
        }
        // Decision 305: the night's skip goes on, ends or starts.
        meter.measure(.stepNightSkip) { continueNightSkip(aheadOffTheMainActor: fromLoop) }
        followedRevision = commandRevision
    }

    /// A tick of the game loop being worked out off the main actor
    /// (decision 143), from the world as it was when it began.
    struct LoopTick: Sendable {
        /// The world the tick advances.
        let world: GameWorld
        /// ``worldRevision`` when the tick began: a command since then
        /// changed the world the tick was worked out from.
        let revision: Int
        /// Whether sounds are played (see ``advanced(_:by:listening:)``).
        let listening: Bool
        /// Whether to read what traffic control shows of the world after
        /// the tick (``TrafficReading``), with the words of ``train``'s
        /// wait: the last tick of a step is the one shown.
        var readsTraffic = true
        /// The selected train when the tick began.
        let train: TrainID?
        let language: DisplayLanguage
        /// The last reading, whose kinds of scheduled waits the tick's
        /// reading keeps (decision 210).
        var previousTraffic: TrafficReading?
        /// Decision 2611: whether ``previousTraffic`` was read from ``world`` itself, not from a
        /// world a command or a tick has changed since.
        var previousTrafficIsOfWorld = false
        /// Decision 330: what the tick needs to work out the station
        /// master's advice, which the news reads once a game hour.
        var advice: AdviceProbe?
        /// Decision 379: the glide the map showed last, which the tick's
        /// glide goes on from; `nil` with no map, or at 1×.
        var glide: TrainMotion?
        /// The period of game time whose map bubbles the session already
        /// has for the world as it is (``situationAlerts``), which the tick
        /// does not work out again.
        var alertsPeriod: Int64?
        /// Decision 485: whether the 3D map shows the trains, whose body
        /// heights the tick then reads when it moved them.
        var trainHeights = false
        /// Decision 2611: ``world``'s own train heights, when the session has them: the trains the
        /// tick leaves where they were keep theirs.
        var previousHeights: Map3DTrains.Heights?
        /// CABVIEW-2 (decision 379 續三): more ticks of the same step come
        /// after this one, back to back (``glidesOnThroughTheStep``).
        var stepGoesOn = false

        /// CABVIEW-2: the game loop's step has more ticks after this one.
        /// At 10× and 60×, the maps glide over the whole step, from the
        /// glide shown before it, so this tick works out no glide of its
        /// own. Faster, a step's track may run past a few calls (five
        /// ticks are 25 minutes at 600×), further than a glide follows,
        /// so each tick glides on its own as before.
        mutating func goesOnInTheStep() {
            guard Self.glidesOverTheStep(at: world.clock.speed) else { return }
            stepGoesOn = true
            glide = nil
        }

        /// The speeds a step's ticks glide as one: 10× and 60×.
        static func glidesOverTheStep(at speed: GameSpeed) -> Bool {
            speed == .x10 || speed == .x60
        }

        /// Advances ``world`` by one tick off the main actor, and reads
        /// what traffic control shows of it there too (decision 64's later
        /// fix: a deadlock search takes longer than a frame). The world
        /// is a copy: the session's stays as it is, and commands still
        /// apply to it, while this runs.
        func work() async -> Result<TickStep, GameError> {
            let tick = self
            return await Task.detached(priority: .userInitiated) {
                // Decision 470: the routes of a new passenger plan worked
                // out first, on every core.
                let world = await PassengerRoutesAhead.given(to: tick.world)
                // Decision 328: timed for the map's frame readout.
                return FrameCostMeter.shared.measure(.step) {
                    Result { () throws(GameError) in
                        var step = try GameSession.advanced(world, by: 1, listening: tick.listening)
                        tick.enrich(&step, from: world)
                        return step
                    }
                }
            }.value
        }

        /// Decision 1254: populates post-tick readouts (`traffic`, `alerts`,
        /// `advice`, `glide`, `trainHeights`) in a separate frame so they do
        /// not inflate the stack frame active while ``GameSession/advanced(_:by:listening:)``
        /// runs on the 512 KB cooperative pool thread.
        @inline(never)
        private func enrich(_ step: inout TickStep, from before: GameWorld) {
            let world = step.world
            let period = world.clock.now.seconds / GameSession.situationAlertsPeriod
            let needsAlerts = period != alertsPeriod
            if readsTraffic, !needsAlerts, previousTrafficIsOfWorld, var kept = previousTraffic, kept.language == language, world.isStill(since: before) {
                // Decision 2611: the clock has not reached the next second and no train has
                // moved, so the trains wait for what they waited for.
                if let train { _ = kept.waitText(of: train, in: world, language: language) }
                step.traffic = kept
            } else if readsTraffic, needsAlerts {
                // Share a single query memo between TrafficReading and situationAlerts.
                let (held, waits) = world.heldDeparturesAndRouteWaits()
                step.traffic = TrafficReading(world: world, waits: waits, train: train, in: language, previous: previousTraffic)
                step.alerts = (period, world.situationAlerts(held: held, waits: waits))
            } else {
                if readsTraffic {
                    step.traffic = TrafficReading(world: world, train: train, in: language, previous: previousTraffic)
                }
                // The map's bubbles, whose deadlock search took the
                // bought Sanying Line's main actor 70–100 ms (Linux
                // release) at every tick at 6000x.
                if needsAlerts {
                    step.alerts = (period, world.situationAlerts())
                }
            }
            // Decision 330: some 40 ms on the Yilan Line, once
            // a game hour.
            step.advice = advice?.advice(of: world)
            // Decision 379: the map's glide, tens of ms on the
            // High Speed Rail at 6000×; its time is given when
            // it is shown.
            step.glide = glide.flatMap { previous in
                previous.source.map { ($0, TrainMotion(world: world, previous: previous, time: previous.time)) }
            }
            // Decision 485: the 3D map's train heights, tens of
            // ms with 35 trains, when the tick moved a train.
            if trainHeights, world.trains != before.trains {
                step.trainHeights = previousHeights.map { $0.updated(from: before, to: world) } ?? Map3DTrains.Heights(world: world)
            }
        }
    }

    /// A tick of the game loop beginning from the world as it is now, or
    /// `nil` while paused.
    func beginLoopTick() -> LoopTick? {
        guard !world.clock.isPaused else { return nil }
        loopTickRevision = worldRevision
        return LoopTick(
            world: world, revision: worldRevision, listening: playSound != nil, train: selectedTrainID, language: language,
            previousTraffic: trafficMemo?.reading,
            previousTrafficIsOfWorld: trafficMemo?.revision == worldRevision,
            advice: AdviceProbe(
                hour: newsWatch.hour, leader: lineLossLeaderMemo.kept(atRevision: commandRevision),
                placeToPass: placeToPassMemo.kept(atRevision: commandRevision)
            ),
            glide: world.clock.speed == .x1 ? nil : glideToGoOnFrom,
            alertsPeriod: situationAlertsMemo.flatMap { $0.revision == commandRevision ? $0.period : nil },
            trainHeights: isMap3DOpen,
            previousHeights: trainHeightsMemo.flatMap { $0.revision == worldRevision ? $0.heights : nil }
        )
    }

    /// The glide a tick beginning now goes on from: the one the last tick
    /// worked out when the map has not shown it yet, or else the one the
    /// map showed. Review G: a game loop running ticks back to back began
    /// the next before the map showed the last, from the glide before it,
    /// so the map worked out every glide but a step's first again here.
    private var glideToGoOnFrom: TrainMotion? {
        guard shownGlide != nil else { return nil }
        if let memo = glideMemo, memo.revision == worldRevision { return memo.motion }
        return shownGlide
    }

    // MARK: - The trains' glide on the map (decision 379)

    /// The map's trains for the world as it is now, gliding on from
    /// `previous` (the glide it showed last) and seen at `time` (seconds
    /// on the map's clock): ``TrainMotion/init(world:previous:time:)``,
    /// worked out with the tick off the main actor when the tick glided on
    /// from this same `previous`, or else here.
    /// Decision 485: the 2D map (under the 3D one) and the 3D map both
    /// take it after a tick; the second gets the glide the first did, not
    /// one worked out again on the main actor.
    public func trainMotion(after previous: TrainMotion, at time: Double) -> TrainMotion {
        if let shown = shownGlide, shown.source == worldRevision { return shown }
        // CABVIEW-2: a step's ticks but its last come back to back; the
        // glide shown goes on, and the step's last tick glides from it
        // over the whole step.
        if glidesOnThroughTheStep, let shown = shownGlide { return shown }
        var motion: TrainMotion
        if let memo = glideMemo, memo.revision == worldRevision, memo.from == previous.source, world.clock.speed != .x1 {
            motion = memo.motion.seen(at: time, after: previous)
        } else {
            motion = TrainMotion(world: world, previous: previous, time: time)
        }
        motion.source = worldRevision
        glideMemo = nil
        shownGlide = motion
        return motion
    }

    /// Decision 485: the bodies' heights the 3D map puts the trains' cars
    /// at, for the world as it is now: worked out with the tick off the
    /// main actor when it can be, or else here, once for each world.
    public func map3DTrainHeights() -> Map3DTrains.Heights {
        if let memo = trainHeightsMemo, memo.revision == worldRevision { return memo.heights }
        let heights = Map3DTrains.Heights(world: world)
        trainHeightsMemo = (worldRevision, heights)
        return heights
    }

    /// The map no longer shows the trains: the ticks stop working out
    /// their glide.
    public func mapStoppedGliding() {
        shownGlide = nil
        glideMemo = nil
    }

    // MARK: - Traffic control on the map (decision 64)

    /// What the map draws of traffic control (``GameCore/GameWorld/trafficOverlay()``)
    /// for the world as it is now: read with the tick that made it, off
    /// the main actor, or else (after a command) here, once.
    public var trafficOverlay: TrafficOverlay {
        _ = trafficReadingsTaken
        return trafficReading().overlay
    }

    /// ``GameCore/GameWorld/routeWaitText(of:in:)`` of the world as it is
    /// now, in ``language``: the selected train's read with the tick, and
    /// none searched for a train the tick's reading shows waits for nothing.
    public func routeWaitText(of id: TrainID) -> String? {
        _ = trafficReadingsTaken
        var reading = trafficReading()
        // Decision 497 (P2-3): while the reading after a command is worked
        // out, the words the last one has, none searched for here.
        guard trafficMemo?.revision == worldRevision else { return reading.texts[id] ?? nil }
        let text = reading.waitText(of: id, in: world, language: language)
        trafficMemo = (worldRevision, reading)
        return text
    }

    private func trafficReading() -> TrafficReading {
        if let memo = trafficMemo, memo.revision == worldRevision { return memo.reading }
        // Decision 497 (P2-3): after a command, the last reading until the
        // new one, worked out off the main actor, is in.
        if let last = trafficMemo?.reading {
            // Mac playtest C1: the step's last tick brings the next one.
            if trafficComesWithStepAt != worldRevision { readTrafficOffTheMainActor(after: last) }
            return last
        }
        // Decision 1254: in live app sessions, avoid blocking the first frame
        // on save open; reuse the in-flight initial alerts task when it already
        // covers this worldRevision, otherwise start a background traffic read.
        if worksOutInitialMapReadsOffTheMainActor {
            if initialTrafficCoveredRevision != worldRevision, trafficComesWithStepAt != worldRevision {
                readTrafficOffTheMainActor(after: nil)
            }
            return .empty
        }
        trafficReadOnTheMainActor += 1
        let reading = TrafficReading(world: world, in: language)
        trafficMemo = (worldRevision, reading)
        return reading
    }

    /// Works out the reading of traffic control of the world as it is
    /// now off the main actor, as the game loop's tick does, and keeps it
    /// if the world is still as it was then. Once for each world.
    private func readTrafficOffTheMainActor(after last: TrafficReading?) {
        let revision = worldRevision
        guard trafficReadTask?.revision != revision else { return }
        trafficReadTask?.task.cancel()
        trafficReadsStarted += 1
        let (world, train, language) = (world, selectedTrainID, language)
        let task = Task { [weak self] in
            let detached = Task.detached(priority: .userInitiated) { () -> TrafficReading? in
                guard !Task.isCancelled else { return nil }
                return TrafficReading(world: world, train: train, in: language, previous: last)
            }
            let reading = await withTaskCancellationHandler {
                await detached.value
            } onCancel: {
                detached.cancel()
            }
            guard let self, !Task.isCancelled, let reading, self.worldRevision == revision else { return }
            self.trafficMemo = (revision, reading)
            self.trafficReadingsTaken &+= 1
        }
        trafficReadTask = (revision, task)
    }

    /// Works out ``situationAlerts`` of the world as it is now off the
    /// main actor (decision 497, P2-3; decision 1254), and puts them on the
    /// map if no command changed the world meanwhile and no tick brought
    /// fresher ones. Cancels superseded background reads and, on initial
    /// live save open, populates the first ``trafficMemo`` from the same
    /// shared ``GameWorld/heldDeparturesAndRouteWaits()`` evaluation.
    func workOutSituationAlertsOffTheMainActor() {
        let revision = commandRevision
        let period = world.clock.now.seconds / GameSession.situationAlertsPeriod
        if let active = situationAlertsTask, active.revision == revision, active.period == period {
            return
        }
        situationAlertsTask?.task.cancel()
        initialTrafficCoveredRevision = nil
        let world = world
        let worldRevisionAtStart = worldRevision
        let includeInitialTraffic = worksOutInitialMapReadsOffTheMainActor && trafficMemo == nil && trafficReadTask == nil
        let train = selectedTrainID
        let language = language
        if includeInitialTraffic {
            initialTrafficCoveredRevision = worldRevisionAtStart
        }
        let task = Task { [weak self] in
            let detached = Task.detached(priority: .userInitiated) { () -> (alerts: [MapAlert], traffic: TrafficReading?)? in
                guard !Task.isCancelled else { return nil }
                let (held, waits) = world.heldDeparturesAndRouteWaits()
                guard !Task.isCancelled else { return nil }
                let alerts = world.situationAlerts(held: held, waits: waits)
                guard !Task.isCancelled else { return nil }
                let traffic = includeInitialTraffic
                    ? TrafficReading(world: world, waits: waits, train: train, in: language, previous: nil)
                    : nil
                return (alerts, traffic)
            }
            let result = await withTaskCancellationHandler {
                await detached.value
            } onCancel: {
                detached.cancel()
            }
            guard let self else { return }
            if self.situationAlertsTask?.revision == revision && self.situationAlertsTask?.period == period {
                self.initialTrafficCoveredRevision = nil
            }
            guard !Task.isCancelled, let result else { return }
            if let initialTraffic = result.traffic, self.worldRevision == worldRevisionAtStart, self.trafficMemo == nil {
                self.trafficMemo = (worldRevisionAtStart, initialTraffic)
                self.trafficReadingsTaken &+= 1
            }
            guard self.commandRevision == revision else { return }
            let currentPeriod = self.world.clock.now.seconds / GameSession.situationAlertsPeriod
            if let existing = self.situationAlertsMemo, existing.revision == revision, existing.period == currentPeriod {
                return
            }
            guard period == currentPeriod || self.situationAlertsMemo == nil || self.situationAlertsMemo?.revision != revision else { return }
            self.situationAlertsMemo = SituationAlertsMemo(revision: revision, period: period, alerts: result.alerts)
            self.refreshMapMarks()
        }
        situationAlertsTask = (revision, period, task)
    }

    /// Returns once the map's readings begun off the main actor are in.
    func mapReadsSettled() async {
        await situationAlertsTask?.task.value
        await trafficReadTask?.task.value
    }

    /// Ends `tick` with what ``LoopTick/work()`` made of it: the world
    /// after it, as ``advance(realElapsed:)`` would make it. A command
    /// since the tick began (an edit, an undo, a pause, a speed) changed
    /// the world it was worked out from, so the tick is dropped and the
    /// game falls behind by it, the command standing as the player made
    /// it on the world they saw. Returns whether the tick was taken.
    @discardableResult
    func finish(_ tick: LoopTick, with outcome: Result<TickStep, GameError>) -> Bool {
        defer {
            loopTickRevision = nil
            applyHeldSpeed()
        }
        guard tick.revision == worldRevision else { return false }
        FrameCostMeter.shared.measure(.afterStep) { finish(outcome, fromLoop: true) }
        let goesOn = tick.stepGoesOn && (try? outcome.get()) != nil ? worldRevision : nil
        // Only when it changes: it is observed.
        if goesOn != stepGoesOnAtRevision { stepGoesOnAtRevision = goesOn }
        // Mac playtest C1: a tick that read no traffic has more of its
        // step to come, at any speed.
        trafficComesWithStepAt = !tick.readsTraffic && (try? outcome.get()) != nil ? worldRevision : nil
        return true
    }

    /// CABVIEW-2 (decision 379 續三): whether the world as it is now is a
    /// tick of the game loop's step with more ticks of the step to come,
    /// back to back. The maps then keep gliding as they were (the trains,
    /// and the real trains', buses' and cable cars' clock), and the step's
    /// last tick glides over the whole step: when a step's last tick
    /// takes long (the traffic reading of a big network, a second or two
    /// on a phone), its first ticks came within a tenth of a second, and
    /// gliding each on its own moved the cab view in a burst and then
    /// stood it still until the last. A command since makes it false.
    public var glidesOnThroughTheStep: Bool {
        stepGoesOnAtRevision != nil && stepGoesOnAtRevision == worldRevision
    }

    /// Decision 379 續四 (review P3 b): what the maps take a new glide on:
    /// the trains, and whether the glide goes on through the step. On the
    /// trains alone, a step whose last tick moved no train after its first
    /// ones did left the glide of the step before shown until a train
    /// moved again.
    public struct GlideKey: Equatable {
        public let trains: [Train]
        public let goesOn: Bool
    }

    /// The maps' ``GlideKey`` for the world as it is now.
    public var glideKey: GlideKey { GlideKey(trains: world.trains, goesOn: glidesOnThroughTheStep) }

    /// Decision 661 (review L13-9): what the maps take the real trains',
    /// buses' and cable cars' clock on: the game clock, and whether the
    /// step's glide goes on (``glidesOnThroughTheStep``). On the clock
    /// alone, a step that ended early (the loop stopped, or a command, after
    /// a tick whose step went on) left the clock untaken until the next
    /// tick moved it: the real trains stood a tick behind.
    public struct RealClockKey: Equatable {
        public let now: GameTime
        public let goesOn: Bool
    }

    /// The maps' ``RealClockKey`` for the world as it is now.
    public var realClockKey: RealClockKey { RealClockKey(now: world.clock.now, goesOn: glidesOnThroughTheStep) }

    /// Starts advancing the world in real time. Calling it while the loop is
    /// already running does nothing, so the world is never ticked twice.
    ///
    /// Each tick is worked out off the main actor (decision 143), so a slow
    /// tick never stops the screen: the map, gestures and commands go on,
    /// on the world as it was before the tick, until the tick is done. One
    /// tick is worked out at a time and shown as soon as it is done. A step
    /// still turns at most ``maximumStepDuration`` into ticks, and the time
    /// spent working them out counts as elapsed, so when ticks take longer
    /// than ``tickInterval`` the game runs slower than its speed instead of
    /// piling up ticks to catch up.
    public func startGameLoop() {
        guard gameLoop == nil else { return }
        tickAccumulator.reset()
        gameLoop = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            var rest = GameSession.tickInterval
            while true {
                // Sleeping only paces the loop; the ticks come from measured time.
                do {
                    try await Task.sleep(for: rest, clock: clock)
                } catch {
                    return
                }
                // A stop that arrives while this task waits to resume must
                // not let one more step through.
                guard !Task.isCancelled, let self else { return }
                let now = clock.now
                let elapsed = now - last
                let ticks = self.dueTicks(realElapsed: elapsed)
                last = now
                guard await self.runLoopStep(ticks: ticks) else { return }
                // Decision 195: how fast the game really ran.
                self.noteRealTime(elapsed)
                // Decision 460: the rest before the next step, longer when
                // its ticks took longer than the device's share.
                rest = GameSession.tickPace.rest(afterWorking: clock.now - now, interval: GameSession.tickInterval)
            }
        }
    }

    /// One step of the game loop (decision 379 續四, review P3 a): up to
    /// `ticks` ticks, each worked out off the main actor and taken as soon
    /// as it is done, all but the last gliding on through the step
    /// (``glidesOnThroughTheStep``). `taken` is told after each tick is
    /// taken (for tests). Returns `false` when the loop was stopped while
    /// a tick was worked out.
    func runLoopStep(ticks: Int, taken: (() -> Void)? = nil) async -> Bool {
        for index in 0..<ticks {
            // A `let`, which `consume` below lets go of.
            guard let tick = beginLoopTick().map({ begun in
                var tick = begun
                tick.readsTraffic = index == ticks - 1
                // CABVIEW-2: the maps glide over the whole step.
                if index < ticks - 1 { tick.goesOnInTheStep() }
                return tick
            }) else { break }
            let outcome = await tick.work()
            // Nor may a stop while the tick was worked out.
            guard !Task.isCancelled else { return false }
            finish(tick, with: outcome)
            // Decision 330: the world the tick replaced is let go here,
            // timed for the map's frame readout. Decision 459: off the main
            // actor, where the tick holds the last of it (92.1's game: up
            // to tens of ms a tick).
            let releasing = ContinuousClock.now
            let replaced = consume tick
            Task.detached(priority: .utility) { _ = consume replaced }
            FrameCostMeter.shared.record(.release, since: releasing)
            taken?()
            if case .failure = outcome { break }
        }
        return true
    }

    /// Stops the loop and drops any partial tick. The host calls this when the
    /// app leaves the foreground; restarting later does not replay the time
    /// spent away.
    public func stopGameLoop() {
        cancelNightSkipLookAhead()
        gameLoop?.cancel()
        gameLoop = nil
        situationAlertsTask?.task.cancel()
        situationAlertsTask = nil
        initialTrafficCoveredRevision = nil
        trafficReadTask?.task.cancel()
        trafficReadTask = nil
        loopTickRevision = nil
        // Decision 379 續四 (review P3 d): no step goes on.
        if stepGoesOnAtRevision != nil { stepGoesOnAtRevision = nil }
        // Mac playtest C1: nor does the step's last tick bring a reading.
        trafficComesWithStepAt = nil
        applyHeldSpeed()
        tickAccumulator.reset()
        // The time away is not time the game failed to run.
        speedMeter.reset()
        speedLagWatch.pause()
        speedLagHint = nil
    }
}

extension GameWorld {
    /// Decision 2611: whether this world, `before` advanced, differs from it by less than a second
    /// of its clock alone: every rule reads whole seconds, so nothing has happened.
    func isStill(since before: GameWorld) -> Bool {
        clock.now == before.clock.now && trains == before.trains
    }
}
