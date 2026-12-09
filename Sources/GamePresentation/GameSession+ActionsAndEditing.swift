import Foundation
import GameCore

extension GameSession {
    // MARK: - Actions

    /// Applies the current tool to the selection through the matching
    /// `GameWorld` command, and reports the outcome in ``message``.
    ///
    /// The session does not pre-check game rules: GameCore decides whether an
    /// action is allowed, and a rejected action leaves the world unchanged.
    /// Does nothing without a selection, in ``ConstructionTool/select``
    /// mode, or with the network tool, which acts on what its taps picked.
    public func applyTool() {
        guard selectedPoint != nil else { return }
        switch tool {
        case .select, .network, .building, .bus:
            return
        case .train:
            // The selected station is where an unplaced train goes, or
            // where a placed one is sent.
            if selectedTrain?.position == nil {
                placeSelectedTrain()
            } else {
                sendSelectedTrain()
            }
        }
    }

    public func dismissMessage() {
        message = nil
    }

    /// Clears the message posted as `serial` (``messageSerial``) if it is
    /// still the message (the banner's own timer,
    /// ``StatusMessage/autoDismissDelay``): a newer message stays, even
    /// one with the same text.
    public func dismissMessage(posted serial: UInt64) {
        if messageSerial == serial { message = nil }
    }

    /// The status line for `error`, which refused `command` on ``world``
    /// (left as it was). A refusal for want of cash names what `command`
    /// does (``PlayerCommand/actionText(in:)``), and says the whole
    /// command's price against the cash the player has (decision 245),
    /// not one step's price against what the steps before it left:
    /// GameCore builds a command step by step on a copy of the world, and
    /// refuses the first step the cash left does not cover. The price is
    /// `command` run again on a ``GameWorld/pricingCopy()``; refused there
    /// too, for something other than cash, that is what the line says.
    /// Without a command it is that step's price and all paid before it.
    /// The refusal goes once the cash covers it
    /// (``StatusMessage/fundsNeeded``).
    func refusal(_ error: GameError, doing command: PlayerCommand? = nil) -> StatusMessage {
        guard case .insufficientFunds(let required, let available) = error else {
            // Decision 327: a train left standing on no line is named, and
            // the banner offers to sell it.
            if let train = world.idleTrainInTheWay(of: error) {
                return StatusMessage(kind: .failure, text: language.text(
                    "\(train.name) is standing here with no line and is in the way. Sell it to clear the track.",
                    "\(train.name) 沒有路線，停在這裡擋住了。賣掉它就能拆除。"
                ), sellableTrain: train.id)
            }
            return StatusMessage(kind: .failure, text: error.playerMessage(in: language))
        }
        let balance = world.economy.balance
        let total: Money
        if let command {
            do throws(GameError) {
                total = try priced { world throws(GameError) in _ = try apply(command, to: &world) }.cost
            } catch {
                return refusal(error)
            }
        } else {
            let spent = max(0, balance.amount - available.amount)
            let (needed, overflow) = required.amount.addingReportingOverflow(spent)
            total = overflow ? Money(.max) : Money(needed)
        }
        return StatusMessage(
            kind: .failure,
            text: GameError.insufficientFundsText(
                required: total, available: balance, doing: command?.actionText(in: language), in: language
            ),
            fundsNeeded: total
        )
    }

    /// `build` run on a ``GameWorld/pricingCopy()`` of `base` (``world``
    /// unless given), which cash never stops (decision 245): the copy as
    /// built, what `build` returned, and what it cost in all. A preview
    /// builds on it, so its price is the whole build's even where the cash
    /// in hand would stop it part of the way (``shortfallText(_:doing:)``
    /// says so). Throws what refused `build` for anything else.
    func priced<Result>(
        on base: GameWorld? = nil, _ build: (inout GameWorld) throws(GameError) -> Result
    ) throws(GameError) -> (draft: GameWorld, result: Result, cost: Money) {
        var draft = (base ?? world).pricingCopy()
        let result = try build(&draft)
        return (draft, result, Money(GameWorld.pricingBalance.amount - draft.economy.balance.amount))
    }

    /// Why the cash in hand does not pay `cost`, the price of what
    /// `action` (``PlayerCommand/actionText(in:)``) does in all, or `nil`
    /// when it does (decision 245): a preview's problem, as the refusal
    /// will say it (``refusal(_:doing:)``).
    func shortfallText(_ cost: Money, doing action: PlayerCommand?) -> String? {
        guard !world.economy.canAfford(cost) else { return nil }
        return GameError.insufficientFundsText(
            required: cost, available: world.economy.balance, doing: action?.actionText(in: language), in: language
        )
    }

    /// Whether the cash in hand pays `cost`; `nil` without one. A preview
    /// kept while game time runs (``networkPreview``) is worked out again
    /// when this changes, so its ✓ opens once the cash covers it and its
    /// problem says so once it does not.
    func affords(_ cost: Money?) -> Bool? {
        cost.map { world.economy.canAfford($0) }
    }

    /// Drops a refusal for want of cash that the cash now covers
    /// (``StatusMessage/fundsNeeded``): at speed the cash can pass it
    /// while the banner still shows it, and its figures are out of date.
    func retireCoveredShortfall() {
        if let needed = message?.fundsNeeded, world.economy.canAfford(needed) { message = nil }
    }

    /// Runs one command against the world through ``performEdit(_:)`` and
    /// records its outcome. Returns whether the command succeeded.
    @discardableResult
    func perform(_ command: (inout GameWorld) throws(GameError) -> String, caller: String = #function) -> Bool {
        do throws(GameError) {
            message = StatusMessage(kind: .success, text: try performEdit(command, caller: caller))
            endFollowIfGone()
            return true
        } catch {
            message = refusal(error)
            return false
        }
    }

    /// Runs `command` (decision 193) as ``perform(_:caller:)`` runs a
    /// closure, through ``apply(_:to:)``, and logs it in its place, refused
    /// or not. `text` says what it did, from its outcome and the world
    /// before and after. Returns its outcome, or `nil` when refused.
    @discardableResult
    func perform(
        _ command: PlayerCommand, message text: (PlayerCommand.Outcome, _ before: GameWorld, _ after: GameWorld) -> String
    ) -> PlayerCommand.Outcome? {
        let before = world
        do throws(GameError) {
            let outcome = try performCommand(command)
            message = StatusMessage(kind: .success, text: text(outcome, before, world))
            endFollowIfGone()
            return outcome
        } catch {
            message = refusal(error, doing: command)
            return nil
        }
    }

    /// Runs `command` through ``performEdit(_:caller:)`` and ``apply(_:to:)``
    /// and logs it in its place, refused or not (decision 193), saying
    /// nothing: for a function with messages of its own. Throws what
    /// refused it.
    @discardableResult
    func performCommand(_ command: PlayerCommand) throws(GameError) -> PlayerCommand.Outcome {
        do throws(GameError) {
            return try performEdit(logging: .command(command), whenUnchanged: true) { world throws(GameError) in
                try apply(command, to: &world)
            }
        } catch {
            log(.command(command), refused: true)
            throw error
        }
    }

    /// ``perform(_:message:)`` for an ``PlayerCommand/Edit``.
    @discardableResult
    func perform(
        _ edit: PlayerCommand.Edit, message text: (PlayerCommand.Outcome, _ before: GameWorld, _ after: GameWorld) -> String
    ) -> PlayerCommand.Outcome? {
        perform(.edit(edit), message: text)
    }

    /// Adds `action` to ``commandLog`` (decision 193), with the game time
    /// it came at (by default, now), after it changed ``world``.
    func log(_ action: CommandLog.Action, at time: GameTime? = nil, refused: Bool = false) {
        commandLog.append(
            CommandLog.Entry(time: (time ?? world.clock.now).seconds, action: action, refused: refused), now: world, data: realWorldData
        )
    }

    /// Changes ``world`` by `change`, which ``commandLog`` keeps as
    /// `action` (decision 193).
    func logging(_ action: CommandLog.Action, _ change: (inout GameWorld) -> Void) {
        let revision = commandRevision
        isLogging = true
        change(&world)
        isLogging = false
        if Self.changesOnlyTheClock(action) { keepStationMasterWork(from: revision) }
        log(action)
        // Decision 343: a pause or a change of speed starts or stops the
        // followed train's sound at once, not at the next step.
        updateFollowSounds()
    }

    /// Decision 627: a pause, a resume and a change of speed change the
    /// clock's speed and nothing else of the world.
    private static func changesOnlyTheClock(_ action: CommandLog.Action) -> Bool {
        switch action {
        case .setSpeed, .pause, .resume: true
        default: false
        }
    }

    /// Decision 627: what the station master's advice was worked out from
    /// at command revision `revision` (the losing line, the line without a
    /// place to pass, the hour's advice) still answers after a command that
    /// changed only the clock's speed: none of it reads the speed. Kept on
    /// at the new revision, so the next hour does not work it all out again
    /// (the high-speed demo's Debug app stood still some 4 s at 11:00 after
    /// it was set to 10×).
    private func keepStationMasterWork(from revision: Int) {
        guard revision != commandRevision else { return }
        lineLossLeaderMemo.keep(from: revision, to: commandRevision)
        placeToPassMemo.keep(from: revision, to: commandRevision)
        if var memo = passingLoopHintMemo, memo.revision == revision {
            memo.revision = commandRevision
            passingLoopHintMemo = memo
        }
        if let kept = hourAdvice, kept.revision == revision {
            hourAdvice = HourAdvice(hour: kept.hour, revision: commandRevision, advice: kept.advice)
        }
    }

    /// What the weather's sound is worked out from (decision 346).
    struct WeatherKey: Equatable {
        let day: Int64
        let disruptions: Disruptions?
        let isCabView: Bool
    }

    /// Tells the app the sound of the weather the map shows
    /// (``WeatherSound``, decision 346) when it changed: worked out again
    /// on a new day or a change of the world's weather (after a step or an
    /// edit, ``endFollowIfGone()``), and when the app's player is set.
    func updateWeatherSound() {
        defer { updateBiomeAmbienceSound() }
        guard let weatherSound else { return }
        let key = WeatherKey(day: world.clock.now.seconds / GameTime.secondsPerDay, disruptions: world.disruptions, isCabView: isCabView)
        guard key != weatherKey else { return }
        weatherKey = key
        let sound = WeatherSound(weather: MapWeather(world: world), inCab: isCabView)
        guard sound != lastWeatherSound else { return }
        lastWeatherSound = sound
        weatherSound(sound)
    }

    // MARK: - Editing and undo

    /// How many edits ``undo()`` can take back: MapBuilder's `B.I6` (25),
    /// the snapshots its `handleUndo` goes back through.
    public static let undoLimit = 25

    /// How many of those edits may have read land in (decision 88): each
    /// keeps a copy of a map's land and buildings, some 110 bytes a cell,
    /// 45 MB with a hundred stations on the whole of Taiwan and 220 MB with
    /// six hundred, so older edits are forgotten past three.
    public static let landReadingUndoLimit = 3

    /// The one way an edit changes the world (ARCHITECTURE decision 82):
    /// runs `command` on a copy of ``world`` and, only if it succeeds,
    /// keeps the world as it was for ``undo()`` and puts the copy in its
    /// place. A command that throws leaves the world and the undo history
    /// as they were, even after it changed part of its copy; one that
    /// succeeds without changing anything leaves no snapshot, so Undo never
    /// takes back nothing. Between ``beginEditGesture()`` and
    /// ``endEditGesture()`` only the first edit that changes the world keeps
    /// a snapshot: the world as it was when the drag began. The oldest
    /// snapshot goes once there are ``undoLimit``.
    ///
    /// Everything the player builds, removes or sets goes through it;
    /// pausing, the speed, the selection, the camera and the map layers do
    /// not, and are not edits. Returns what `command` returns, and throws
    /// what it throws: a `GameError` from a GameWorld command, or nothing
    /// for a command that cannot fail. It shows no message
    /// (``perform(_:)`` does).
    /// Reads in the land round every station whose land is not read yet,
    /// on a map whose land is read in as it is needed (decision 88, see
    /// ``readLand(roundStationsOf:population:places:water:)``). Every edit does
    /// it (``performEdit(_:)``), so a station's land comes with it and
    /// Undo takes both back; a game that starts does it for the stations
    /// built while the app had no population. Not an edit: nothing to undo.
    public func readLandRoundStations() {
        readLandRoundStations(roads: nil)
    }

    /// ``readLandRoundStations()``, the roads in `roads` read off the main
    /// actor already (decision 400's sequel): the same roads, not read
    /// again.
    func readLandRoundStations(roads: RoadsReadAhead?) {
        var read = world
        Self.readLand(
            roundStationsOf: &read, population: population, places: places, water: water, coverage: coverage, baseMap: baseMap, roads: roads
        )
        // Decision 193: the data's arrival is logged even when no land is
        // read, so a replay has it from then on.
        let data = realWorldData
        keepLand(of: read, as: .readLandRoundStations(data), evenUnchanged: data != commandLog.lastData)
    }

    /// The real-world data the session has now (decision 193).
    var realWorldData: RealWorldDataSet {
        RealWorldDataSet(
            population: population != nil, places: places != nil, water: water != nil, heights: heights != nil, coverage: coverage != nil,
            baseMap: baseMap != nil
        )
    }

    /// Decision 400's sequel (the author's choice B): the cells of the
    /// blocks whose base-map roads the world has read that a national
    /// freeway or an expressway crosses, which are not among its roads
    /// (``RealRoadCells``). For the intercity buses to come; read from
    /// the base map as asked, kept only here and never saved.
    public func highwayCells() -> Set<CellPosition> {
        guard let baseMap, let read = world.roads?.readBlocks, let frame = RealWorldFrame(world: world) else { return [] }
        let wanted = read.subtracting(highways.blocks)
        if !wanted.isEmpty {
            highways.cells.formUnion(RealRoadCells.read(blocks: wanted, tiles: baseMap, frame: frame, bounds: world.bounds).highways)
            highways.blocks.formUnion(wanted)
        }
        return highways.cells.filter { read.contains(LandBlock(cellRow: $0.row, column: $0.column)) }
    }

    /// Reads in the land within `reach` of `point` (decision 95: under a
    /// building's site), as ``readLandRoundStations()`` does round
    /// stations. Not an edit.
    func readLand(within reach: Int64, of point: PlanPoint) {
        var read = world
        Self.readLand(within: reach, of: [point], in: &read, population: population, places: places, water: water, coverage: coverage, baseMap: baseMap)
        keepLand(of: read, as: .readLand(reach: reach, at: point))
    }

    /// Takes `read`, the world with land read in, only if land was: any
    /// write drops the tick being worked out (decision 143), and on a map
    /// whose land is all there, or already read here, nothing is.
    private func keepLand(of read: GameWorld, as action: CommandLog.Action, evenUnchanged: Bool = false) {
        guard read.landBlocks != world.landBlocks || read.roads != world.roads else {
            if evenUnchanged { log(action) }
            return
        }
        logging(action) { $0 = read }
    }

    /// Gives the world the coach stops of its map (decision 706), when the
    /// app has read them only after the game began
    /// (``CoachCatalog/withCoachStops(_:network:)``). Not an edit: nothing
    /// to undo.
    public func giveCoachStops(of network: CoachNetwork) {
        let given = CoachCatalog.withCoachStops(world, network: network)
        guard given.coachStops != world.coachStops else { return }
        logging(.unrecorded("giveCoachStops")) { $0 = given }
    }

    @discardableResult
    public func performEdit<Result, Failure: Error>(
        _ command: (inout GameWorld) throws(Failure) -> Result, caller: String = #function
    ) throws(Failure) -> Result {
        try performEdit(logging: .unrecorded(caller), whenUnchanged: false, command)
    }

    /// ``performEdit(_:caller:)``, logging the edit as `action` (decision
    /// 193); one that changes nothing too, `whenUnchanged`.
    private func performEdit<Result, Failure: Error>(
        logging action: CommandLog.Action, whenUnchanged: Bool, _ command: (inout GameWorld) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        var edited = world
        let result = try command(&edited)
        // Decision 88: a new station's land comes with it.
        Self.readLand(roundStationsOf: &edited, population: population, places: places, water: water, coverage: coverage, baseMap: baseMap)
        guard edited != world else {
            if whenUnchanged { log(action) }
            return result
        }
        // Decision 100: the new line's route follows the track.
        let trackChanged = lineDraft.count >= 2 && edited.network != world.network
        defer { if trackChanged { refreshLineDraftRoute() } }
        if !editGestureHasSnapshot {
            if undoHistory.count >= Self.undoLimit {
                undoHistory.removeFirst(undoHistory.count - Self.undoLimit + 1)
            }
            undoHistory.append(world)
            editGestureHasSnapshot = isEditGestureOpen
            forgetEditsPastTheLandReadingLimit(before: edited)
        }
        // Decision 184: a new edit ends the line Redo went forward along
        // (the simulator's push clears `future`).
        redoHistory.removeAll()
        let before = world
        logging(action) { $0 = edited }
        editSerial &+= 1
        // A next step the edit met is answered at once.
        noteNextSteps(since: before)
        // Decision 298: a station built, moved or taken away by a real one.
        refreshTransfers()
        return result
    }

    /// Gives the stations `points` transfer points and every other none
    /// (decision 298), logged with the values so a replay needs no real
    /// railways. Not an edit: nothing to undo. Nothing when the world
    /// refuses them (``GameWorld/setTransfers(_:)``) or has them already.
    func applyTransfers(_ points: [StationID: Int64]) {
        var set = world
        guard (try? set.setTransfers(points)) != nil, set != world else { return }
        logging(.transfers(points)) { $0 = set }
    }

    /// Drops the oldest snapshots until at most ``landReadingUndoLimit``
    /// of the edits up to `latest` read land in (their land's blocks are
    /// not the next world's).
    private func forgetEditsPastTheLandReadingLimit(before latest: GameWorld) {
        guard latest.landBlocks != nil else { return }
        var reads = 0
        var next = latest
        for index in undoHistory.indices.reversed() {
            if undoHistory[index].landBlocks != next.landBlocks {
                reads += 1
                if reads > Self.landReadingUndoLimit {
                    undoHistory.removeFirst(index + 1)
                    return
                }
            }
            next = undoHistory[index]
        }
    }

    /// A drag of a control that edits as it moves (a slider's
    /// `onEditingChanged(true)`) begins: its edits until
    /// ``endEditGesture()`` are one edit to ``undo()``, which goes back to
    /// the world as it was when the drag began. A tick of game time during
    /// the drag empties the history as ever, and the drag's next change
    /// keeps a new snapshot.
    public func beginEditGesture() {
        isEditGestureOpen = true
        editGestureHasSnapshot = false
    }

    /// The drag ends (`onEditingChanged(false)`): each edit after it is
    /// one edit to undo again.
    public func endEditGesture() {
        isEditGestureOpen = false
        editGestureHasSnapshot = false
    }

    /// How many edits ``undo()`` could take back, one at a time, up to
    /// ``undoLimit``.
    public var undoCount: Int {
        undoHistory.count
    }

    /// Whether ``undo()`` has an edit to take back now: there is one since
    /// game time last moved, and no tutorial is on screen.
    public var canUndo: Bool {
        !undoHistory.isEmpty && tutorial == nil && !isLayingDemoRealLines
    }

    /// Takes back the latest edit (MapBuilder's `handleUndo`): the whole
    /// world goes back to the snapshot ``performEdit(_:)`` kept before it,
    /// money included, so what was built is refunded. Only the clock's
    /// speed stays as the player has it now, since pausing and the speed
    /// are not edits; game time is the snapshot's, which it still is (any
    /// tick empties the history). The selection and the drafts let go of
    /// stations, trains, lines, buildings and track the world no longer has.
    ///
    /// Refused, with a message, when there is nothing to take back, and
    /// while the tutorial is on screen: its steps compare the world with
    /// IDs it saw, and an undone station's ID is given to the next one, so
    /// Next could wait for a second station.
    public func undo() {
        guard tutorial == nil else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Undo is off during the tutorial.",
                "教學進行中無法復原。"
            ))
            return
        }
        guard !isLayingDemoRealLines else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Undo waits until the real lines are laid.",
                "真實路線鋪好後才能復原。"
            ))
            return
        }
        guard let restored = undoHistory.popLast() else {
            message = StatusMessage(kind: .failure, text: language.text("Nothing to undo.", "沒有可復原的編輯。"))
            return
        }
        // Decision 184: the edit taken back can be made again.
        redoHistory.append(world)
        if redoHistory.count > Self.undoLimit {
            redoHistory.removeFirst(redoHistory.count - Self.undoLimit)
        }
        step(to: restored, as: .undo)
        message = StatusMessage(kind: .success, text: language.text("Undid the last edit.", "已復原上一步編輯。"))
    }

    /// How many undone edits ``redo()`` could make again, one at a time.
    public var redoCount: Int {
        redoHistory.count
    }

    /// Whether ``redo()`` has an undone edit to make again now (decision
    /// 184): one was undone, no edit has been made since, game time has
    /// not moved, and no tutorial is on screen (the same rule as
    /// ``canUndo``).
    public var canRedo: Bool {
        !redoHistory.isEmpty && tutorial == nil && !isLayingDemoRealLines
    }

    /// Makes again the edit ``undo()`` last took back (decision 184, the
    /// simulator's redo, `future` → `past`): the world goes to what it was
    /// before that undo, money included, and the world it leaves is kept
    /// for ``undo()`` once more. The clock's speed and pause stay as the
    /// player has them, as Undo keeps them. Refused, with a message, when
    /// there is nothing to redo and during the tutorial.
    public func redo() {
        guard tutorial == nil else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Redo is off during the tutorial.",
                "教學進行中無法重做。"
            ))
            return
        }
        guard !isLayingDemoRealLines else { return }
        guard let restored = redoHistory.popLast() else {
            message = StatusMessage(kind: .failure, text: language.text("Nothing to redo.", "沒有可重做的編輯。"))
            return
        }
        undoHistory.append(world)
        if undoHistory.count > Self.undoLimit {
            undoHistory.removeFirst(undoHistory.count - Self.undoLimit)
        }
        step(to: restored, as: .redo)
        message = StatusMessage(kind: .success, text: language.text("Redid the edit.", "已重做編輯。"))
    }

    /// Puts `snapshot`, a world Undo or Redo goes to, in place of
    /// ``world``, keeping the clock's speed and pause as they are now, and
    /// lets go of what the selection names that it does not have.
    private func step(to snapshot: GameWorld, as action: CommandLog.Action) {
        var restored = snapshot
        // A drag still under way keeps a new snapshot at its next change.
        editGestureHasSnapshot = false
        restored.setSpeed(world.clock.runningSpeed)
        if world.clock.isPaused { restored.pause() }
        logging(action) { $0 = restored }
        editSerial &+= 1
        dropSelectionOfMissing()
        // The road drawn is priced for the world gone back to; the stretch
        // picked to take up may be gone (BUGHUNT_BUILD P3-9).
        if !roadDraft.isEmpty { refreshRoadPreview() }
        roadRemoval = nil
        // The building shown keeps its land read in, which the undo may
        // have taken back, so its preview counts what stands there.
        if let site = buildingSite {
            readLand(within: Self.buildingLandReach, of: site)
        }
    }

    /// Lets go of what the selection and the drafts name that ``world``
    /// does not have (after ``undo()`` or a demolished station); keeps the
    /// rest.
    func dropSelectionOfMissing() {
        if let id = selectedStationID, world.station(id: id) == nil { selectedStationID = nil }
        if let id = platformStationID, world.station(id: id) == nil { platformStationID = nil }
        lineDraft.removeAll { world.station(id: $0) == nil }
        refreshLineDraftRoute()
        if let id = selectedTrainID, world.train(id: id) == nil { selectedTrainID = nil }
        if let id = tappedTrainID, world.train(id: id) == nil { tappedTrainID = nil }
        endFollowIfGone()
        if let id = selectedLineID, world.line(id: id) == nil { selectedLineID = nil }
        if let id = openedLineID, world.line(id: id) == nil { openedLineID = nil }
        if let id = selectedTrackEdge, world.network.edge(id) == nil { selectedTrackEdge = nil }
        // Undo gives a building's ID out again: the next one is not this.
        if let id = selectedBuildingID, world.placedBuilding(id: id) == nil { selectedBuildingID = nil }
        if let id = saleCandidate, world.placedBuilding(id: id) == nil { saleCandidate = nil }
        func exists(_ anchor: NetworkAnchor?) -> Bool {
            switch anchor {
            case nil, .point: true
            case .node(let id): world.network.node(id) != nil
            case .track(let point): world.network.edge(point.edge) != nil
            }
        }
        if !exists(networkStart) { networkStart = nil }
        if !exists(networkEnd) { networkEnd = nil }
        if let point = networkEdgePoint, world.network.edge(point.edge) == nil { networkEdgePoint = nil }
    }
}
